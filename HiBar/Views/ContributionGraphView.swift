import SwiftUI

struct ContributionGraphView: View {
    let history: [DailySummary]
    let rows = 7
    let columns = 13 // Show about 3 months
    
    private var dateMap: [String: DailySummary] {
        Dictionary(uniqueKeysWithValues: history.map { ($0.date, $0) })
    }
    
    private func dateFor(row: Int, col: Int) -> Date {
        let daysToSubtract = (columns - 1 - col) * 7 + (rows - 1 - row)
        return Calendar.current.date(byAdding: .day, value: -daysToSubtract, to: Date())!
    }
    
    private func colorFor(duration: TimeInterval) -> Color {
        let hours = duration / 3600
        if hours == 0 { return Color.primary.opacity(0.05) }
        if hours < 2 { return Color.blue.opacity(0.3) }
        if hours < 5 { return Color.blue.opacity(0.5) }
        if hours < 8 { return Color.blue.opacity(0.7) }
        return Color.blue
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(NSLocalizedString("Usage History", comment: ""))
                .font(.headline)
            
            HStack(spacing: 3) {
                ForEach(0..<columns, id: \.self) { col in
                    VStack(spacing: 3) {
                        ForEach(0..<rows, id: \.self) { row in
                            let date = dateFor(row: row, col: col)
                            let dateString = formatDate(date)
                            let summary = dateMap[dateString]
                            
                            RoundedRectangle(cornerRadius: 2)
                                .fill(colorFor(duration: summary?.totalDuration ?? 0))
                                .frame(width: 10, height: 10)
                                .help("\(dateString): \(Int((summary?.totalDuration ?? 0) / 60)) min")
                        }
                    }
                }
            }
            
            HStack {
                Text(NSLocalizedString("Less", comment: ""))
                Rectangle().fill(colorFor(duration: 0)).frame(width: 10, height: 10)
                Rectangle().fill(colorFor(duration: 3600)).frame(width: 10, height: 10)
                Rectangle().fill(colorFor(duration: 3600 * 4)).frame(width: 10, height: 10)
                Rectangle().fill(colorFor(duration: 3600 * 8)).frame(width: 10, height: 10)
                Text(NSLocalizedString("More", comment: ""))
            }
            .font(.caption2)
            .foregroundColor(.secondary)
        }
        .padding()
        .background(Color(NSColor.windowBackgroundColor).opacity(0.5))
        .cornerRadius(8)
    }
    
    private func formatDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
}
