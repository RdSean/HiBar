import Foundation
import AppKit
import Combine

class AppUsageTracker: ObservableObject {
    @Published var dailyStats: [String: AppUsageStats] = [:]
    @Published var totalSwitches: Int = 0
    @Published var historyUsageStats: [DailySummary] = []
    @Published var currentHourlyActivity: [Int: Double] = [:] // 今日小时分布
    
    // Idle detection (发呆检测)
    @Published var idleThreshold: TimeInterval = 300 { // 默认 5 分钟无操作视为发呆
        didSet {
            UserDefaults.standard.set(idleThreshold, forKey: "idleThreshold")
        }
    }
    private var isCurrentlyIdle: Bool = false
    private let idleAppName = NSLocalizedString("Idle", comment: "App name for idle time")
    
    private let statsEngine = UsageStatsEngine()
    var webCategorizer: WebCategorizer { statsEngine.webCategorizer } // Expose for UI
    var appCategorizer: AppCategorizer? { statsEngine.appCategorizer } // Expose for UI
    
    /// 获取从指定开始时间起的 24 小时活动数据
    /// - Parameter startHour: 开始的小时（如 6 表示 6:00 AM）
    /// - Returns: 24 个元素的小时活动数据，索引 0 为 startHour
    func getActivityFor24Hours(startingAt startHour: Int) -> [(hour: Int, duration: Double)] {
        let calendar = Calendar.current
        let now = Date()
        let currentHour = calendar.component(.hour, from: now)
        
        // 确定开始日期
        var startDate: Date
        if currentHour >= startHour {
            // 今天 6:00 以后，从今天 6:00 开始
            startDate = calendar.date(bySettingHour: startHour, minute: 0, second: 0, of: now)!
        } else {
            // 今天 6:00 以前，从昨天 6:00 开始
            let yesterday = calendar.date(byAdding: .day, value: -1, to: now)!
            startDate = calendar.date(bySettingHour: startHour, minute: 0, second: 0, of: yesterday)!
        }
        
        var result: [(hour: Int, duration: Double)] = []
        
        for i in 0..<24 {
            guard let date = calendar.date(byAdding: .hour, value: i, to: startDate) else { continue }
            let dateString = Self.dateFormatter.string(from: date)
            let hour = calendar.component(.hour, from: date)
            
            var duration: Double = 0
            if dateString == lastSaveDate {
                duration = currentHourlyActivity[hour] ?? 0
            } else if let history = historyUsageStats.first(where: { $0.date == dateString }) {
                duration = history.hourlyActivity[hour] ?? 0
            }
            
            result.append((hour: hour, duration: duration))
        }
        
        return result
    }
    
    private var lastSwitchTime: Date?
    private var currentApp: String?
    private var cancellables = Set<AnyCancellable>()
    var lastSaveDate: String
    
    static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()
    
    init() {
        self.lastSaveDate = Self.dateFormatter.string(from: Date())
        
        setupNotifications()
        loadStats()
        
        // 如果历史数据为空，加载 Mock 数据以便观察热力图效果
        if historyUsageStats.isEmpty {
        loadMockData()
        }
        
        // Initialize current app immediately
        if let currentApp = NSWorkspace.shared.frontmostApplication {
            self.currentApp = currentApp.localizedName
            let bundleId = currentApp.bundleIdentifier
            self.lastSwitchTime = Date()
            
            if let appName = self.currentApp {
                statsEngine.updateStats(dailyStats: &dailyStats, appName: appName, bundleId: bundleId, duration: 0, isSwitch: true)
            }
        }
        
        // Timer to save every minute and handle day transition
        Timer.publish(every: 60, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                self?.checkDayTransition()
                self?.updateCurrentAppDuration()
                self?.saveStats()
            }
            .store(in: &cancellables)
    }
    
    private func setupNotifications() {
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(appDidActivate), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        center.addObserver(self, selector: #selector(systemWillSleep), name: NSWorkspace.willSleepNotification, object: nil)
        center.addObserver(self, selector: #selector(systemDidWake), name: NSWorkspace.didWakeNotification, object: nil)
    }
    
    @objc private func systemWillSleep(_ notification: Notification) {
        // Save state before sleep to avoid counting sleep time
        updateCurrentAppDuration()
        lastSwitchTime = nil // Pause tracking
        saveStats()
    }

    @objc private func systemDidWake(_ notification: Notification) {
        // Resume tracking upon wake
        checkDayTransition()
        if let currentApp = NSWorkspace.shared.frontmostApplication {
            self.currentApp = currentApp.localizedName
            let bundleId = currentApp.bundleIdentifier
            self.lastSwitchTime = Date()
            
            if let appName = self.currentApp {
                statsEngine.updateStats(dailyStats: &dailyStats, appName: appName, bundleId: bundleId, duration: 0, isSwitch: true)
            }
        }
    }
    
    @objc private func appDidActivate(notification: Notification) {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              let appName = app.localizedName else { return }
        
        let bundleId = app.bundleIdentifier
        DispatchQueue.main.async {
            self.handleAppSwitch(to: appName, bundleId: bundleId)
        }
    }
    
    private func handleAppSwitch(to newApp: String, bundleId: String? = nil) {
        if isCurrentlyIdle {
            // 如果在空闲状态下切换应用，意味着用户回来了，Idle 逻辑会在 updateCurrentAppDuration 中自动处理
            // 这里只需要确保不打断 Idle 的退出逻辑即可
            updateCurrentAppDuration()
            return
        }
        
        checkDayTransition()
        
        let now = Date()
        
        // Update duration for the previous app
        if let lastApp = currentApp, let lastTime = lastSwitchTime {
            let duration = now.timeIntervalSince(lastTime)
            statsEngine.updateStats(dailyStats: &dailyStats, appName: lastApp, bundleId: nil, duration: duration, isSwitch: false)
            updateHourlyActivity(duration: duration)
        }
        
        // Update for new app
        currentApp = newApp
        lastSwitchTime = now
        totalSwitches += 1
        
        // 即使是已经存在的记录，也尝试更新 bundleId，这样旧数据的图标也能补全
        statsEngine.updateStats(dailyStats: &dailyStats, appName: newApp, bundleId: bundleId, duration: 0, isSwitch: true)
    }
    
    private func updateHourlyActivity(duration: Double) {
        guard let lastTime = lastSwitchTime else { return }
        let hour = Calendar.current.component(.hour, from: lastTime)
        currentHourlyActivity[hour, default: 0] += duration
    }

    private func getSystemIdleTime() -> TimeInterval {
        return CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: CGEventType(rawValue: ~0)!)
    }
    
    private func updateCurrentAppDuration() {
        guard let lastApp = currentApp, let lastTime = lastSwitchTime else { return }
        
        let now = Date()
        let duration = now.timeIntervalSince(lastTime)
        let idleTime = getSystemIdleTime()
        
        // 如果系统空闲时间超过阈值，且当前还未标记为 Idle
        if idleTime >= idleThreshold && !isCurrentlyIdle {
            // 1. 结算当前 App 直到它变为空闲前的时间 (总时长 - 空闲时长)
            let activeDuration = max(0, duration - idleTime)
            if activeDuration > 0 {
                statsEngine.updateStats(dailyStats: &dailyStats, appName: lastApp, bundleId: nil, duration: activeDuration, isSwitch: false)
                updateHourlyActivity(duration: activeDuration)
            }
            
            // 2. 切换到 Idle 模式
            isCurrentlyIdle = true
            currentApp = idleAppName
            lastSwitchTime = now.addingTimeInterval(-idleTime) // 将开始时间设为进入空闲的那一刻
            
            // 3. 记录 Idle 的时间
            statsEngine.updateStats(dailyStats: &dailyStats, appName: idleAppName, bundleId: nil, duration: idleTime, isSwitch: true)
            updateHourlyActivity(duration: idleTime)
            
        } else if idleTime < idleThreshold && isCurrentlyIdle {
            // 如果之前是 Idle 模式，现在用户动了
            // 1. 结算 Idle 时间
            statsEngine.updateStats(dailyStats: &dailyStats, appName: idleAppName, bundleId: nil, duration: duration, isSwitch: false)
            updateHourlyActivity(duration: duration)
            
            // 2. 切回最前端 App
            isCurrentlyIdle = false
            if let frontmostApp = NSWorkspace.shared.frontmostApplication {
                currentApp = frontmostApp.localizedName
                let bundleId = frontmostApp.bundleIdentifier
                lastSwitchTime = now
                if let appName = currentApp {
                    statsEngine.updateStats(dailyStats: &dailyStats, appName: appName, bundleId: bundleId, duration: 0, isSwitch: true)
                }
            }
        } else {
            // 正常状态累加
            statsEngine.updateStats(dailyStats: &dailyStats, appName: lastApp, bundleId: nil, duration: duration, isSwitch: false)
            updateHourlyActivity(duration: duration)
            lastSwitchTime = now
        }
    }
    
    private func checkDayTransition() {
        let today = Self.dateFormatter.string(from: Date())
        
        if today != lastSaveDate {
            updateCurrentAppDuration()
            
            let summary = statsEngine.createSummary(
                date: lastSaveDate,
                dailyStats: dailyStats,
                totalSwitches: totalSwitches,
                hourlyActivity: currentHourlyActivity
            )
            
            if !historyUsageStats.contains(where: { $0.date == lastSaveDate }) {
                historyUsageStats.append(summary)
            }
            
            dailyStats = [:]
            totalSwitches = 0
            currentHourlyActivity = [:]
            lastSaveDate = today
            saveStats()
        }
    }
    
    private func saveStats() {
        if let encoded = try? JSONEncoder().encode(dailyStats) {
            UserDefaults.standard.set(encoded, forKey: "dailyAppUsageStats")
        }
        if let encodedHistory = try? JSONEncoder().encode(historyUsageStats) {
            UserDefaults.standard.set(encodedHistory, forKey: "historyUsageStats")
        }
        if let encodedHourly = try? JSONEncoder().encode(currentHourlyActivity) {
            UserDefaults.standard.set(encodedHourly, forKey: "currentHourlyActivity")
        }
        UserDefaults.standard.set(totalSwitches, forKey: "totalAppSwitches")
        UserDefaults.standard.set(lastSaveDate, forKey: "lastUsageSaveDate")
    }
    
    private func loadStats() {
        if let savedDate = UserDefaults.standard.string(forKey: "lastUsageSaveDate") {
            self.lastSaveDate = savedDate
        }
        
        // Load history first
        if let data = UserDefaults.standard.data(forKey: "historyUsageStats"),
           let decoded = try? JSONDecoder().decode([DailySummary].self, from: data) {
            self.historyUsageStats = decoded
        }
        
        if let data = UserDefaults.standard.data(forKey: "currentHourlyActivity"),
           let decoded = try? JSONDecoder().decode([Int: Double].self, from: data) {
            self.currentHourlyActivity = decoded
        }
        
        checkDayTransition()
        
        if let data = UserDefaults.standard.data(forKey: "dailyAppUsageStats"),
           let decoded = try? JSONDecoder().decode([String: AppUsageStats].self, from: data) {
            self.dailyStats = decoded
        }
        self.totalSwitches = UserDefaults.standard.integer(forKey: "totalAppSwitches")
        
        let savedThreshold = UserDefaults.standard.double(forKey: "idleThreshold")
        if savedThreshold > 0 {
            self.idleThreshold = savedThreshold
        }
    }

    private func loadMockData() {
        let calendar = Calendar.current
        let formatter = Self.dateFormatter
        
        // 设置起始和结束日期
        guard let startDate = formatter.date(from: "2024-12-20"),
              let endDate = formatter.date(from: "2025-12-21") else { return }
        
        var mockHistory: [DailySummary] = []
        var currentDate = startDate
        
        while currentDate <= endDate {
            let dateString = formatter.string(from: currentDate)
            
            // 随机生成一些数据
            // 概率：80% 的天数有活动
            let hasActivity = Double.random(in: 0...1) < 0.8
            if hasActivity {
                // 随机时长：1小时 到 10小时 (3600 到 36000 秒)
                let duration = Double.random(in: 3600...36000)
                let switches = Int.random(in: 50...500)
                
                // Mock 小时分布：正态分布在 9点到 21点之间
                var hourly: [Int: Double] = [:]
                var remaining = duration
                for h in 0...23 {
                    if h >= 9 && h <= 21 && remaining > 0 {
                        let chunk = min(remaining, Double.random(in: 0...3600))
                        hourly[h] = chunk
                        remaining -= chunk
                    }
                }
                
                // Mock 分类数据
                var mockDailyStats: [String: AppUsageStats] = [:]
                let mockApps = [
                    ("Xcode", "com.apple.dt.Xcode"),
                    ("Trae", "com.1more.Trae"),
                    ("Chrome", "com.google.Chrome"),
                    ("微信", "com.tencent.xinWeChat"),
                    ("Music", "com.apple.Music")
                ]
                
                for (name, bid) in mockApps {
                    let appDuration = duration * Double.random(in: 0.1...0.4)
                    statsEngine.updateStats(dailyStats: &mockDailyStats, appName: name, bundleId: bid, duration: appDuration, isSwitch: true)
                }
                
                let summary = statsEngine.createSummary(
                    date: dateString,
                    dailyStats: mockDailyStats,
                    totalSwitches: switches,
                    hourlyActivity: hourly
                )
                
                mockHistory.append(summary)
            }
            
            // 下一天
            guard let nextDate = calendar.date(byAdding: .day, value: 1, to: currentDate) else { break }
            currentDate = nextDate
        }
        
        self.historyUsageStats = mockHistory
        // 同时持久化，这样下次启动就不用重新生成了
        saveStats()
    }
}
