import SwiftUI
import Cocoa

class MenuBarHostingView<Content: View>: NSHostingView<Content> {
    var onRightClick: (() -> Void)?

    override func rightMouseDown(with event: NSEvent) {
        onRightClick?()
    }
}
