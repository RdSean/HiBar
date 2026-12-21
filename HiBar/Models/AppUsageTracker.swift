import Foundation
import AppKit
import Combine

enum TrackingMode: String, CaseIterable, Identifiable {
    case auto
    case forceWeighted
    case forceFrontmost
    
    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .auto:
            return NSLocalizedString("Auto (Recommended)", comment: "")
        case .forceWeighted:
            return NSLocalizedString("Detailed (Multi-window)", comment: "")
        case .forceFrontmost:
            return NSLocalizedString("Simple (Frontmost Only)", comment: "")
        }
    }
}

class AppUsageTracker: ObservableObject {
    // 这 4 个属性每秒都会在采样循环里更新；去掉 @Published，改为随 ActivityStore.revision（5 秒一次）或显式操作统一刷新 UI，避免每秒全应用重绘
    var dailyStats: [String: AppUsageStats] = [:]
    var totalSwitches: Int = 0
    @Published var historyUsageStats: [DailySummary] = []
    var currentHourlyActivity: [Int: Double] = [:]
    var currentIdleHourlyActivity: [Int: Double] = [:] // 今日小时分布
    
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
    @Published var idleThreshold: TimeInterval = SessionMonitor.shared.idleThreshold {
        didSet {
            SessionMonitor.shared.idleThreshold = idleThreshold
        }
    }

    @Published var trackingMode: TrackingMode = .auto {
        didSet {
            UserDefaults.standard.set(trackingMode.rawValue, forKey: "trackingMode")
        }
    }
    
    @Published var minWindowAreaRatio: Double = 0.05 {
        didSet {
            let clamped = max(0.001, min(minWindowAreaRatio, 0.5))
            if clamped != minWindowAreaRatio {
                minWindowAreaRatio = clamped
                return
            }
            UserDefaults.standard.set(minWindowAreaRatio, forKey: "minWindowAreaRatio")
            WindowMonitor.shared.minWindowAreaRatio = CGFloat(minWindowAreaRatio)
        }
    }
    
    @Published var includeSoftExcludedApps: Bool = false {
        didSet {
            UserDefaults.standard.set(includeSoftExcludedApps, forKey: "includeSoftExcludedApps")
        }
    }
    
    @Published var isWindowTrackingDegraded: Bool = false
    private let idleAppName = NSLocalizedString("Idle", comment: "App name for idle time")
    
    private let statsEngine = UsageStatsEngine()
    let activityStore = ActivityStore.shared
    var webCategorizer: WebCategorizer { statsEngine.webCategorizer } // Expose for UI
    var appCategorizer: AppCategorizer? { statsEngine.appCategorizer } // Expose for UI
    @Published private(set) var lastBackupURL: URL? = nil
    @Published private(set) var cleanedMockDaysCount: Int = UserDefaults.standard.integer(forKey: "cleanedMockDaysCount")

    // MARK: - 指标缓存与历史文件存储

    private struct MetricsCacheKey: Equatable {
        let revision: Int
        let rulesVersion: Int
        let isTodayFallback: Bool
        let summaryCount: Int
    }
    private var rulesVersion: Int = 0
    private var metricsCache: [String: (key: MetricsCacheKey, metrics: DayProductivityMetrics)] = [:]
    private var historyDirty = false
    private let historyFileURL: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = base.appendingPathComponent("HiBar", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("history.json")
    }()
    private static let shortDayLabelFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "M/d"
        return f
    }()
    
    private var categorizerCancellables = Set<AnyCancellable>()
    
    private func setupCategorizerObservation() {
        // Observe appCategorizer
        if let appCat = appCategorizer {
            appCat.objectWillChange
                .sink { [weak self] _ in
                    self?.invalidateMetricsCache()
                    self?.objectWillChange.send()
                    // Mark recalculation as needed when rules change
                    self?.isRecalculationNeeded = true
                }
                .store(in: &categorizerCancellables)
        }
        
        // Observe webCategorizer
        webCategorizer.objectWillChange
            .sink { [weak self] _ in
                self?.invalidateMetricsCache()
                self?.objectWillChange.send()
                // Mark recalculation as needed when rules change
                self?.isRecalculationNeeded = true
            }
            .store(in: &categorizerCancellables)
    }

    private func invalidateMetricsCache() {
        rulesVersion &+= 1
        metricsCache.removeAll(keepingCapacity: true)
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
    
    private var cancellables = Set<AnyCancellable>()
    var lastSaveDate: String
    
    static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()
    
    init() {
        self.lastSaveDate = Self.dateFormatter.string(from: Date())

        if let raw = UserDefaults.standard.string(forKey: "trackingMode"),
           let mode = TrackingMode(rawValue: raw) {
            self.trackingMode = mode
        }

        let savedRatio = UserDefaults.standard.double(forKey: "minWindowAreaRatio")
        if savedRatio > 0 {
            self.minWindowAreaRatio = max(0.001, min(savedRatio, 0.5))
        }

        if UserDefaults.standard.object(forKey: "includeSoftExcludedApps") != nil {
            self.includeSoftExcludedApps = UserDefaults.standard.bool(forKey: "includeSoftExcludedApps")
        }
        
        // 加载目标设定
        if let target = UserDefaults.standard.object(forKey: "dailyTargetDuration") as? Double {
            self.dailyTargetDuration = target
        }
        
        setupCategorizerObservation()
        loadStats()

        WindowMonitor.shared.minWindowAreaRatio = CGFloat(minWindowAreaRatio)

        // 清理早期版本自动生成的 Mock 数据（2025-12-21 及以前且没有 appStats 的条目；先备份）
        cleanupLegacyMockDataIfNeeded()

        // 监听时间线刷新（每 5 秒最多一次），驱动仪表盘与菜单栏更新
        activityStore.$revision
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.metricsCache.removeValue(forKey: self?.lastSaveDate ?? "")
                self?.objectWillChange.send()
            }
            .store(in: &cancellables)

        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.saveStats()
        }

        // Setup new tracking logic
        setupTracking()
    }

    // MARK: - 效率指标查询

    func metrics(for date: String) -> DayProductivityMetrics {
        let day = activityStore.day(for: date)
        let hasSegments = !(day?.segments.isEmpty ?? true)
        let key = MetricsCacheKey(
            revision: date == lastSaveDate ? activityStore.revision : 0,
            rulesVersion: rulesVersion,
            isTodayFallback: !hasSegments && date == lastSaveDate,
            summaryCount: historyUsageStats.count
        )
        if let cached = metricsCache[date], cached.key == key {
            return cached.metrics
        }

        let computed: DayProductivityMetrics
        if let day, !day.segments.isEmpty {
            computed = ProductivityMetricsCalculator.compute(
                day: day,
                appCategorizer: appCategorizer,
                webCategorizer: webCategorizer
            )
        } else if date == lastSaveDate {
            let todaySummary = statsEngine.createSummary(
                date: date,
                dailyStats: dailyStats,
                totalSwitches: totalSwitches,
                hourlyActivity: currentHourlyActivity,
                hourlyIdleDuration: currentIdleHourlyActivity
            )
            computed = ProductivityMetricsCalculator.compute(
                summary: todaySummary,
                appCategorizer: appCategorizer,
                webCategorizer: webCategorizer
            )
        } else if let summary = historyUsageStats.first(where: { $0.date == date }) {
            computed = ProductivityMetricsCalculator.compute(
                summary: summary,
                appCategorizer: appCategorizer,
                webCategorizer: webCategorizer
            )
        } else {
            computed = .empty(date: date)
        }

        if metricsCache.count > 64 { metricsCache.removeAll(keepingCapacity: true) }
        metricsCache[date] = (key, computed)
        return computed
    }

    /// 包含今天和所有历史日期的可用日期列表（倒序）
    var availableDates: [String] {
        var dates = Set(historyUsageStats.map(\.date))
        dates.insert(lastSaveDate)
        return dates.sorted(by: >)
    }

    /// 最近 7 天（含 endDate）趋势数据
    func weeklyTrend(endingOn endDate: String) -> [DailyTrendPoint] {
        guard let end = Self.dateFormatter.date(from: endDate) else { return [] }
        let cal = Calendar.current
        var points: [DailyTrendPoint] = []
        for offset in stride(from: -6, through: 0, by: 1) {
            guard let d = cal.date(byAdding: .day, value: offset, to: end) else { continue }
            let ds = Self.dateFormatter.string(from: d)
            let m = metrics(for: ds)
            points.append(DailyTrendPoint(
                id: ds, date: ds, label: Self.shortDayLabelFormatter.string(from: d),
                activeDuration: m.activeDuration,
                productiveDuration: m.productiveDuration,
                distractingDuration: m.distractingDuration,
                score: m.productivityScore
            ))
        }
        return points
    }

    /// 上周同一天的得分对比（返回差值）
    func lastWeekSameDayScoreDelta(for date: String) -> Int? {
        guard let d = Self.dateFormatter.date(from: date),
              let prev = Calendar.current.date(byAdding: .day, value: -7, to: d),
              let curScore = metrics(for: date).productivityScore,
              let prevScore = metrics(for: Self.dateFormatter.string(from: prev)).productivityScore else {
            return nil
        }
        return curScore - prevScore
    }

    /// 历史和今天用过的所有 App（用于规则管理页展示）
    func allUsedApps() -> [(appName: String, bundleId: String?, duration: TimeInterval)] {
        var acc: [String: (name: String, bundleId: String?, duration: TimeInterval)] = [:]
        func merge(name: String, bundleId: String?, duration: TimeInterval) {
            guard name != idleAppName, name != "Idle" else { return }
            let key = bundleId ?? "name:\(name)"
            if let old = acc[key] {
                acc[key] = (old.name.isEmpty ? name : old.name, old.bundleId ?? bundleId, old.duration + duration)
            } else {
                acc[key] = (name, bundleId, duration)
            }
        }
        for (name, stats) in dailyStats {
            merge(name: name, bundleId: stats.bundleId, duration: stats.durationInSeconds)
        }
        for summary in historyUsageStats {
            for (name, stats) in summary.appStats {
                merge(name: name, bundleId: stats.bundleId, duration: stats.durationInSeconds)
            }
        }
        return acc.values.map { ($0.name, $0.bundleId, $0.duration) }.sorted { $0.duration > $1.duration }
    }

    private func cleanupLegacyMockDataIfNeeded() {
        let key = "didCleanupLegacyMockData_v1"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        let mockCandidates = historyUsageStats.filter { $0.date <= "2025-12-21" && $0.appStats.isEmpty }
        guard !mockCandidates.isEmpty else {
            UserDefaults.standard.set(true, forKey: key)
            return
        }
        // 先完整备份
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let backupDir = base.appendingPathComponent("HiBar/backups", isDirectory: true)
        try? FileManager.default.createDirectory(at: backupDir, withIntermediateDirectories: true)
        let backupURL = backupDir.appendingPathComponent("history-before-mock-cleanup-\(lastSaveDate).json")
        if let data = try? JSONEncoder().encode(historyUsageStats) {
            try? data.write(to: backupURL, options: .atomic)
            lastBackupURL = backupURL
        }
        historyUsageStats.removeAll { $0.date <= "2025-12-21" && $0.appStats.isEmpty }
        historyDirty = true
        invalidateMetricsCache()
        cleanedMockDaysCount = mockCandidates.count
        UserDefaults.standard.set(cleanedMockDaysCount, forKey: "cleanedMockDaysCount")
        UserDefaults.standard.set(true, forKey: key)
        saveStats()
        NSLog("[HiBar][UsageTracker] Cleaned \(mockCandidates.count) legacy mock days; backup at \(backupURL.path)")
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
                        for (domain, ws) in updatedStats.webStats {
                            var updatedWS = ws
                            updatedWS.category = self.statsEngine.webCategorizer.classify(url: "https://\(domain)/").category
                            updatedStats.webStats[domain] = updatedWS
                        }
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
                for (domain, ws) in updatedStats.webStats {
                    var updatedWS = ws
                    updatedWS.category = self.statsEngine.webCategorizer.classify(url: "https://\(domain)/").category
                    updatedStats.webStats[domain] = updatedWS
                }
                updatedDaily[appName] = updatedStats
            }
            
            // Switch back to main for updates
            DispatchQueue.main.async {
                self.historyUsageStats = updatedHistory
                self.dailyStats = updatedDaily
                self.historyDirty = true
                self.invalidateMetricsCache()
                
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
    
    /// 清除特定时间段的历史统计数据
    /// - Parameters:
    ///   - startDate: 开始日期 (yyyy-MM-dd)
    ///   - endDate: 结束日期 (yyyy-MM-dd)
    func clearHistoryData(from startDate: String, to endDate: String) {
        let originalCount = historyUsageStats.count
        historyUsageStats.removeAll { summary in
            summary.date >= startDate && summary.date <= endDate
        }
        
        // 如果包含今天，也要清除今天的数据
        let today = lastSaveDate
        if today >= startDate && today <= endDate {
            dailyStats = [:]
            totalSwitches = 0
            currentHourlyActivity = [:]
            currentIdleHourlyActivity = [:]
        }
        
        if historyUsageStats.count != originalCount || (today >= startDate && today <= endDate) {
            if historyUsageStats.count != originalCount { historyDirty = true }
            invalidateMetricsCache()
            saveStats()
            objectWillChange.send()
            print("Cleared history data from \(startDate) to \(endDate)")
        }
    }
    
    // MARK: - Tracking Logic (New Architecture)
    
    private let sessionMonitor = SessionMonitor.shared
    private let windowMonitor = WindowMonitor.shared
    private let activityMonitor = ActivityMonitor.shared
    private let exclusionManager = ExclusionManager.shared
    
    private var trackingTimer: Timer?
    private var lastFrontmostBundleId: String?
    
    // Time interval for tracking loop (1 second)
    private let trackingInterval: TimeInterval = 1.0
    
    private func setupTracking() {
        // 后台采样浏览器当前网址（每 2 秒一次，避免在主线程执行 AppleScript）
        BrowserMonitor.shared.start()

        // Start Tracking Loop
        trackingTimer = Timer.scheduledTimer(withTimeInterval: trackingInterval, repeats: true) { [weak self] _ in
            self?.trackUsage()
        }
        
        // Start Save Loop (every 60s)
        Timer.publish(every: 60, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                self?.checkDayTransition()
                self?.saveStats()
                self?.activityStore.saveIfNeeded()
            }
            .store(in: &cancellables)
    }

    private func trackUsage() {
        // 1. Determine Effective State
        var effectiveState = sessionMonitor.state

        let isScreenCaptureAuthorized = windowMonitor.isScreenCaptureAuthorized()
        let shouldUseWindows: Bool
        switch trackingMode {
        case .auto:
            shouldUseWindows = isScreenCaptureAuthorized
        case .forceWeighted:
            shouldUseWindows = isScreenCaptureAuthorized
        case .forceFrontmost:
            shouldUseWindows = false
        }
        isWindowTrackingDegraded = !shouldUseWindows
        let visibleWindows = shouldUseWindows ? windowMonitor.getVisibleWindows() : []
        
        // If system thinks it's idle, check if the frontmost app prevents idle (e.g. Video Player)
        if effectiveState == .idle {
            if let frontmost = NSWorkspace.shared.frontmostApplication,
               let bundleId = frontmost.bundleIdentifier {
                if exclusionManager.evaluate(bundleId: bundleId, appName: frontmost.localizedName) == .preventIdle {
                    effectiveState = .active
                }
            }
        }
        
        // 2. Handle State
        switch effectiveState {
        case .active:
            recordTimelineSample(isIdle: false)
            trackActiveUsage(visibleWindows: visibleWindows)
        case .idle:
            recordTimelineSample(isIdle: true)
            trackIdleUsage()
        case .locked, .sleeping:
            activityStore.record(nil, at: Date(), interval: trackingInterval)
            break
        }
    }

    private func recordTimelineSample(isIdle: Bool) {
        let now = Date()
        if isIdle {
            activityStore.record(
                ActivitySample(app: idleAppName, bundleId: nil, url: nil, title: nil, idle: true),
                at: now, interval: trackingInterval
            )
            return
        }
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.activationPolicy == .regular,
              let bundleId = app.bundleIdentifier else {
            activityStore.record(nil, at: now, interval: trackingInterval)
            return
        }
        let appName = app.localizedName ?? bundleId
        let policy = exclusionManager.evaluate(bundleId: bundleId, appName: appName)
        if policy == .hardExclude || policy == .idleTrigger || (policy == .softExclude && !includeSoftExcludedApps) {
            activityStore.record(nil, at: now, interval: trackingInterval)
            return
        }
        var sanitizedURL: String? = nil
        if BrowserType.from(bundleId: bundleId) != .unknown,
           let rawURL = BrowserMonitor.shared.currentURL(for: bundleId) {
            sanitizedURL = URLProcessor.sanitizedURL(rawURL)
        }
        let windowTitle = WindowTitleSampler.shared.title(for: app.processIdentifier)
        activityStore.record(
            ActivitySample(app: appName, bundleId: bundleId, url: sanitizedURL, title: windowTitle, idle: false),
            at: now, interval: trackingInterval
        )
    }
    
    private func trackActiveUsage(visibleWindows: [WindowInfo]) {
        let frontmostApp = NSWorkspace.shared.frontmostApplication
        let frontmostBundleId = frontmostApp?.bundleIdentifier
        let frontmostName = frontmostApp?.localizedName
        
        var isFrontmostTrackable = false
        if let app = frontmostApp,
           app.activationPolicy == .regular,
           let bundleId = frontmostBundleId {
            let policy = exclusionManager.evaluate(bundleId: bundleId, appName: frontmostName)
            if policy != .hardExclude && policy != .idleTrigger && (policy != .softExclude || includeSoftExcludedApps) {
                isFrontmostTrackable = true
            }
        }
        if isWindowTrackingDegraded {
            guard isFrontmostTrackable, let bundleId = frontmostBundleId else { return }
            
            if bundleId != lastFrontmostBundleId {
                totalSwitches += 1
                lastFrontmostBundleId = bundleId
                
                let appName = frontmostName ?? "Unknown"
                statsEngine.updateStats(
                    dailyStats: &dailyStats,
                    appName: appName,
                    bundleId: bundleId,
                    duration: 0,
                    isSwitch: true
                )
            }
            
            let appName = frontmostName ?? "Unknown"
            let duration = trackingInterval
            let now = Date()
            let hour = Calendar.current.component(.hour, from: now)
            
            statsEngine.updateStats(
                dailyStats: &dailyStats,
                appName: appName,
                bundleId: bundleId,
                duration: duration,
                isSwitch: false
            )
            
            currentHourlyActivity[hour, default: 0] += duration
            return
        }
        let mouseLocation = windowMonitor.getMouseLocation()
        
        // Track switches
        if isFrontmostTrackable, let currentFront = frontmostBundleId, currentFront != lastFrontmostBundleId {
            totalSwitches += 1
            lastFrontmostBundleId = currentFront
            
            // Increment switch count for the new frontmost app
            // We need app name. Try to get it from visibleWindows or NSRunningApplication
            let appName = frontmostName ?? "Unknown"
            
            statsEngine.updateStats(
                dailyStats: &dailyStats,
                appName: appName,
                bundleId: currentFront,
                duration: 0,
                isSwitch: true
            )
        }
        var appWindows: [String: [WindowInfo]] = [:] // BundleId -> Windows
        var appNames: [String: String] = [:] // BundleId -> AppName
        
        for window in visibleWindows {
            if window.activationPolicy != .regular {
                continue
            }
            
            let policy = exclusionManager.evaluate(bundleId: window.bundleId, appName: window.ownerName)

            if policy == .hardExclude || policy == .idleTrigger || (policy == .softExclude && !includeSoftExcludedApps) {
                continue
            }
            
            guard let bundleId = window.bundleId else { continue }
            appWindows[bundleId, default: []].append(window)
            appNames[bundleId] = window.ownerName
        }
        
        // 2. Calculate Weights
        var appWeights: [String: Double] = [:]
        var totalWeight: Double = 0.0
        
        for (bundleId, windows) in appWindows {
            let isFrontmost = (bundleId == frontmostBundleId)
            
            // Check mouse over (any window of this app)
            var isMouseOver = false
            if let mousePt = mouseLocation {
                // Check if mouse is inside any window of this app
                // Note: windows are in CG coordinates (Top-Left), mouse is global.
                // We need to ensure coordinate systems match.
                // window.frame is from CGWindowList (Global Display Coords).
                // mouseLocation from CGEvent is Global Display Coords.
                // So contains check is valid.
                isMouseOver = windows.contains { $0.frame.contains(mousePt) }
            }
            
            // Check visibility (implied by being in visibleWindows)
            let isVisible = true
            
            // Recent Input: ActivityMonitor tracks global input.
            // We can ask ActivityMonitor if there was recent input?
            // Or just pass `true` if we know this app received input?
            // Current `ActivityMonitor` tracks global input timestamp.
            // But we don't know *which* app received it easily without accessibility API.
            // We can assume Frontmost App receives keyboard input.
            // Mouse input is tricky.
            // Let's use `ActivityMonitor.shared.lastInputTime` to determine "Global Recent Input".
            // If global recent input exists, we attribute it to Frontmost app (for keyboard) or MouseOver app?
            // Simpler: Just pass `isFrontmost` and `isMouseOver`.
            // ActivityMonitor.calculateWeight uses `recentInput` param.
            // We can infer `recentInput` = (TimeSinceLastInput < 5s).
            let recentInput = activityMonitor.isInputActive(threshold: 5.0)
            
            // Refine recentInput: Only applies to Frontmost (Keyboard) or MouseOver (Mouse)?
            // For now, apply to this app if it is frontmost or mouseover.
            let appHasInput = recentInput && (isFrontmost || isMouseOver)
            
            let weight = activityMonitor.calculateWeight(
                isFrontmost: isFrontmost,
                isMouseOver: isMouseOver,
                isVisible: isVisible,
                recentInput: appHasInput
            )
            
            appWeights[bundleId] = weight
            totalWeight += weight
        }
        
        // 3. Distribute Duration
        guard totalWeight > 0 else { return }
        
        let now = Date()
        let hour = Calendar.current.component(.hour, from: now)
        
        for (bundleId, weight) in appWeights {
            let duration = trackingInterval * (weight / totalWeight)
            let appName = appNames[bundleId] ?? "Unknown"
            
            // Update Stats
            statsEngine.updateStats(
                dailyStats: &dailyStats,
                appName: appName,
                bundleId: bundleId,
                duration: duration,
                isSwitch: false // We handle switches separately
            )
            
            // Update Hourly
            currentHourlyActivity[hour, default: 0] += duration
        }
    }
    
    private func trackIdleUsage() {
        // Track "Idle" as a pseudo-app
        let duration = trackingInterval
        statsEngine.updateStats(
            dailyStats: &dailyStats,
            appName: idleAppName,
            bundleId: nil,
            duration: duration,
            isSwitch: false
        )
        
        let hour = Calendar.current.component(.hour, from: Date())
        currentHourlyActivity[hour, default: 0] += duration // Optional: Include idle in total activity?
        // Usually Idle is excluded from "Activity", but included in "Timeline".
        // `currentHourlyActivity` usually means "Total Time Tracked".
        
        currentIdleHourlyActivity[hour, default: 0] += duration
    }
    
    // ... Rest of the class ...
    
    private func checkDayTransition() {
        let today = Self.dateFormatter.string(from: Date())
        
        if today != lastSaveDate {
            // New day detected
            // updateCurrentAppDuration() was removed as we track continuously
            
            let summary = statsEngine.createSummary(
                date: lastSaveDate,
                dailyStats: dailyStats,
                totalSwitches: totalSwitches,
                hourlyActivity: currentHourlyActivity,
                hourlyIdleDuration: currentIdleHourlyActivity
            )
            
            if !historyUsageStats.contains(where: { $0.date == lastSaveDate }) {
                historyUsageStats.append(summary)
                historyDirty = true
            }
            
            dailyStats = [:]
            totalSwitches = 0
            currentHourlyActivity = [:]
            currentIdleHourlyActivity = [:]
            lastSaveDate = today
            invalidateMetricsCache()
            saveStats()
            objectWillChange.send()
        }
    }
    
    private func saveStats() {
        if let encoded = try? JSONEncoder().encode(dailyStats) {
            UserDefaults.standard.set(encoded, forKey: "dailyAppUsageStats")
        }
        // 历史汇总存独立 JSON 文件，且仅在数据变化时（跨天/重算/清理）落盘，避免每 60 秒全量写 UserDefaults
        if historyDirty, let encodedHistory = try? JSONEncoder().encode(historyUsageStats) {
            do {
                try encodedHistory.write(to: historyFileURL, options: .atomic)
                historyDirty = false
            } catch {
                NSLog("[HiBar][UsageTracker] Failed to save history.json: \(error)")
            }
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
        
        // 优先从 history.json 读取；若不存在则从旧的 UserDefaults 一次性迁移并清理大字段
        if let data = try? Data(contentsOf: historyFileURL),
           let decoded = try? JSONDecoder().decode([DailySummary].self, from: data) {
            self.historyUsageStats = decoded
        } else if let data = UserDefaults.standard.data(forKey: "historyUsageStats"),
                  let decoded = try? JSONDecoder().decode([DailySummary].self, from: data) {
            self.historyUsageStats = decoded
            if (try? data.write(to: historyFileURL, options: .atomic)) != nil {
                UserDefaults.standard.removeObject(forKey: "historyUsageStats")
                NSLog("[HiBar][UsageTracker] Migrated historyUsageStats to \(historyFileURL.path)")
            }
        }
        
        if let data = UserDefaults.standard.data(forKey: "currentHourlyActivity"),
           let decoded = try? JSONDecoder().decode([Int: Double].self, from: data) {
            self.currentHourlyActivity = decoded
        }
        if let data = UserDefaults.standard.data(forKey: "currentIdleHourlyActivity"),
           let decoded = try? JSONDecoder().decode([Int: Double].self, from: data) {
            self.currentIdleHourlyActivity = decoded
        }
        // 修复跨天丢数据：必须先加载昨天的明细，再执行 checkDayTransition() 结算
        if let data = UserDefaults.standard.data(forKey: "dailyAppUsageStats"),
           let decoded = try? JSONDecoder().decode([String: AppUsageStats].self, from: data) {
            self.dailyStats = decoded
        }
        self.totalSwitches = UserDefaults.standard.integer(forKey: "totalAppSwitches")
        self.isRecalculationNeeded = UserDefaults.standard.bool(forKey: "isRecalculationNeeded")

        checkDayTransition()
    }
}
