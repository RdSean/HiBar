import SwiftUI

struct UsageStatsView: View {
    @ObservedObject var usageTracker: AppUsageTracker
    
    var sortedStats: [(key: String, value: AppUsageStats)] {
        usageTracker.dailyStats.sorted { $0.value.durationInSeconds > $1.value.durationInSeconds }
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ContributionGraphView(history: usageTracker.historyStats)
            
            VStack(alignment: .leading, spacing: 8) {
                Text(NSLocalizedString("Daily Activity", comment: ""))
                    .font(.headline)
                
                Text(String(format: NSLocalizedString("Total Switches: %lld", comment: ""), usageTracker.totalSwitches))
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                
                Divider()
                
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
                                        .font(.system(size: 12, weight: .medium))
                                        .lineLimit(1)
                                    Spacer()
                                    VStack(alignment: .trailing, spacing: 2) {
                                        if stats.durationInMinutes < 1 {
                                            Text(String(format: NSLocalizedString("%lld sec", comment: ""), Int64(stats.durationInSeconds)))
                                                .font(.system(size: 11))
                                                .foregroundColor(.secondary)
                                        } else {
                                            Text(String(format: NSLocalizedString("%lld min", comment: ""), Int64(stats.durationInMinutes)))
                                                .font(.system(size: 11))
                                        }
                                        Text(String(format: NSLocalizedString("%lld switches", comment: ""), Int64(stats.switchCount)))
                                            .font(.system(size: 9))
                                            .foregroundColor(.secondary)
                                    }
                                }
                                .padding(.vertical, 2)
                            }
                        }
                    }
                }
                .frame(maxHeight: 200)
            }
            .padding()
            .background(Color(NSColor.windowBackgroundColor))
            .cornerRadius(8)
        }
    }
}
