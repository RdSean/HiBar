import SwiftUI

struct UsageStatsView: View {
    @ObservedObject var usageTracker: AppUsageTracker
    @AppStorage("todayAppsLimit") var todayAppsLimit: Int = 15
    @AppStorage("hideIdleStats") var hideIdleStats: Bool = false
    
    var sortedStats: [(key: String, value: AppUsageStats)] {
        let stats = usageTracker.dailyStats
        if hideIdleStats {
            return stats.filter { $0.value.category != .idle }
                .sorted { $0.value.durationInSeconds > $1.value.durationInSeconds }
        }
        return stats.sorted { $0.value.durationInSeconds > $1.value.durationInSeconds }
    }
    
    // 准备全量数据字典
    private var fullHistoryData: [String: DailySummary] {
        var data: [String: DailySummary] = [:]
        
        // 1. 填入历史数据
        for summary in usageTracker.historyUsageStats {
            if hideIdleStats {
                // 如果开启隐藏发呆，过滤掉历史记录中的发呆分类
                var filteredBreakdown = summary.categoryBreakdown
                filteredBreakdown.removeValue(forKey: AppCategory.idle.rawValue)
                let filteredTotal = filteredBreakdown.values.reduce(0.0, +)
                
                let filteredSummary = DailySummary(
                    date: summary.date,
                    totalDuration: filteredTotal,
                    totalSwitches: summary.totalSwitches,
                    hourlyActivity: summary.hourlyActivity, 
                    hourlyIdleDuration: summary.hourlyIdleDuration,
                    categoryBreakdown: filteredBreakdown
                )
                data[summary.date] = filteredSummary
            } else {
                data[summary.date] = summary
            }
        }
        
        // 2. 填入（覆盖）今日数据
        let todayStats = hideIdleStats ? usageTracker.dailyStats.values.filter { $0.category != .idle } : Array(usageTracker.dailyStats.values)
        let todayTotal = todayStats.reduce(0.0) { $0 + $1.durationInSeconds }
        let todaySwitches = todayStats.reduce(0) { $0 + $1.switchCount }
        
        var categoryBreakdown: [String: TimeInterval] = [:]
        for stats in todayStats {
            categoryBreakdown[stats.category.rawValue, default: 0] += stats.durationInSeconds
        }
        
        let todaySummary = DailySummary(
            date: usageTracker.lastSaveDate,
            totalDuration: todayTotal,
            totalSwitches: todaySwitches,
            hourlyActivity: usageTracker.currentHourlyActivity,
            hourlyIdleDuration: usageTracker.currentIdleHourlyActivity,
            categoryBreakdown: categoryBreakdown
        )
        data[usageTracker.lastSaveDate] = todaySummary
        
        return data
    }
    
    private var targetValue: Double {
        let maxVal = fullHistoryData.values.map { $0.totalDuration }.max() ?? usageTracker.dailyTargetDuration
        return max(maxVal, usageTracker.dailyTargetDuration)
    }
    
    // 分类统计汇总
    private var categoryBreakdown: [(category: AppCategory, duration: TimeInterval)] {
        var breakdown: [AppCategory: TimeInterval] = [:]
        let statsToCount = hideIdleStats ? usageTracker.dailyStats.values.filter { $0.category != .idle } : Array(usageTracker.dailyStats.values)
        for stats in statsToCount {
            breakdown[stats.category, default: 0] += stats.durationInSeconds
        }
        return breakdown.map { (category: $0.key, duration: $0.value) }.sorted { $0.duration > $1.duration }
    }
    
    private var categoryBreakdownView: some View {
        let total = categoryBreakdown.reduce(0) { $0 + $1.duration }
        guard total > 0 else { return AnyView(EmptyView()) }
        
        return AnyView(
            VStack(alignment: .leading, spacing: 6) {
                GeometryReader { geo in
                    HStack(spacing: 1) {
                        ForEach(categoryBreakdown, id: \.category.id) { item in
                            let width = CGFloat(item.duration / total) * geo.size.width
                            RoundedRectangle(cornerRadius: 1)
                                .fill(item.category.color)
                                .frame(width: max(0, width), height: 4)
                        }
                    }
                }
                .frame(height: 4)
                
                // 分类图例
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(categoryBreakdown, id: \.category.id) { item in
                            HStack(spacing: 4) {
                                Circle()
                                    .fill(item.category.color)
                                    .frame(width: 6, height: 6)
                                Text(item.category.displayName)
                                    .font(.system(size: 9))
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                }
            }
        )
    }
    
    // 统计摘要
    private var summaryText: some View {
        let statsToCount = hideIdleStats ? usageTracker.dailyStats.values.filter { $0.category != .idle } : Array(usageTracker.dailyStats.values)
        let todayTotal = statsToCount.reduce(0.0) { $0 + $1.durationInSeconds }
        let hours = Int(todayTotal / 3600)
        let minutes = Int((todayTotal.truncatingRemainder(dividingBy: 3600)) / 60)
        
        let productiveTotal = statsToCount.reduce(0.0) { total, stats in
            total + (stats.category.isProductive ? stats.durationInSeconds : 0)
        }
        let pHours = Int(productiveTotal / 3600)
        let pMinutes = Int((productiveTotal.truncatingRemainder(dividingBy: 3600)) / 60)
        
        let topApps = sortedStats.prefix(3).map { $0.key }.joined(separator: ", ")
        
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(String(format: NSLocalizedString("Today: %dh %dm", comment: ""), hours, minutes))
                    .font(.caption)
                    .bold()
                    .foregroundColor(.primary)
                
                Text(String(format: NSLocalizedString("Productive: %dh %dm", comment: ""), pHours, pMinutes))
                    .font(.caption)
                    .foregroundColor(.green)
            }
            
            if !topApps.isEmpty {
                Text(String(format: NSLocalizedString("Top Apps: %@", comment: ""), topApps))
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
        }
    }

    private func getAppIcon(bundleId: String?, appName: String, category: AppCategory) -> NSImage {
        // 1. 处理特殊情况：发呆 (Idle)
        if category == .idle {
            if let icon = NSImage(systemSymbolName: category.iconName, accessibilityDescription: nil) {
                return icon
            }
        }

        // 2. 优先通过 bundleId 获取 URL，再获取图标
        if let bid = bundleId, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bid) {
            return NSWorkspace.shared.icon(forFile: url.path)
        }
        
        // 3. 备选方案：通过通用图标
        return NSWorkspace.shared.icon(for: .application)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(NSLocalizedString("Usage History", comment: ""))
                .font(.caption)
                .bold()
                .foregroundColor(.primary)
                .padding(.top, 12)
            
            ContributionGraphView(
                data: fullHistoryData,
                targetValue: targetValue,
                blockColor: .blue
            )
            .padding(.bottom, 4)
            
            // 效率汇总
            summaryText
            
            categoryBreakdownView
            
            Divider()
            
            // 活跃时段图表
            ActivityPeriodView(hourlyActivity: usageTracker.getActivityFor24Hours(startingAt: 6, excludeIdle: hideIdleStats))
                .frame(height: 160)
            
            Divider()
            
            Text(NSLocalizedString("Today's Apps", comment: ""))
                .font(.caption)
                .bold()
                .foregroundColor(.primary)
            
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    if sortedStats.isEmpty {
                        Text(NSLocalizedString("No activity recorded yet today.", comment: ""))
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .padding(.vertical, 8)
                    } else {
                        ForEach(sortedStats.prefix(todayAppsLimit), id: \.key) { app, stats in
                            HStack(spacing: 8) {
                                Image(nsImage: getAppIcon(bundleId: stats.bundleId, appName: app, category: stats.category))
                                    .resizable()
                                    .frame(width: 16, height: 16)
                                
                                Text(app)
                                    .font(.caption)
                                    .lineLimit(1)
                                Spacer()
                                Text("\(stats.durationInMinutes)m · \(stats.switchCount)")
                                    .font(.caption.monospacedDigit())
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                }
            }
        }
    }
}
