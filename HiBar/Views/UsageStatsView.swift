import SwiftUI

struct UsageStatsView: View {
    @ObservedObject var usageTracker: AppUsageTracker
    
    var sortedStats: [(key: String, value: AppUsageStats)] {
        usageTracker.dailyStats.sorted { $0.value.durationInSeconds > $1.value.durationInSeconds }
    }
    
    // 准备全量数据字典
    private var fullHistoryData: [String: Double] {
        var data: [String: Double] = [:]
        
        // 1. 填入历史数据
        for summary in usageTracker.historyUsageStats {
            data[summary.date] = summary.totalDuration
        }
        
        // 2. 填入（覆盖）今日数据
        let todayTotal = usageTracker.dailyStats.values.reduce(0.0) { $0 + $1.durationInSeconds }
        data[usageTracker.lastSaveDate] = todayTotal
        
        return data
    }
    
    private var targetValue: Double {
        let maxVal = fullHistoryData.values.max() ?? 3600
        return max(maxVal, 3600)
    }
    
    // 统计摘要
    private var summaryText: some View {
        let todayTotal = usageTracker.dailyStats.values.reduce(0.0) { $0 + $1.durationInSeconds }
        let hours = Int(todayTotal / 3600)
        let minutes = Int((todayTotal.truncatingRemainder(dividingBy: 3600)) / 60)
        
        let topApps = sortedStats.prefix(3).map { $0.key }.joined(separator: ", ")
        
        return VStack(alignment: .leading, spacing: 4) {
            Text(String(format: NSLocalizedString("Today: %dh %dm", comment: ""), hours, minutes))
                .font(.caption)
                .bold()
                .foregroundColor(.primary)
            
            if !topApps.isEmpty {
                Text(String(format: NSLocalizedString("Top Apps: %@", comment: ""), topApps))
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
        }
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
            
            Divider()
            
            // 活跃时段图表
            ActivityPeriodView(hourlyActivity: usageTracker.getActivityFor24Hours(startingAt: 6))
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
                        ForEach(sortedStats, id: \.key) { app, stats in
                            HStack {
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
