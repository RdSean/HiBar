import Foundation

struct AppUsageStats: Codable {
    var bundleId: String?
    var switchCount: Int = 0
    var durationInSeconds: TimeInterval = 0
    var category: AppCategory = .uncategorized
    
    // Web specific stats (Optional, only for browsers)
    var webStats: [String: WebUsageStats] = [:] // Domain -> WebUsageStats
    
    var durationInMinutes: Int {
        return Int(durationInSeconds / 60)
    }
}

struct WebUsageStats: Codable {
    var duration: TimeInterval = 0
    var category: WebCategory = .uncategorized
    var visitCount: Int = 0
}

struct DailySummary: Codable, Identifiable {
    var id: String { date }
    let date: String
    let totalDuration: TimeInterval
    let totalSwitches: Int
    var hourlyActivity: [Int: Double] = [:] // 0-23
    var hourlyIdleDuration: [Int: Double] = [:] // 0-23, idle duration per hour
    var categoryBreakdown: [String: TimeInterval] = [:] // AppCategory.rawValue -> Duration
    
    // V2: Store detailed app stats for recalculation
    // Map: AppName -> (BundleId?, Duration, WebStats?)
    // Using a simplified struct to save space if needed, or just reuse AppUsageStats
    var appStats: [String: AppUsageStats] = [:]
    
    init(date: String, 
         totalDuration: TimeInterval, 
         totalSwitches: Int, 
         hourlyActivity: [Int: Double] = [:], 
         hourlyIdleDuration: [Int: Double] = [:], 
         categoryBreakdown: [String: TimeInterval] = [:],
         appStats: [String: AppUsageStats] = [:]) {
        self.date = date
        self.totalDuration = totalDuration
        self.totalSwitches = totalSwitches
        self.hourlyActivity = hourlyActivity
        self.hourlyIdleDuration = hourlyIdleDuration
        self.categoryBreakdown = categoryBreakdown
        self.appStats = appStats
    }

    enum CodingKeys: String, CodingKey {
        case date, totalDuration, totalSwitches, hourlyActivity, hourlyIdleDuration, categoryBreakdown, appStats
    }
    
    // Custom decoder to handle V1 (without appStats) and V2 (with appStats)
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        date = try container.decode(String.self, forKey: .date)
        totalDuration = try container.decode(TimeInterval.self, forKey: .totalDuration)
        totalSwitches = try container.decode(Int.self, forKey: .totalSwitches)
        hourlyActivity = try container.decode([Int: Double].self, forKey: .hourlyActivity)
        hourlyIdleDuration = try container.decodeIfPresent([Int: Double].self, forKey: .hourlyIdleDuration) ?? [:]
        categoryBreakdown = try container.decode([String: TimeInterval].self, forKey: .categoryBreakdown)
        
        // Decode appStats if present, otherwise empty
        appStats = try container.decodeIfPresent([String: AppUsageStats].self, forKey: .appStats) ?? [:]
    }
}

class UsageStatsEngine {
    private let categorizer: UsageCategorizer
    let webCategorizer = WebCategorizer()
    // Expose appCategorizer if it's the specific type we expect, for UI binding
    var appCategorizer: AppCategorizer? {
        return categorizer as? AppCategorizer
    }
    
    init(categorizer: UsageCategorizer = AppCategorizer()) {
        self.categorizer = categorizer
    }
    
    func updateStats(dailyStats: inout [String: AppUsageStats], 
                     appName: String, 
                     bundleId: String?, 
                     duration: TimeInterval, 
                     isSwitch: Bool) {
        var stats = dailyStats[appName] ?? AppUsageStats()
        if let bid = bundleId {
            stats.bundleId = bid
        }
        stats.durationInSeconds += duration
        if isSwitch {
            stats.switchCount += 1
        }
        
        // 1. App Categorization
        // 总是重新分类以确保规则变更能立即生效，且能利用最新的 bundleId 信息
        stats.category = categorizer.categorize(appName: appName, bundleId: stats.bundleId)
        
        // 2. Browser / Web Categorization Logic
        if let bid = bundleId, let browserType = getBrowserType(from: bid) {
            // If it is a browser, try to get current URL and categorize it
            // Note: This is a synchronous call in update loop. 
            // In production, we might want to cache the last active URL or fetch it asynchronously.
            // For simplicity in this iteration, we fetch it here but be mindful of AppleScript perf.
            
            // Only fetch URL if duration > 0 (tracking time) or isSwitch (just switched to it)
            // To avoid excessive AppleScript calls, we might want to rate limit this or only do it on switch/periodic checks.
            // Here we do a simple check:
            
            if let url = BrowserMonitor.getActiveURL(for: browserType) {
                let (webCat, domain) = webCategorizer.categorize(url: url)
                
                if let domain = domain {
                    var webStat = stats.webStats[domain] ?? WebUsageStats(category: webCat)
                    // If we are tracking duration, add it to this domain
                    // NOTE: This assumes the user stayed on this domain for the whole 'duration'.
                    // In reality, user might switch tabs. 
                    // For V1, we assume active tab doesn't change frequently within the timer tick (1s or 60s).
                    if !isSwitch {
                        webStat.duration += duration
                    } else {
                        webStat.visitCount += 1
                    }
                    stats.webStats[domain] = webStat
                    
                    // Override App Category based on Web Category (Mapping)
                    // E.g. Chrome is 'Productivity' by default, but if on YouTube, it becomes 'Entertainment'
                    // This makes the top-level stats more accurate.
                    // We only override if we have a valid mapping.
                    // However, an App might visit multiple domains in one session. 
                    // This simple override updates the *App's* category for the *entire* daily entry based on the *latest* domain, which is wrong.
                    // We should probably NOT override the App's static category here, 
                    // OR we need to split AppUsageStats into finer time slices (too complex for now).
                    // BETTER APPROACH: 
                    // Keep App Category static (e.g. Browser = Productivity/Utility).
                    // BUT when calculating 'CategoryBreakdown' for the chart, we can look into webStats.
                    
                    // Alternative: Dynamic Category? 
                    // For now, let's keep App Category as is (Productivity), 
                    // but we can expose a 'Refined Category' in the UI if needed.
                }
            }
        }
        
        dailyStats[appName] = stats
    }
    
    private func getBrowserType(from bundleId: String) -> BrowserType? {
        let type = BrowserType.from(bundleId: bundleId)
        return type == .unknown ? nil : type
    }
    
    func calculateCategoryBreakdown(dailyStats: [String: AppUsageStats]) -> [String: TimeInterval] {
        var breakdown: [String: TimeInterval] = [:]
        
        for stats in dailyStats.values {
            // Refined Breakdown Logic:
            // If the app has webStats, use them to distribute duration into categories
            if !stats.webStats.isEmpty {
                let totalWebDuration = stats.webStats.values.reduce(0) { $0 + $1.duration }
                
                // 1. Distribute web duration
                for webStat in stats.webStats.values {
                    let mappedCat = webStat.category.appCategory
                    breakdown[mappedCat.rawValue, default: 0] += webStat.duration
                }
                
                // 2. Remaining duration (app usage - web usage tracked) goes to App's default category
                // This handles time where URL capture failed or was ignored.
                let remaining = max(0, stats.durationInSeconds - totalWebDuration)
                if remaining > 0 {
                    breakdown[stats.category.rawValue, default: 0] += remaining
                }
            } else {
                // No web stats, just use App category
                breakdown[stats.category.rawValue, default: 0] += stats.durationInSeconds
            }
        }
        return breakdown
    }
    
    func createSummary(date: String, 
                       dailyStats: [String: AppUsageStats], 
                       totalSwitches: Int, 
                       hourlyActivity: [Int: Double],
                       hourlyIdleDuration: [Int: Double] = [:]) -> DailySummary {
        let totalDuration = dailyStats.values.reduce(0) { $0 + $1.durationInSeconds }
        let breakdown = calculateCategoryBreakdown(dailyStats: dailyStats)
        
        return DailySummary(
            date: date,
            totalDuration: totalDuration,
            totalSwitches: totalSwitches,
            hourlyActivity: hourlyActivity,
            hourlyIdleDuration: hourlyIdleDuration,
            categoryBreakdown: breakdown,
            appStats: dailyStats // Save detailed stats
        )
    }
}
