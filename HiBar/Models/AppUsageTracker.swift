import Foundation
import AppKit
import Combine

class AppUsageTracker: ObservableObject {
    @Published var dailyStats: [String: AppUsageStats] = [:]
    @Published var totalSwitches: Int = 0
    @Published var historyUsageStats: [DailySummary] = []
    @Published var currentHourlyActivity: [Int: Double] = [:]
    @Published var currentIdleHourlyActivity: [Int: Double] = [:] // 今日小时分布
    
    // 目标设定
    @Published var dailyTargetDuration: TimeInterval = 8 * 3600 { // 默认 8 小时
        didSet {
            UserDefaults.standard.set(dailyTargetDuration, forKey: "dailyTargetDuration")
        }
    }
    
    // Flag to indicate if recalculation is needed
    @Published var isRecalculationNeeded: Bool = false {
        didSet {
            UserDefaults.standard.set(isRecalculationNeeded, forKey: "isRecalculationNeeded")
        }
    }
    
    // Recalculation Status
    @Published var isRecalculating: Bool = false
    @Published var recalculationStatusMessage: String? = nil
    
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
    
    private var categorizerCancellables = Set<AnyCancellable>()
    
    private func setupCategorizerObservation() {
        // Observe appCategorizer
        if let appCat = appCategorizer {
            appCat.objectWillChange
                .sink { [weak self] _ in
                    self?.objectWillChange.send()
                    // Mark recalculation as needed when rules change
                    self?.isRecalculationNeeded = true
                }
                .store(in: &categorizerCancellables)
        }
        
        // Observe webCategorizer
        webCategorizer.objectWillChange
            .sink { [weak self] _ in
                self?.objectWillChange.send()
                // Mark recalculation as needed when rules change
                self?.isRecalculationNeeded = true
            }
            .store(in: &categorizerCancellables)
    }
    
    /// 获取从指定开始时间起的 24 小时活动数据
    /// - Parameter startHour: 开始的小时（如 6 表示 6:00 AM）
    /// - Returns: 24 个元素的小时活动数据，索引 0 为 startHour
    func getActivityFor24Hours(startingAt startHour: Int, excludeIdle: Bool = false) -> [(hour: Int, duration: Double)] {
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
            let h = calendar.component(.hour, from: date)
            let dateStr = Self.dateFormatter.string(from: date)
            
            var duration: Double = 0
            if dateStr == lastSaveDate {
                // Today
                duration = currentHourlyActivity[h] ?? 0
                if excludeIdle {
                    duration -= (currentIdleHourlyActivity[h] ?? 0)
                }
            } else if let history = historyUsageStats.first(where: { $0.date == dateStr }) {
                // History
                duration = history.hourlyActivity[h] ?? 0
                if excludeIdle {
                    duration -= (history.hourlyIdleDuration[h] ?? 0)
                }
            }
            
            result.append((hour: h, duration: max(0, duration)))
        }
        
        return result
    }
    
    private var lastSwitchTime: Date?
    private var currentApp: String?
    private var currentBundleId: String?
    private var cancellables = Set<AnyCancellable>()
    var lastSaveDate: String
    
    static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()
    
    init() {
        self.lastSaveDate = Self.dateFormatter.string(from: Date())
        
        // 加载目标设定
        if let target = UserDefaults.standard.object(forKey: "dailyTargetDuration") as? Double {
            self.dailyTargetDuration = target
        }
        
        setupNotifications()
        setupCategorizerObservation()
        loadStats()
        
        // 如果历史数据为空，加载 Mock 数据以便观察热力图效果
        if historyUsageStats.isEmpty {
        loadMockData()
        }
        
        // Initialize current app immediately
        if let currentApp = NSWorkspace.shared.frontmostApplication {
            self.currentApp = currentApp.localizedName
            self.currentBundleId = currentApp.bundleIdentifier
            self.lastSwitchTime = Date()
            
            if let appName = self.currentApp {
                statsEngine.updateStats(dailyStats: &dailyStats, appName: appName, bundleId: currentBundleId, duration: 0, isSwitch: true)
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
    
    func recalculateHistoryStats() {
        guard !historyUsageStats.isEmpty else { return }
        guard !isRecalculating else { return }
        
        isRecalculating = true
        recalculationStatusMessage = nil
        
        print("Starting history recalculation...")
        
        // Use background queue for heavy lifting
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            
            // Local copies for modification
            var updatedHistory = self.historyUsageStats
            var updatedDaily = self.dailyStats
            
            // 1. Recalculate each history entry
            for i in 0..<updatedHistory.count {
                var summary = updatedHistory[i]
                
                // Only recalculate if we have detailed appStats
                if !summary.appStats.isEmpty {
                    // Re-categorize all apps in this summary
                    for (appName, stats) in summary.appStats {
                        var updatedStats = stats
                        // Apply current categorization rules
                        updatedStats.category = self.statsEngine.appCategorizer?.categorize(appName: appName, bundleId: stats.bundleId) ?? .uncategorized
                        summary.appStats[appName] = updatedStats
                    }
                    
                    // Re-calculate breakdown
                    summary.categoryBreakdown = self.statsEngine.calculateCategoryBreakdown(dailyStats: summary.appStats)
                    updatedHistory[i] = summary
                }
            }
            
            // 2. Recalculate today's stats (dailyStats)
            for (appName, stats) in updatedDaily {
                var updatedStats = stats
                updatedStats.category = self.statsEngine.appCategorizer?.categorize(appName: appName, bundleId: stats.bundleId) ?? .uncategorized
                updatedDaily[appName] = updatedStats
            }
            
            // Switch back to main for updates
            DispatchQueue.main.async {
                self.historyUsageStats = updatedHistory
                self.dailyStats = updatedDaily
                
                // 3. Save and reset flag
                self.saveStats()
                self.isRecalculationNeeded = false
                self.isRecalculating = false
                self.recalculationStatusMessage = NSLocalizedString("History updated successfully.", comment: "")
                self.objectWillChange.send()
                print("History recalculation completed.")
            }
        }
    }
    
    // MARK: - Private Methods
    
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
            self.currentBundleId = currentApp.bundleIdentifier
            self.lastSwitchTime = Date()
            
            if let appName = self.currentApp {
                statsEngine.updateStats(dailyStats: &dailyStats, appName: appName, bundleId: currentBundleId, duration: 0, isSwitch: true)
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
            statsEngine.updateStats(dailyStats: &dailyStats, appName: lastApp, bundleId: currentBundleId, duration: duration, isSwitch: false)
            updateHourlyActivity(duration: duration, isIdle: isCurrentlyIdle)
        }
        
        // Update for new app
        currentApp = newApp
        currentBundleId = bundleId
        lastSwitchTime = now
        totalSwitches += 1
        
        // 即使是已经存在的记录，也尝试更新 bundleId，这样旧数据的图标也能补全
        statsEngine.updateStats(dailyStats: &dailyStats, appName: newApp, bundleId: bundleId, duration: 0, isSwitch: true)
    }
    
    private func updateHourlyActivity(duration: Double, isIdle: Bool = false) {
        guard let lastTime = lastSwitchTime else { return }
        let hour = Calendar.current.component(.hour, from: lastTime)
        currentHourlyActivity[hour, default: 0] += duration
        if isIdle {
            currentIdleHourlyActivity[hour, default: 0] += duration
        }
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
                statsEngine.updateStats(dailyStats: &dailyStats, appName: lastApp, bundleId: currentBundleId, duration: activeDuration, isSwitch: false)
                updateHourlyActivity(duration: activeDuration, isIdle: false)
            }
            
            // 2. 切换到 Idle 模式
            isCurrentlyIdle = true
            currentApp = idleAppName
            lastSwitchTime = now.addingTimeInterval(-idleTime) // 将开始时间设为进入空闲的那一刻
            
            // 3. 记录 Idle 的时间
            statsEngine.updateStats(dailyStats: &dailyStats, appName: idleAppName, bundleId: nil, duration: idleTime, isSwitch: true)
            updateHourlyActivity(duration: idleTime, isIdle: true)
            
        } else if idleTime < idleThreshold && isCurrentlyIdle {
            // 如果之前是 Idle 模式，现在用户动了
            // 1. 结算 Idle 时间
            statsEngine.updateStats(dailyStats: &dailyStats, appName: idleAppName, bundleId: nil, duration: duration, isSwitch: false)
            updateHourlyActivity(duration: duration, isIdle: true)
            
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
            updateHourlyActivity(duration: duration, isIdle: isCurrentlyIdle)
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
                hourlyActivity: currentHourlyActivity,
                hourlyIdleDuration: currentIdleHourlyActivity
            )
            
            if !historyUsageStats.contains(where: { $0.date == lastSaveDate }) {
                historyUsageStats.append(summary)
            }
            
            dailyStats = [:]
            totalSwitches = 0
            currentHourlyActivity = [:]
            currentIdleHourlyActivity = [:]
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
        if let encodedIdleHourly = try? JSONEncoder().encode(currentIdleHourlyActivity) {
            UserDefaults.standard.set(encodedIdleHourly, forKey: "currentIdleHourlyActivity")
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
        if let data = UserDefaults.standard.data(forKey: "currentIdleHourlyActivity"),
           let decoded = try? JSONDecoder().decode([Int: Double].self, from: data) {
            self.currentIdleHourlyActivity = decoded
        }
        
        checkDayTransition()
        
        if let data = UserDefaults.standard.data(forKey: "dailyAppUsageStats"),
           let decoded = try? JSONDecoder().decode([String: AppUsageStats].self, from: data) {
            self.dailyStats = decoded
        }
        self.totalSwitches = UserDefaults.standard.integer(forKey: "totalAppSwitches")
        self.isRecalculationNeeded = UserDefaults.standard.bool(forKey: "isRecalculationNeeded")
        
        let savedThreshold = UserDefaults.standard.double(forKey: "idleThreshold")
        if savedThreshold > 0 {
            self.idleThreshold = savedThreshold
        }
    }

    private func loadMockData() {
        // 如果已经有历史数据，不再生成 mock
        guard historyUsageStats.isEmpty else { return }
        
        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let self = self else { return }
            
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd"
            
            // 生成过去一年的 Mock 数据
            guard let startDate = formatter.date(from: "2024-12-20"),
                  let endDate = formatter.date(from: "2025-12-21") else { return }
            
            var mockHistory: [DailySummary] = []
            let calendar = Calendar.current
            let statsEngine = UsageStatsEngine()
            
            var currentDate = startDate
            while currentDate <= endDate {
                let dateString = formatter.string(from: currentDate)
                
                // 随机生成一些统计数据
                let totalDuration = Double.random(in: 14400...28800) // 4-8 hours
                let switches = Int.random(in: 50...200)
                
                var mockDailyStats: [String: AppUsageStats] = [:]
                // 模拟几个主要分类的应用
                let apps = [
                    ("Xcode", "com.apple.dt.Xcode", AppCategory.development),
                    ("Safari", "com.apple.Safari", AppCategory.productivity),
                    ("Slack", "com.tinyspeck.slackmacgap", AppCategory.communication),
                    ("Figma", "com.figma.Desktop", AppCategory.design)
                ]
                
                for (name, bid, cat) in apps {
                    var stats = AppUsageStats()
                    stats.bundleId = bid
                    stats.category = cat
                    stats.durationInSeconds = totalDuration * Double.random(in: 0.1...0.4)
                    mockDailyStats[name] = stats
                }
                
                // 模拟每小时活跃度
                var hourly: [Int: Double] = [:]
                for h in 9...18 {
                    hourly[h] = Double.random(in: 1800...3600)
                }
                
                let summary = statsEngine.createSummary(
                    date: dateString,
                    dailyStats: mockDailyStats,
                    totalSwitches: switches,
                    hourlyActivity: hourly
                )
                mockHistory.append(summary)
                
                guard let nextDate = calendar.date(byAdding: .day, value: 1, to: currentDate) else { break }
                currentDate = nextDate
            }
            
            DispatchQueue.main.async {
                self.historyUsageStats = mockHistory
                // 同时持久化，这样下次启动就不用重新生成了
                self.saveStats()
            }
        }
    }
}
