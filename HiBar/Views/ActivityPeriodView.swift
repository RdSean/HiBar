import SwiftUI

struct ActivityPeriodView: View {
    let hourlyActivity: [(hour: Int, duration: Double)] // Ordered 24 hours
    
    // 配置项：切换波形类型
    enum WaveType {
        case circle
        case sine
    }
    private let currentWaveType: WaveType = .sine // 修改这里以切换波形类型
    
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(NSLocalizedString("Coding Activity Periods", comment: ""))
                .font(.caption)
                .bold()
                .foregroundColor(.primary)
            
            GeometryReader { geometry in
                let availableWidth = geometry.size.width
                
                // 视觉优化：与 ContributionGraphView 保持一致的宽度计算
                let spacing: CGFloat = 3
                let blockSize: CGFloat = 12
                let columns = Int((availableWidth + spacing) / (blockSize + spacing))
                let effectiveWidth = max(0, CGFloat(columns) * (blockSize + spacing) - spacing)-10
                
                ZStack {
                    // 背景波浪线
                    WaveShape(waveType: currentWaveType)
                        .stroke(Color.primary.opacity(0.1), style: StrokeStyle(lineWidth: 1, dash: [2]))
                    
                    // 活跃点
                    GeometryReader { innerGeo in
                        let width = innerGeo.size.width
                        let height = innerGeo.size.height
                        
                        ForEach(0..<hourlyActivity.count, id: \.self) { index in
                            let item = hourlyActivity[index]
                            let x = CGFloat(index) / 23 * width
                            let y = calculateY(for: CGFloat(index) / 23, width: width, height: height, type: currentWaveType)
                            
                            let activity = item.duration
                            let intensity = min(activity / 3600, 1.0)
                            
                            Circle()
                                .fill(intensity > 0 ? Color.blue.opacity(0.3 + intensity * 0.7) : Color.primary.opacity(0.1))
                                .frame(width: intensity > 0 ? 8 : 4)
                                .position(x: x, y: y)
                                .help("\(item.hour):00 - \(Int(activity/60))m")
                        }
                        
                        let timeY = height / 2 + 12
                        
                        // 图标标注
                        if let index0 = hourlyActivity.firstIndex(where: { $0.hour == 0 }) {
                            let x0 = CGFloat(index0) / 23.0 * width
                            let y0 = calculateY(for: CGFloat(index0) / 23.0, width: width, height: height, type: currentWaveType)
                            iconLabel(assetName: "Night", x: x0, y: y0 + 12)
                            timeLabel(text: "00:00", x: x0, y: timeY)
                        }
                        
                        if let index6 = hourlyActivity.firstIndex(where: { $0.hour == 6 }) {
                            let x6 = CGFloat(index6) / 23.0 * width
                            let y6 = calculateY(for: CGFloat(index6) / 23.0, width: width, height: height, type: currentWaveType)
                            iconLabel(assetName: "Sunrise", x: x6, y: y6 - 12)
                            timeLabel(text: "06:00", x: x6, y: timeY, alignment: .leading)
                            
                            if let lastIndex6 = hourlyActivity.lastIndex(where: { $0.hour == 6 }), lastIndex6 != index6 {
                                let x6Last = CGFloat(lastIndex6) / 23.0 * width
                                let y6Last = calculateY(for: CGFloat(lastIndex6) / 23.0, width: width, height: height, type: currentWaveType)
                                iconLabel(assetName: "Sunrise", x: x6Last, y: y6Last - 12)
                                timeLabel(text: "06:00", x: x6Last, y: timeY, alignment: .trailing)
                            }
                        }
                        
                        if let index12 = hourlyActivity.firstIndex(where: { $0.hour == 12 }) {
                            let x12 = CGFloat(index12) / 23.0 * width
                            let y12 = calculateY(for: CGFloat(index12) / 23.0, width: width, height: height, type: currentWaveType)
                            iconLabel(assetName: "Noon", x: x12, y: y12 - 12)
                            timeLabel(text: "12:00", x: x12, y: timeY)
                        }
                        
                        if let index18 = hourlyActivity.firstIndex(where: { $0.hour == 18 }) {
                            let x18 = CGFloat(index18) / 23.0 * width
                            let y18 = calculateY(for: CGFloat(index18) / 23.0, width: width, height: height, type: currentWaveType)
                            iconLabel(assetName: "Sunset", x: x18, y: y18 - 12)
                            timeLabel(text: "18:00", x: x18, y: timeY)
                        }
                    }
                }
                .frame(width: effectiveWidth)
                .padding(.vertical, 10)
                .frame(width: availableWidth, alignment: .center)
            }
            .padding(.bottom, 20)
        }
    }
    
    private func calculateY(for percent: CGFloat, width: CGFloat, height: CGFloat, type: WaveType) -> CGFloat {
        switch type {
        case .circle:
            return circleWaveY(for: percent, width: width, height: height)
        case .sine:
            return sineWaveY(for: percent, width: width, height: height)
        }
    }
    
    private func circleWaveY(for percent: CGFloat, width: CGFloat, height: CGFloat) -> CGFloat {
        // 圆方程拟合: W = 4R => R = width / 4
        // 前半段 (0...0.5): Hill (Upper Semicircle)
        // 后半段 (0.5...1): Valley (Lower Semicircle)
        
        let centerY = height / 2
        let radius = width / 4
        
        if percent <= 0.5 {
            // 前半段：x 映射到 [-1, 1]
            let x = (percent / 0.5) * 2 - 1
            // y = sqrt(1 - x^2)
            let yOffset = sqrt(max(0, 1 - x * x)) * radius
            return centerY - yOffset
        } else {
            // 后半段：x 映射到 [-1, 1]
            let x = ((percent - 0.5) / 0.5) * 2 - 1
            // y = sqrt(1 - x^2)
            let yOffset = sqrt(max(0, 1 - x * x)) * radius
            return centerY + yOffset
        }
    }
    
    private func sineWaveY(for percent: CGFloat, width: CGFloat, height: CGFloat) -> CGFloat {
        // 正弦波拟合
        // 周期: 0...1 => 0...2π
        // 振幅: 使用与圆类似的比例 width/4，或者根据高度自适应
        // 这里使用 width/4 以保持与圆类似的视觉高度
        
        let centerY = height / 2
        let amplitude = width / 4
        
        // sin(0) = 0, sin(π/2) = 1 (Peak), sin(π) = 0, sin(3π/2) = -1 (Trough)
        // 我们需要前半段向上 (Hill)，后半段向下 (Valley)
        // 标准 sin(x) 在 0...π 是正数 (向上)
        
        let angle = percent * 2 * .pi
        let sinVal = sin(angle)
        
        // y 轴向下为正，所以要减去 sinVal
        return centerY - sinVal * amplitude*0.8
    }
    
    private func iconLabel(assetName: String, x: CGFloat, y: CGFloat) -> some View {
        Image(assetName)
            .resizable()
            .scaledToFit()
            .frame(width: 12, height: 12)
            .position(x: x, y: y)
    }
    
    private func timeLabel(text: String, x: CGFloat, y: CGFloat, alignment: HorizontalAlignment = .center) -> some View {
        let width: CGFloat = 40
        let xOffset: CGFloat
        switch alignment {
        case .leading: xOffset = width / 2
        case .trailing: xOffset = -width / 2
        default: xOffset = 0
        }
        
        return Text(text)
            .font(.system(size: 8, weight: .light, design: .monospaced))
            .foregroundColor(.secondary)
            .frame(width: width, alignment: Alignment(horizontal: alignment, vertical: .center))
            .position(x: x + xOffset, y: y)
    }
}

struct WaveShape: Shape {
    var waveType: ActivityPeriodView.WaveType
    
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let width = rect.width
        let height = rect.height
        
        // 绘制中线
        path.move(to: CGPoint(x: 0, y: height / 2))
        path.addLine(to: CGPoint(x: width, y: height / 2))
        
        // 绘制波浪
        path.move(to: CGPoint(x: 0, y: height / 2))
        
        for i in 0...100 {
            let percent = CGFloat(i) / 100
            let x = percent * width
            
            let y: CGFloat
            switch waveType {
            case .circle:
                y = calculateCircleY(percent: percent, width: width, height: height)
            case .sine:
                y = calculateSineY(percent: percent, width: width, height: height)
            }
            
            path.addLine(to: CGPoint(x: x, y: y))
        }
        
        return path
    }
    
    private func calculateCircleY(percent: CGFloat, width: CGFloat, height: CGFloat) -> CGFloat {
        let centerY = height / 2
        let radius = width / 4
        
        if percent <= 0.5 {
            let px = (percent / 0.5) * 2 - 1
            let py = sqrt(max(0, 1 - px * px))
            return centerY - py * radius
        } else {
            let px = ((percent - 0.5) / 0.5) * 2 - 1
            let py = sqrt(max(0, 1 - px * px))
            return centerY + py * radius
        }
    }
    
    private func calculateSineY(percent: CGFloat, width: CGFloat, height: CGFloat) -> CGFloat {
        let centerY = height / 2
        let amplitude = width / 4
        let angle = percent * 2 * .pi
        return centerY - sin(angle) * amplitude*0.8
    }
}
