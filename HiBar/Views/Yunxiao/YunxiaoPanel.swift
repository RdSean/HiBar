import AppKit
import SwiftUI

/// Borderless NSPanel 默认不能成为 key window；面板里有 TextField/Menu，必须允许 key/main。
private final class KeyablePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

/// Raycast 风格的云效面板：圆角毛玻璃浮窗，Option+W 唤出/收起。
final class YunxiaoPanel: NSObject {
    static let shared = YunxiaoPanel()

    private var panel: NSPanel?
    private var escMonitor: Any?
    private var usageTracker: AppUsageTracker?

    private override init() {}

    func configure(usageTracker: AppUsageTracker) {
        self.usageTracker = usageTracker
    }

    func open(tab: HiPanelTab) {
        UserDefaults.standard.set(tab.rawValue, forKey: "hiPanel.selectedTab")
        open()
    }

    func toggle() {
        let visible = panel?.isVisible ?? false
        NSLog("[HiBar][YunxiaoPanel] toggle visible=\(visible)")
        if let p = panel, p.isVisible {
            close()
        } else {
            open()
        }
    }

    func open() {
        NSLog("[HiBar][YunxiaoPanel] open called")
        if panel == nil { buildPanel() }
        guard let p = panel else {
            NSLog("[HiBar][YunxiaoPanel] open aborted: panel is nil")
            return
        }

        // 居中显示（每次打开都重新居中，类似 Raycast）
        if let screen = NSScreen.main {
            let sw = screen.visibleFrame.width
            let sh = screen.visibleFrame.height
            let ox = screen.visibleFrame.minX + (sw - p.frame.width) / 2
            let oy = screen.visibleFrame.minY + sh * 0.62 - p.frame.height / 2
            p.setFrameOrigin(NSPoint(x: ox, y: oy))
        }

        NSLog("[HiBar][YunxiaoPanel] show frame=\(NSStringFromRect(p.frame))")
        p.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        // Esc 关闭；⌘T / ⇧⌘T 轮换 Tab；⌘1 / ⌘2 / ⌘3 直达（保证输入框聚焦时也能触发）
        if let m = escMonitor { NSEvent.removeMonitor(m); escMonitor = nil }
        escMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 {
                // 输入法正在组字时，让 Esc 先取消候选词，不关闭整个面板
                if let tv = self?.panel?.firstResponder as? NSTextView, tv.hasMarkedText() {
                    return event
                }
                self?.close()
                return nil
            }
            let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            if mods == .command || mods == [.command, .shift] {
                if let chars = event.charactersIgnoringModifiers?.lowercased() {
                    if chars == "t" {
                        HiPanelTab.cycle(forward: !mods.contains(.shift))
                        return nil
                    }
                    if mods == .command {
                        switch chars {
                        case "1": HiPanelTab.select(.yunxiao); return nil
                        case "2": HiPanelTab.select(.notes); return nil
                        case "3": HiPanelTab.select(.stats); return nil
                        default: break
                        }
                    }
                }
            }
            return event
        }
    }

    func close() {
        NSLog("[HiBar][YunxiaoPanel] close called")
        panel?.orderOut(nil)
        if let m = escMonitor { NSEvent.removeMonitor(m); escMonitor = nil }
    }

    private func buildPanel() {
        NSLog("[HiBar][YunxiaoPanel] buildPanel")
        let p = KeyablePanel(
            contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
            styleMask: [.borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        p.isFloatingPanel = true
        p.level = .modalPanel
        p.collectionBehavior = [.canJoinAllSpaces, .transient]
        p.isMovableByWindowBackground = true
        p.backgroundColor = .clear
        p.isOpaque = false
        p.hasShadow = true
        p.isReleasedWhenClosed = false

        let tracker = usageTracker ?? MainActor.assumeIsolated { (NSApp.delegate as? AppDelegate)?.appState.usageTracker } ?? AppUsageTracker()
        let content = HiPanelRootView(usageTracker: tracker)
            .background(VisualEffectView(material: .hudWindow, blendingMode: .behindWindow))
            .cornerRadius(12)
        p.contentView = NSHostingView(rootView: content)
        panel = p
    }
}
