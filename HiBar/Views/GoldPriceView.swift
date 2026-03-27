import SwiftUI

/// 金价监控视图
struct GoldPriceView: View {
    @ObservedObject var goldService = GoldPriceService.shared
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // 标题栏
            HStack {
                Image(systemName: "bitcoinsign.circle.fill")
                    .foregroundColor(.orange)
                Text(NSLocalizedString("Spot Gold", comment: "现货黄金"))
                    .font(.caption)
                    .bold()
                
                Spacer()
                
                // 手动刷新按钮
                Button(action: {
                    Task {
                        await goldService.manualRefresh()
                    }
                }) {
                    if goldService.isLoading {
                        ProgressView()
                            .scaleEffect(0.6)
                            .frame(width: 14, height: 14)
                    } else {
                        Image(systemName: "arrow.clockwise")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                .buttonStyle(.plain)
                .disabled(goldService.isLoading)
            }
            
            if let price = goldService.currentPrice {
                // 价格显示
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("$")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    
                    Text(price.formattedPrice)
                        .font(.system(size: 20, weight: .semibold, design: .rounded))
                        .foregroundColor(priceColor(for: price))
                    
                    Text("/oz")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
                
                // 涨跌幅
                HStack(spacing: 8) {
                    // 涨跌值
                    HStack(spacing: 2) {
                        Image(systemName: price.isUp ? "arrowtriangle.up.fill" : "arrowtriangle.down.fill")
                            .font(.system(size: 8))
                        Text(price.formattedChange)
                            .font(.caption.monospacedDigit())
                    }
                    .foregroundColor(changeColor(for: price))
                    
                    // 涨跌幅百分比
                    Text(price.formattedChangePercent)
                        .font(.caption.monospacedDigit())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(changeColor(for: price).opacity(0.15))
                        .cornerRadius(4)
                        .foregroundColor(changeColor(for: price))
                    
                    Spacer()
                    
                    // 更新时间
                    Text(formatTime(price.updateTime))
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
                
                // 详细信息（开盘、最高、最低）
                HStack(spacing: 12) {
                    detailItem(title: NSLocalizedString("Open", comment: "开盘"), value: String(format: "%.2f", price.q1))
                    detailItem(title: NSLocalizedString("High", comment: "最高"), value: String(format: "%.2f", price.q3))
                    detailItem(title: NSLocalizedString("Low", comment: "最低"), value: String(format: "%.2f", price.q4))
                }
                .padding(.top, 4)
                
            } else if let error = goldService.errorMessage {
                // 错误信息
                HStack {
                    Image(systemName: "exclamationmark.triangle")
                        .foregroundColor(.orange)
                    Text(error)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            } else if !goldService.isWithinWorkingHours && goldService.currentPrice == nil {
                // 非工作时间且无缓存数据
                HStack {
                    Image(systemName: "moon.zzz.fill")
                        .foregroundColor(.secondary)
                    Text(NSLocalizedString("Outside trading hours", comment: "非交易时间"))
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            } else {
                // 加载中
                HStack {
                    ProgressView()
                        .scaleEffect(0.7)
                    Text(NSLocalizedString("Loading...", comment: "加载中..."))
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
        }
        .padding(.vertical, 4)
        .onAppear {
            goldService.startAutoRefresh()
        }
    }
    
    private func priceColor(for price: GoldPriceData) -> Color {
        if price.q70 > 0 {
            return .red
        } else if price.q70 < 0 {
            return .green
        } else {
            return .primary
        }
    }
    
    private func changeColor(for price: GoldPriceData) -> Color {
        if price.q70 > 0 {
            return .red
        } else if price.q70 < 0 {
            return .green
        } else {
            return .secondary
        }
    }
    
    private func formatTime(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }
    
    private func detailItem(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 9))
                .foregroundColor(.secondary)
            Text(value)
                .font(.caption.monospacedDigit())
                .foregroundColor(.primary)
        }
    }
}

struct GoldPriceView_Previews: PreviewProvider {
    static var previews: some View {
        GoldPriceView()
            .padding()
            .frame(width: 280)
    }
}
