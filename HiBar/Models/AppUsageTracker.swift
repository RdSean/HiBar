import Foundation
import AppKit
import Combine

struct AppUsageStats: Codable {
    var switchCount: Int = 0
    var durationInSeconds: TimeInterval = 0
    
    var durationInMinutes: Int {
        return Int(durationInSeconds / 60)
    }
}

struct DailySummary: Codable, Identifiable {
    var id: String { date }
    let date: String
    let totalDuration: TimeInterval
    let totalSwitches: Int
    var hourlyActivity: [Int: Double] = [:] // 0-23
}

class AppUsageTracker: ObservableObject {
    @Published var dailyStats: [String: AppUsageStats] = [:]
    @Published var totalSwitches: Int = 0
    @Published var historyUsageStats: [DailySummary] = []
    @Published var currentHourlyActivity: [Int: Double] = [:] // 今日小时分布
    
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
        if let current = NSWorkspace.shared.frontmostApplication?.localizedName {
            self.currentApp = current
            self.lastSwitchTime = Date()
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
        if let current = NSWorkspace.shared.frontmostApplication?.localizedName {
            currentApp = current
            lastSwitchTime = Date()
        }
    }
    
    @objc private func appDidActivate(notification: Notification) {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              let appName = app.localizedName else { return }
        
        DispatchQueue.main.async {
            self.handleAppSwitch(to: appName)
        }
    }
    
    private func handleAppSwitch(to newApp: String) {
        checkDayTransition()
        
        let now = Date()
        
        // Update duration for the previous app
        if let lastApp = currentApp, let lastTime = lastSwitchTime {
            let duration = now.timeIntervalSince(lastTime)
            var stats = dailyStats[lastApp] ?? AppUsageStats()
            stats.durationInSeconds += duration
            dailyStats[lastApp] = stats
        }
        
        // Update for new app
        currentApp = newApp
        lastSwitchTime = now
        totalSwitches += 1
        
        var stats = dailyStats[newApp] ?? AppUsageStats()
        stats.switchCount += 1
        dailyStats[newApp] = stats
    }
    
    private func updateCurrentAppDuration() {
        guard let app = currentApp, let lastTime = lastSwitchTime else { return }
        let now = Date()
        let duration = now.timeIntervalSince(lastTime)
        
        // 更新 App 统计
        var stats = dailyStats[app] ?? AppUsageStats()
        stats.durationInSeconds += duration
        dailyStats[app] = stats
        
        // 更新小时分布
        let hour = Calendar.current.component(.hour, from: lastTime)
        currentHourlyActivity[hour, default: 0] += duration
        
        lastSwitchTime = now
    }
    
    private func checkDayTransition() {
        let today = Self.dateFormatter.string(from: Date())
        
        if today != lastSaveDate {
            updateCurrentAppDuration()
            
            let totalDuration = dailyStats.values.reduce(0) { $0 + $1.durationInSeconds }
            let summary = DailySummary(
                date: lastSaveDate, 
                totalDuration: totalDuration, 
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
                
                mockHistory.append(DailySummary(
                    date: dateString,
                    totalDuration: duration,
                    totalSwitches: switches,
                    hourlyActivity: hourly
                ))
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
