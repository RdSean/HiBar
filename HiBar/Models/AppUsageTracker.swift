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
}

class AppUsageTracker: ObservableObject {
    @Published var dailyStats: [String: AppUsageStats] = [:]
    @Published var totalSwitches: Int = 0
    @Published var historyStats: [DailySummary] = []
    
    private var lastSwitchTime: Date?
    private var currentApp: String?
    private var cancellables = Set<AnyCancellable>()
    private var lastSaveDate: String
    
    init() {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        self.lastSaveDate = formatter.string(from: Date())
        
        setupNotifications()
        loadStats()
        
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
        
        var stats = dailyStats[app] ?? AppUsageStats()
        stats.durationInSeconds += duration
        dailyStats[app] = stats
        
        lastSwitchTime = now
    }
    
    private func checkDayTransition() {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        let today = formatter.string(from: Date())
        
        if today != lastSaveDate {
            // Before clearing, save summary to history
            updateCurrentAppDuration()
            
            let totalDuration = dailyStats.values.reduce(0) { $0 + $1.durationInSeconds }
            let summary = DailySummary(date: lastSaveDate, totalDuration: totalDuration, totalSwitches: totalSwitches)
            
            // Avoid duplicate entries for the same day
            if !historyStats.contains(where: { $0.date == lastSaveDate }) {
                historyStats.append(summary)
                // Keep only last 365 days
                if historyStats.count > 365 {
                    historyStats.removeFirst()
                }
            }
            
            dailyStats = [:]
            totalSwitches = 0
            lastSaveDate = today
            saveStats()
        }
    }
    
    private func saveStats() {
        if let encoded = try? JSONEncoder().encode(dailyStats) {
            UserDefaults.standard.set(encoded, forKey: "dailyAppUsageStats")
        }
        if let encodedHistory = try? JSONEncoder().encode(historyStats) {
            UserDefaults.standard.set(encodedHistory, forKey: "historyUsageStats")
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
            self.historyStats = decoded
        }
        
        checkDayTransition()
        
        if let data = UserDefaults.standard.data(forKey: "dailyAppUsageStats"),
           let decoded = try? JSONDecoder().decode([String: AppUsageStats].self, from: data) {
            self.dailyStats = decoded
        }
        self.totalSwitches = UserDefaults.standard.integer(forKey: "totalAppSwitches")
    }
}
