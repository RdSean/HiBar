import SwiftUI

struct DotSettingsView: View {
    @ObservedObject var appState: AppState
    @ObservedObject var dotManager: DotDeviceManager
    
    private let intervalOptions: [(String, Double)] = [
        ("1 分钟 (测试)", 60),
        ("5 分钟", 5 * 60),
        ("15 分钟", 15 * 60),
        ("30 分钟", 30 * 60),
        ("1 小时", 3600),
        ("2 小时", 2 * 3600)
    ]
    
    private let contributionIntervalOptions: [(String, Double)] = [
        ("1 小时", 3600),
        ("4 小时", 4 * 3600),
        ("12 小时", 12 * 3600),
        ("每天", 24 * 3600)
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.sectionSpacing) {
                // Device Config
                VStack(alignment: .leading, spacing: Theme.itemSpacing) {
                    Text("Dot 设备配置")
                        .settingsSectionTitle()
                    
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("设备 ID:")
                                .settingsLabel()
                            TextField("输入设备 ID", text: $appState.dotDeviceId)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 200)
                        }
                        
                        HStack {
                            Text("API 密钥:")
                                .settingsLabel()
                            SecureField("输入 API 密钥", text: $appState.dotApiKey)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 350)
                        }
                    }
                    .settingsCardStyle()
                }
                
                // Frequency Config
                VStack(alignment: .leading, spacing: Theme.itemSpacing) {
                    Text("推送频率")
                        .settingsSectionTitle()
                    
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("每日统计:")
                                .settingsLabel()
                            Picker("", selection: $appState.dotDailyPushInterval) {
                                ForEach(intervalOptions, id: \.1) { option in
                                    Text(option.0).tag(option.1)
                                }
                            }
                            .frame(width: 150)
                        }
                        
                        HStack {
                            Text("贡献图:")
                                .settingsLabel()
                            Picker("", selection: $appState.dotContributionPushInterval) {
                                ForEach(contributionIntervalOptions, id: \.1) { option in
                                    Text(option.0).tag(option.1)
                                }
                            }
                            .frame(width: 150)
                        }
                    }
                    .settingsCardStyle()
                }
                
                // Manual Actions
                VStack(alignment: .leading, spacing: Theme.itemSpacing) {
                    Text("操作")
                        .settingsSectionTitle()
                    
                    HStack(spacing: 12) {
                        Button(action: {
                            dotManager.pushDailyStats()
                        }) {
                            Label("立即推送每日统计", systemImage: "paperplane")
                        }
                        
                        Button(action: {
                            dotManager.pushContributionGraph()
                        }) {
                            Label("立即推送贡献图", systemImage: "chart.bar.xaxis")
                        }
                    }
                    .padding(.top, 4)
                }
                
                // Previews
                VStack(alignment: .leading, spacing: Theme.itemSpacing) {
                    Text("最后推送预览")
                        .settingsSectionTitle()
                    
                    Image("dot_template")
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .overlay(
                            GeometryReader { geo in
                                if let screenImage = dotManager.lastPushedImage {
                                    Image(nsImage: screenImage)
                                        .resizable()
                                        .interpolation(.none)
                                        .frame(
                                            width: geo.size.width * 0.4564,
                                            height: geo.size.height * 0.6870
                                        )
                                        .position(
                                            x: geo.size.width * (0.0518 + 0.4564/2),
                                            y: geo.size.height * (0.1528 + 0.6870/2)
                                        )
                                }
                            }
                        )
                        .frame(maxWidth: 500) // Limit max width for better layout
                        .background(Theme.cardBackgroundColor)
                        .cornerRadius(10)
                        .shadow(color: .black.opacity(0.1), radius: 2, x: 0, y: 1)
                }
            }
            .padding(Theme.detailPadding)
        }
    }
}
