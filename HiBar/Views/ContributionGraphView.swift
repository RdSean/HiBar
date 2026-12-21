import SwiftUI

struct ContributionGraphView: View {
    let data: [String: DailySummary]
    let targetValue: Double
    let blockColor: Color
    
    @State private var hoveredDate: String?
    @State private var hoveredSummary: DailySummary?
    
    private let spacing: CGFloat = 3
    private let blockSize: CGFloat = 12
    private let cornerRadius: CGFloat = 2
    private let rows = 7
    
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            GeometryReader { geometry in
                let availableWidth = geometry.size.width
                let columns = Int((availableWidth + spacing) / (blockSize + spacing))
                
                let today = Date()
                let calendar = Calendar.current
                let weekday = calendar.component(.weekday, from: today)
                let daysUntilSunday = (8 - weekday) % 7
                let thisSunday = calendar.date(byAdding: .day, value: daysUntilSunday, to: today)!
                
                VStack(alignment: .leading, spacing: 4) {
                    // 月份标注层
                    HStack(spacing: 0) {
                        ForEach(0..<columns, id: \.self) { col in
                            let weeksAgo = columns - 1 - col
                            let sundayOfThatWeek = calendar.date(byAdding: .day, value: -weeksAgo * 7, to: thisSunday)!
                            let month = calendar.component(.month, from: sundayOfThatWeek)
                            let day = calendar.component(.day, from: sundayOfThatWeek)
                            
                            // 只有当这一周是月份的第一周（或者这一周跨月）时显示月份
                            if day <= 7 {
                                Text(monthAbbreviation(for: month))
                                    .font(.system(size: 9))
                                    .foregroundColor(.secondary)
                                    .frame(width: (blockSize + spacing) * 4, alignment: .leading) // 给月份留出空间
                            } else {
                                Spacer().frame(width: 0)
                            }
                        }
                    }
                    .frame(height: 12)
                    
                    // 图表主体
                    HStack(alignment: .top, spacing: spacing) {
                        ForEach(0..<columns, id: \.self) { col in
                            VStack(spacing: spacing) {
                                ForEach(0..<rows, id: \.self) { row in
                                    let weeksAgo = columns - 1 - col
                                    let daysAgo = weeksAgo * 7 + (6 - row)
                                    
                                    if let date = calendar.date(byAdding: .day, value: -daysAgo, to: thisSunday) {
                                        let dateString = AppUsageTracker.dateFormatter.string(from: date)
                                        let summary = data[dateString]
                                        let value = summary?.totalDuration ?? 0
                                        
                                        if date > today {
                                            block(color: Color.clear, value: 0, date: date, summary: nil)
                                        } else {
                                            block(color: color(for: value), value: value, date: date, summary: summary)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        .frame(height: 120) // 增加高度以容纳月份标注
    }

    private func monthAbbreviation(for month: Int) -> String {
        let formatter = DateFormatter()
        return formatter.shortMonthSymbols[month - 1]
    }

    private func block(color: Color, value: Double, date: Date, summary: DailySummary?) -> some View {
        let dateString = AppUsageTracker.dateFormatter.string(from: date)
        
        return RoundedRectangle(cornerRadius: cornerRadius)
            .fill(color)
            .frame(width: blockSize, height: blockSize)
            .popover(item: Binding(
                get: { hoveredDate == dateString ? summary : nil },
                set: { if $0 == nil { hoveredDate = nil } }
            ), arrowEdge: .top) { item in
                summaryView(for: item)
            }
            .onHover { isHovered in
                if isHovered {
                    hoveredDate = dateString
                } else if hoveredDate == dateString {
                    hoveredDate = nil
                }
            }
            .help(tooltipText(for: value, date: date))
    }
    
    private func summaryView(for summary: DailySummary) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(summary.date)
                .font(.headline)
            
            let hours = Int(summary.totalDuration / 3600)
            let minutes = Int((summary.totalDuration.truncatingRemainder(dividingBy: 3600)) / 60)
            
            // 计算高效工作时间
            let productiveDuration = summary.categoryBreakdown.reduce(0.0) { total, item in
                let category = AppCategory(storedValue: item.key) ?? .uncategorized
                return total + (category.isProductive ? item.value : 0)
            }
            let pHours = Int(productiveDuration / 3600)
            let pMinutes = Int((productiveDuration.truncatingRemainder(dividingBy: 3600)) / 60)
            
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Label(String(format: NSLocalizedString("Total: %dh %dm", comment: ""), hours, minutes), systemImage: "clock")
                    Spacer()
                    Label(String(format: NSLocalizedString("%lld switches", comment: ""), Int64(summary.totalSwitches)), systemImage: "arrow.left.arrow.right")
                }
                
                HStack {
                    Label(String(format: NSLocalizedString("Productive: %dh %dm", comment: ""), pHours, pMinutes), systemImage: "bolt.fill")
                        .foregroundColor(.green)
                    Spacer()
                }
            }
            .font(.caption)
            .foregroundColor(.secondary)
            
            Divider()
            
            VStack(alignment: .leading, spacing: 4) {
                Text(NSLocalizedString("Category Breakdown", comment: ""))
                    .font(.caption)
                    .bold()
                
                let sortedCategories = summary.categoryBreakdown.sorted { $0.value > $1.value }
                ForEach(sortedCategories.prefix(5), id: \.key) { key, value in
                    let category = AppCategory(storedValue: key) ?? .uncategorized
                    let h = Int(value / 3600)
                    let m = Int((value.truncatingRemainder(dividingBy: 3600)) / 60)
                    
                    HStack {
                        Circle()
                            .fill(category.color)
                            .frame(width: 8, height: 8)
                        Text(category.displayName)
                            .font(.caption2)
                        Spacer()
                        Text("\(h)h \(m)m")
                            .font(.caption2.monospacedDigit())
                            .foregroundColor(.secondary)
                    }
                }
            }
        }
        .padding()
        .frame(width: 200)
    }

    private func color(for value: Double) -> Color {
        if value == 0 { return Color.primary.opacity(0.05) }
        let intensity = min(value / max(targetValue, 1.0), 1.0)
        return blockColor.opacity(0.2 + (intensity * 0.8))
    }

    private static let tooltipDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        return formatter
    }()

    private func tooltipText(for value: Double, date: Date) -> String {
        let dateString = Self.tooltipDateFormatter.string(from: date)
        
        if value == 0 { return "\(dateString): \(NSLocalizedString("No activity", comment: ""))" }
        
        let hours = Int(value / 3600)
        let minutes = Int((value.truncatingRemainder(dividingBy: 3600)) / 60)
        return "\(dateString): \(hours)h \(minutes)m"
    }
}
