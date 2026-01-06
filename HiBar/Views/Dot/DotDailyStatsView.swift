import SwiftUI

struct DotDailyStatsView: View {
    let durationInSeconds: TimeInterval
    let switchCount: Int
    let topApps: [(name: String, duration: TimeInterval)]
    
    // 296 x 152
    var body: some View {
        ZStack {
            Color.white
            
            VStack(spacing: 4) {
                // Header
                HStack {
                    Text("今日专注")
                        .font(.system(size: 16, weight: .bold))
                    Spacer()
                    Text(formatDuration(durationInSeconds))
                        .font(.system(size: 20, weight: .heavy, design: .monospaced))
                }
                .foregroundColor(.black)
                .padding(.horizontal, 12)
                .padding(.top, 8)
                
                Divider()
                    .background(Color.black)
                    .padding(.horizontal, 8)
                
                // Top 3 Apps
                VStack(spacing: 2) {
                    ForEach(0..<min(topApps.count, 3), id: \.self) { index in
                        HStack {
                            Text("\(index + 1). \(topApps[index].name)")
                                .font(.system(size: 13, weight: .medium))
                                .lineLimit(1)
                            Spacer()
                            Text(formatDurationShort(topApps[index].duration))
                                .font(.system(size: 13, design: .monospaced))
                        }
                        .foregroundColor(.black)
                    }
                }
                .padding(.horizontal, 12)
                
                Spacer()
                
                // Footer
                HStack {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 10))
                        Text("\(switchCount) 次切换")
                            .font(.system(size: 11))
                    }
                    Spacer()
                    Text("HiBar")
                        .font(.system(size: 10, weight: .bold))
                }
                .foregroundColor(.gray)
                .padding(.horizontal, 12)
                .padding(.bottom, 6)
            }
            
            // Border for e-ink
            Rectangle()
                .stroke(Color.black, lineWidth: 1)
        }
        .frame(width: 296, height: 152)
        .background(Color.white)
    }
    
    private func formatDuration(_ duration: TimeInterval) -> String {
        let hours = Int(duration) / 3600
        let minutes = (Int(duration) % 3600) / 60
        return String(format: "%02d:%02d", hours, minutes)
    }
    
    private func formatDurationShort(_ duration: TimeInterval) -> String {
        let hours = Int(duration) / 3600
        let minutes = (Int(duration) % 3600) / 60
        if hours > 0 {
            return "\(hours)h\(minutes)m"
        } else {
            return "\(minutes)m"
        }
    }
}
