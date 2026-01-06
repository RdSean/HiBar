import SwiftUI

struct DotContributionGraphView: View {
    let data: [String: DailySummary]
    
    // Adjusted for 296x152
    // We need to fit a meaningful graph.
    // Width: 296 - 8 (padding) = 288 available
    // Block size + spacing = 12
    // 288 / 12 = 24 columns
    private let spacing: CGFloat = 2
    private let blockSize: CGFloat = 10
    private let rows = 7
    
    var body: some View {
        ZStack {
            Color.white
            
            VStack(alignment: .leading, spacing: 4) {
                Text("效率热力图")
                    .font(.system(size: 18, weight: .heavy))
                    .foregroundColor(.black)
                    .padding(.leading, 6)
                    .padding(.top, 4)
                
                HStack(alignment: .top, spacing: spacing) {
                    // Calculate last 24 weeks to fit screen fully
                    let columns = 24
                    let today = Date()
                    let calendar = Calendar.current
                    let weekday = calendar.component(.weekday, from: today)
                    let daysUntilSunday = (8 - weekday) % 7
                    let thisSunday = calendar.date(byAdding: .day, value: daysUntilSunday, to: today)!
                    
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
                                        // Future
                                        Rectangle()
                                            .fill(Color.clear)
                                            .frame(width: blockSize, height: blockSize)
                                    } else {
                                        Rectangle()
                                            .fill(color(for: value))
                                            .frame(width: blockSize, height: blockSize)
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 4)
                
                Spacer()
            }
            
            Rectangle()
                .stroke(Color.black, lineWidth: 2)
        }
        .frame(width: 296, height: 152)
        .background(Color.white)
    }
    
    private func color(for value: Double) -> Color {
        if value == 0 {
            return Color(white: 0.95) // Very light gray for empty
        }
        
        // E-ink works best with high contrast, but supports grayscale.
        // Dot supports dithering, so we can use shades of gray/black.
        // Assuming max is around 8-10 hours
        let hours = value / 3600.0
        
        if hours < 1 {
            return Color(white: 0.8)
        } else if hours < 3 {
            return Color(white: 0.6)
        } else if hours < 6 {
            return Color(white: 0.4)
        } else {
            return Color(white: 0.0) // Black for high usage
        }
    }
}
