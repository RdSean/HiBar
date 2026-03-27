import SwiftUI

struct MenuBarView: View {
    @ObservedObject var appState: AppState
    var onHoverChange: (Bool) -> Void
    var onClick: () -> Void
    var onSecondaryClick: () -> Void
    
    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 6) {
            Image("MenuBarIcon")
                .resizable()
                .renderingMode(.template) // Ensure it uses tint color (usually black/white for menu bar)
                .aspectRatio(contentMode: .fit)
                .frame(width: 18, height: 18)
            Text(appState.agentStatusStore.menuBarStatusText ?? appState.currentText)
                .font(.system(size: 13, weight: .medium))
                .lineLimit(1)
                .fixedSize() // Ensure text doesn't truncate prematurely if space allows
        }
        .padding(.horizontal, 3)
        .padding(.vertical, 3)
        .background(isHovering ? Color.primary.opacity(0.1) : Color.clear)
        .cornerRadius(4)
        .onHover { hovering in
            isHovering = hovering
            onHoverChange(hovering)
        }
        .gesture(
            TapGesture(count: 1)
                .onEnded {
                    onClick()
                }
        )
        .simultaneousGesture(
            TapGesture(count: 1)
                .modifiers(.control)
                .onEnded {
                    onSecondaryClick()
                }
        )
        // SwiftUI doesn't have a direct "right click" gesture for View that works consistently in MenuBar without some tricks
        // But we can use .onAppear to add a custom NSView if needed, or just handle it in AppDelegate
    }
}
