import SwiftUI

struct DetailView: View {
    @ObservedObject var appState: AppState
    var onHoverChange: ((Bool) -> Void)? = nil
    
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(appState.agentStatusStore.menuBarStatusText ?? appState.currentText)
                .font(.headline)
                .padding(.bottom, 2)
            
            Divider()

            VStack(alignment: .leading, spacing: 4) {
                Text("Agent")
                    .font(.subheadline.weight(.semibold))

                ForEach(appState.agentStatusStore.agentDebugLines, id: \.self) { line in
                    Text(line)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Divider()
            
            if !appState.detailText.isEmpty {
                Text(appState.detailText)
                    .font(.body)
                    .fixedSize(horizontal: false, vertical: true)
                
                Divider()
            }
            
            // 金价监控
            GoldPriceView()
            
            Divider()
            
            WhiteNoiseView(audioManager: appState.audioManager)
                .padding(.vertical, 8)
            
            UsageStatsView(usageTracker: appState.usageTracker)
        }
        .padding()
        .frame(width: 300)
        .onHover { hovering in
            onHoverChange?(hovering)
        }
    }
}

struct DetailView_Previews: PreviewProvider {
    static var previews: some View {
        let appState = AppState()
        appState.currentText = "今天的目标"
        appState.detailText = "这是一个示例的详情说明，用于预览 DetailView。"
        return DetailView(appState: appState)
    }
}
