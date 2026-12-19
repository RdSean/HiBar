import SwiftUI

struct UsageStatsView: View {
    @ObservedObject var usageTracker: AppUsageTracker
    @AppStorage("todayAppsLimit") var todayAppsLimit: Int = 15
    @AppStorage("hideIdleStats") var hideIdleStats: Bool = false

    private var todayMetrics: DayProductivityMetrics {
        usageTracker.metrics(for: usageTracker.lastSaveDate)
    }

    var sortedStats: [(key: String, value: AppUsageStats)] {
        let stats = usageTracker.dailyStats
        if hideIdleStats {
            return stats.filter { $0.value.category != .idle }
                .sorted { $0.value.durationInSeconds > $1.value.durationInSeconds }
        }
        return stats.sorted { $0.value.durationInSeconds > $1.value.durationInSeconds }
    }

    // 准备全量数据字典（供热力图使用）
    private var fullHistoryData: [String: DailySummary] {
        var data: [String: DailySummary] = [:]

        for summary in usageTracker.historyUsageStats {
            if hideIdleStats {
                var filteredBreakdown = summary.categoryBreakdown
                filteredBreakdown.removeValue(forKey: AppCategory.idle.rawValue)
                let filteredTotal = filteredBreakdown.values.reduce(0.0, +)
                data[summary.date] = DailySummary(
                    date: summary.date,
                    totalDuration: filteredTotal,
                    totalSwitches: summary.totalSwitches,
                    hourlyActivity: summary.hourlyActivity,
                    hourlyIdleDuration: summary.hourlyIdleDuration,
                    categoryBreakdown: filteredBreakdown
                )
            } else {
                data[summary.date] = summary
            }
        }

        let todayStats = hideIdleStats ? usageTracker.dailyStats.values.filter { $0.category != .idle } : Array(usageTracker.dailyStats.values)
        let todayTotal = todayStats.reduce(0.0) { $0 + $1.durationInSeconds }
        let todaySwitches = todayStats.reduce(0) { $0 + $1.switchCount }
        var categoryBreakdown: [String: TimeInterval] = [:]
        for stats in todayStats {
            categoryBreakdown[stats.category.rawValue, default: 0] += stats.durationInSeconds
        }
        data[usageTracker.lastSaveDate] = DailySummary(
            date: usageTracker.lastSaveDate,
            totalDuration: todayTotal,
            totalSwitches: todaySwitches,
            hourlyActivity: usageTracker.currentHourlyActivity,
            hourlyIdleDuration: usageTracker.currentIdleHourlyActivity,
            categoryBreakdown: categoryBreakdown
        )

        return data
    }

    private var targetValue: Double {
        let maxVal = fullHistoryData.values.map { $0.totalDuration }.max() ?? usageTracker.dailyTargetDuration
        return max(maxVal, usageTracker.dailyTargetDuration)
    }

    private func categoryBreakdownView(_ m: DayProductivityMetrics) -> some View {
        let items = m.categoryBreakdown.sorted { $0.value > $1.value }
        let total = items.reduce(0) { $0 + $1.value }
        guard total > 0 else { return AnyView(EmptyView()) }

        return AnyView(
            VStack(alignment: .leading, spacing: 6) {
                GeometryReader { geo in
                    HStack(spacing: 1) {
                        ForEach(items, id: \.key.id) { cat, dur in
                            let width = CGFloat(dur / total) * geo.size.width
                            RoundedRectangle(cornerRadius: 1)
                                .fill(cat.color)
                                .frame(width: max(0, width), height: 4)
                        }
                    }
                }
                .frame(height: 4)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(items.prefix(6), id: \.key.id) { cat, _ in
                            HStack(spacing: 4) {
                                Circle().fill(cat.color).frame(width: 6, height: 6)
                                Text(cat.displayName)
                                    .font(.system(size: 9))
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                }
            }
        )
    }

    /// 紧凑时间线条（悬停浮窗用）
    @ViewBuilder
    private func miniTimeline(_ m: DayProductivityMetrics) -> some View {
        if m.hasTimeline, let first = m.firstActiveAt, let last = m.lastActiveAt, last > first {
            let cal = Calendar.current
            let dayStart = cal.date(bySettingHour: min(cal.component(.hour, from: first), 8), minute: 0, second: 0, of: first) ?? first
            let dayEnd = max(last, dayStart.addingTimeInterval(3600))
            let span = dayEnd.timeIntervalSince(dayStart)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 3).fill(Color.primary.opacity(0.06))
                    ForEach(m.timelineBlocks) { b in
                        let x = max(0, b.start.timeIntervalSince(dayStart) / span) * geo.size.width
                        let w = max(1, b.duration / span * geo.size.width)
                        Rectangle()
                            .fill(b.isIdle ? Color.secondary.opacity(0.22) : b.level.color)
                            .frame(width: w)
                            .offset(x: x)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 3))
            }
            .frame(height: 8)
        }
    }

    private func summaryHeader(_ m: DayProductivityMetrics) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(NSLocalizedString("有效", comment: "")).font(.system(size: 9)).foregroundColor(.secondary)
                    Text(ProductivityMetricsCalculator.formatDuration(m.activeDuration))
                        .font(.system(size: 13, weight: .bold).monospacedDigit())
                }
                Divider().frame(height: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text(NSLocalizedString("得分", comment: "")).font(.system(size: 9)).foregroundColor(.secondary)
                    Text(m.productivityScore.map { "\($0)" } ?? "—")
                        .font(.system(size: 13, weight: .bold).monospacedDigit())
                        .foregroundColor(scoreColor(m.productivityScore))
                }
                Divider().frame(height: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text(NSLocalizedString("专注", comment: "")).font(.system(size: 9)).foregroundColor(.secondary)
                    Text(m.hasTimeline ? ProductivityMetricsCalculator.formatDuration(m.focusDuration) : "—")
                        .font(.system(size: 13, weight: .bold).monospacedDigit())
                        .foregroundColor(Color(red: 0.13, green: 0.66, blue: 0.53))
                }
                Spacer()
                Button {
                    (NSApp.delegate as? AppDelegate)?.hideDetail()
                    YunxiaoPanel.shared.open(tab: .stats)
                } label: {
                    HStack(spacing: 2) {
                        Text(NSLocalizedString("详情", comment: ""))
                        Image(systemName: "arrow.up.right")
                    }
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(.accentColor)
                }
                .buttonStyle(.plain)
            }
            miniTimeline(m)
        }
    }

    private func scoreColor(_ score: Int?) -> Color {
        guard let s = score else { return .secondary }
        if s >= 75 { return Color(red: 0.11, green: 0.55, blue: 0.95) }
        if s >= 55 { return Color(red: 0.13, green: 0.66, blue: 0.53) }
        if s >= 35 { return .orange }
        return Color(red: 0.90, green: 0.26, blue: 0.24)
    }

    var body: some View {
        let m = todayMetrics
        VStack(alignment: .leading, spacing: 10) {
            Text(NSLocalizedString("Usage History", comment: ""))
                .font(.caption)
                .bold()
                .foregroundColor(.primary)
                .padding(.top, 8)

            ContributionGraphView(
                data: fullHistoryData,
                targetValue: targetValue,
                blockColor: .blue
            )
            .padding(.bottom, 2)

            summaryHeader(m)
            categoryBreakdownView(m)

            Divider()

            ActivityPeriodView(hourlyActivity: usageTracker.getActivityFor24Hours(startingAt: 6, excludeIdle: hideIdleStats))
                .frame(height: 150)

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
                                Image(nsImage: AppIconUtils.getAppIcon(bundleId: stats.bundleId, appName: app, category: stats.category))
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
