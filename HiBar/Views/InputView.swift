import SwiftUI

struct InputView: View {
    @ObservedObject var appState: AppState
    var onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Today's Goal")
                    .font(.headline)
                
                TextField("What's your focus?", text: $appState.currentText)
                    .textFieldStyle(RoundedBorderTextFieldStyle())
                    
                Text("Details (Shown on hover)")
                    .font(.caption)
                    .foregroundColor(.secondary)
                
                TextEditor(text: $appState.detailText)
                    .font(.body)
                    .frame(height: 80)
                    .padding(4)
                    .background(Color(nsColor: .textBackgroundColor))
                    .cornerRadius(4)
                    .overlay(
                        RoundedRectangle(cornerRadius: 4)
                            .stroke(Color.gray.opacity(0.2), lineWidth: 1)
                    )
            }
            
            Divider()
            
            VStack(alignment: .leading, spacing: 8) {
                Text("Settings")
                    .font(.headline)
                
                Toggle("Launch at Login", isOn: $appState.launchAtLogin)
                    .toggleStyle(.checkbox)
            }
            
            HStack {
                Spacer()
                Button("Quit") {
                    NSApp.terminate(nil)
                }
                .foregroundColor(.red)
                
                Button("Done") {
                    onClose()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding()
        .frame(width: 320)
    }
}
