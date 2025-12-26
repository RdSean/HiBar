import SwiftUI

struct DetailView: View {
    @ObservedObject var appState: AppState
    var onHoverChange: ((Bool) -> Void)? = nil
    
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(appState.currentText)
                .font(.headline)
                .padding(.bottom, 2)
            
            Divider()
            
            if !appState.detailText.isEmpty {
                Text(appState.detailText)
                    .font(.body)
                    .fixedSize(horizontal: false, vertical: true)
                
                Divider()
            }
            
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
