import SwiftUI

struct ContributionGraphView: View {
    let data: [String: Double]
    let targetValue: Double
    let blockColor: Color
    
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
                                        let value = data[dateString] ?? 0
                                        
                                        if date > today {
                                            block(color: Color.clear, value: 0, date: date)
                                        } else {
                                            block(color: color(for: value), value: value, date: date)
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

    private func block(color: Color, value: Double, date: Date) -> some View {
        RoundedRectangle(cornerRadius: cornerRadius)
            .fill(color)
            .frame(width: blockSize, height: blockSize)
            .help(tooltipText(for: value, date: date))
    }

    private func color(for value: Double) -> Color {
        if value == 0 { return Color.primary.opacity(0.05) }
        let intensity = min(value / max(targetValue, 1.0), 1.0)
        return blockColor.opacity(0.2 + (intensity * 0.8))
    }

    private func tooltipText(for value: Double, date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        let dateString = formatter.string(from: date)
        
        if value == 0 { return "\(dateString): \(NSLocalizedString("No activity", comment: ""))" }
        
        let hours = Int(value / 3600)
        let minutes = Int((value.truncatingRemainder(dividingBy: 3600)) / 60)
        return "\(dateString): \(hours)h \(minutes)m"
    }
}
