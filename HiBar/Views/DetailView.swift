import SwiftUI

struct DetailView: View {
    @ObservedObject var appState: AppState
    
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(appState.currentText)
                .font(.headline)
                .padding(.bottom, 2)
            
            Divider()
            
            Text(appState.detailText)
                .font(.body)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding()
        .frame(width: 250)
    }
}
