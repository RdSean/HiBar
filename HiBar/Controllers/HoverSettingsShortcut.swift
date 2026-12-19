import AppKit
import Carbon.HIToolbox

/// 「鼠标悬停在 HiBar 的界面上时，按 ⌘, 打开设置」。
///
/// HiBar 是菜单栏（accessory）App：悬停在菜单栏图标、详情浮窗或桌面宠物上时，HiBar 并不是前台 App，
/// 键盘事件会发给当前前台的其他 App，所以普通的菜单快捷键收不到。
/// 这里在悬停期间临时注册一个 ⌘, 的系统热键（Carbon RegisterEventHotKey），离开即注销：
/// - 不需要辅助功能/输入监控权限；
/// - 热键会被 HiBar 独占，不会同时触发前台 App 自己的设置；
/// - 只在悬停时生效，不影响平时在其他 App 里按 ⌘,。
@MainActor
final class HoverSettingsShortcut {
    static let shared = HoverSettingsShortcut()

    /// 触发时执行（由 AppDelegate 设置为打开设置窗口）
    var onTrigger: (() -> Void)?

    private static let signature = OSType(0x48425354) // "HBST"
    private static let hotKeyNumber: UInt32 = 2

    private var hoveringSources = Set<String>()
    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?

    private init() {}

    /// 各悬停来源（菜单栏图标 / 详情浮窗 / 桌面宠物）上报悬停状态，任一在悬停就启用热键
    func setHovering(_ hovering: Bool, source: String) {
        let changed = hovering ? hoveringSources.insert(source).inserted : hoveringSources.remove(source) != nil
        guard changed else { return }
        hoveringSources.isEmpty ? unregister() : register()
    }

    private func register() {
        guard hotKeyRef == nil else { return }
        if handlerRef == nil {
            var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: OSType(kEventHotKeyPressed))
            InstallEventHandler(
                GetApplicationEventTarget(),
                { _, event, _ in
                    var hotKeyID = EventHotKeyID()
                    let status = GetEventParameter(
                        event,
                        EventParamName(kEventParamDirectObject),
                        EventParamType(typeEventHotKeyID),
                        nil,
                        MemoryLayout<EventHotKeyID>.size,
                        nil,
                        &hotKeyID
                    )
                    guard status == noErr,
                          hotKeyID.signature == HoverSettingsShortcut.signature,
                          hotKeyID.id == HoverSettingsShortcut.hotKeyNumber else {
                        // 不是自己的热键，交给其他处理器（如云效面板的 Option+W）
                        return OSStatus(eventNotHandledErr)
                    }
                    DispatchQueue.main.async {
                        MainActor.assumeIsolated { HoverSettingsShortcut.shared.onTrigger?() }
                    }
                    return noErr
                },
                1,
                &eventType,
                nil,
                &handlerRef
            )
        }
        let hotKeyID = EventHotKeyID(signature: Self.signature, id: Self.hotKeyNumber)
        let status = RegisterEventHotKey(
            UInt32(kVK_ANSI_Comma),
            UInt32(cmdKey),
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
        if status != noErr {
            NSLog("[HiBar][HoverSettings] register ⌘, failed: \(status)")
            hotKeyRef = nil
        }
    }

    private func unregister() {
        if let ref = hotKeyRef {
            UnregisterEventHotKey(ref)
            hotKeyRef = nil
        }
    }
}
