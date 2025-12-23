import Foundation

struct AppUsageStats: Codable {
    var switchCount: Int = 0
    var durationInSeconds: TimeInterval = 0
    var category: AppCategory = .uncategorized
    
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
    var categoryBreakdown: [String: TimeInterval] = [:] // Use String as key for Codable compatibility
}

class UsageStatsEngine {
    private let categorizer: UsageCategorizer
    
    init(categorizer: UsageCategorizer = RuleBasedCategorizer()) {
        self.categorizer = categorizer
    }
    
    func updateStats(dailyStats: inout [String: AppUsageStats], 
                     appName: String, 
                     bundleId: String?, 
                     duration: TimeInterval, 
                     isSwitch: Bool) {
        var stats = dailyStats[appName] ?? AppUsageStats()
        stats.durationInSeconds += duration
        if isSwitch {
            stats.switchCount += 1
        }
        // Update category if it's uncategorized or if we want to ensure it's up to date
        if stats.category == .uncategorized {
            stats.category = categorizer.categorize(appName: appName, bundleId: bundleId)
        }
        dailyStats[appName] = stats
    }
    
    func calculateCategoryBreakdown(dailyStats: [String: AppUsageStats]) -> [String: TimeInterval] {
        var breakdown: [String: TimeInterval] = [:]
        for stats in dailyStats.values {
            breakdown[stats.category.rawValue, default: 0] += stats.durationInSeconds
        }
        return breakdown
    }
    
    func createSummary(date: String, 
                       dailyStats: [String: AppUsageStats], 
                       totalSwitches: Int, 
                       hourlyActivity: [Int: Double]) -> DailySummary {
        let totalDuration = dailyStats.values.reduce(0) { $0 + $1.durationInSeconds }
        let breakdown = calculateCategoryBreakdown(dailyStats: dailyStats)
        
        return DailySummary(
            date: date,
            totalDuration: totalDuration,
            totalSwitches: totalSwitches,
            hourlyActivity: hourlyActivity,
            categoryBreakdown: breakdown
        )
    }
}
