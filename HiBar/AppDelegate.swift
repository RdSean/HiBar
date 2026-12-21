import Cocoa
import Combine
import SwiftUI
import Darwin
import Carbon

struct BubbleScreen {
    let frame: CGRect
    let visibleFrame: CGRect
}

@MainActor
class AppDelegate: NSObject, NSApplicationDelegate {
    var statusItem: NSStatusItem!
    var appState = AppState()
    lazy var bridgeClient = BridgeClient(statusStore: appState.agentStatusStore)
    var popover: NSPopover!
    var detailPanel: NSPanel!
    var contextMenu: NSMenu!
    var settingsWindow: NSWindow?
    var desktopPetWindowController: DesktopPetWindowController?
    var petToggleMenuItem: NSMenuItem?
    var petSizeMenuItem: NSMenuItem?
    var petSizeMenu: NSMenu?
    var permissionBubbleManager: PermissionBubbleManager?

    private static let desktopPetEnabledKey = "desktopPet.enabled"
    private var isDesktopPetEnabled: Bool {
        get {
            if UserDefaults.standard.object(forKey: Self.desktopPetEnabledKey) == nil { return true }
            return UserDefaults.standard.bool(forKey: Self.desktopPetEnabledKey)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: Self.desktopPetEnabledKey)
        }
    }
    
    // Dot Device Integration
    var dotManager = DotDeviceManager()

    // 全局快捷键监听（Option+W）
    private var yunxiaoHotKeyRef: EventHotKeyRef?
    private var yunxiaoHotKeyHandler: EventHandlerRef?

    private var isHoveringIcon = false
    private var isHoveringPanel = false
    private var isDetailPersistent = false
    private var closeTimer: Timer?
    private var localClickMonitor: Any?
    private var globalClickMonitor: Any?
    private var bridgeProcess: Process?
    private var bridgeStdinPipe: Pipe?
    private var bridgeStdoutPipe: Pipe?
    private var bridgeStderrPipe: Pipe?
    private var bridgeOutputBuffer = Data()
    private var subscriptions = Set<AnyCancellable>()
    
    func applicationDidFinishLaunching(_ notification: Notification) {
        _ = bridgeClient
        if isRunningUnderXCTest {
            logAgentBridge("Skipping helper launch while running under XCTest.")
        } else {
            logCodexAccessProbe()
            startAgentBridgeIfAvailable()
        }

        // 0. Initialize Dot Manager
        dotManager.configure(with: appState)

        // 0.1 启动云效自动刷新（仅在已配置令牌时）
        YunxiaoService.shared.startAutoRefresh()

        // 0.2 注册全局快捷键（Option+W，可在设置里修改）
        YunxiaoPanel.shared.configure(usageTracker: appState.usageTracker)
        registerYunxiaoHotkey()

        // 0.3 主菜单：accessory App 不显示菜单栏，但 ⌘, / ⌘Q / ⌘C ⌘V 等快捷键靠它分发
        setupMainMenu()
        // 悬停在菜单栏图标 / 详情浮窗 / 桌面宠物上时，⌘, 打开设置
        HoverSettingsShortcut.shared.onTrigger = { [weak self] in
            self?.openSettings()
        }
        
        // 1. Create Status Item
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        
        // 2. Setup Context Menu
        setupContextMenu()

        // 3. Setup Popover (Input)
        popover = NSPopover()
        popover.contentSize = NSSize(width: 320, height: 200)
        popover.behavior = .transient
        popover.contentViewController = NSHostingController(rootView: InputView(appState: appState, onClose: { [weak self] in
            self?.popover.performClose(nil)
        }))
        
        // 4. Setup Detail Panel (Hover)
        createDetailPanel()
        observeDetailPanelLayoutChanges()

        // 4.5 Setup Desktop Pet（按开关决定是否创建，关闭时不创建 WKWebView，零后台开销）
        syncDesktopPetLifecycle()

        permissionBubbleManager = PermissionBubbleManager(
            onDecision: { [weak self] requestID, isAllowed in
                self?.sendPermissionDecision(
                    requestID: requestID,
                    isAllowed: isAllowed
                )
            }
        )
        observePermissionRequests()
        
        // 5. Setup Menu Bar View
        if let button = statusItem.button {
            // Remove default styling/image/title so our SwiftUI view controls it completely
            button.image = nil
            button.title = ""
            
            let menuBarView = MenuBarView(
                appState: appState,
                onHoverChange: { [weak self] isHovering in
                    self?.handleHover(isHovering)
                },
                onClick: { [weak self] in
                    self?.toggleDetailPersistence()
                },
                onSecondaryClick: { [weak self] in
                     self?.statusItem.menu = self?.contextMenu
                     self?.statusItem.button?.performClick(nil)
                     self?.statusItem.menu = nil
                }
            )
            
            let hostingView = MenuBarHostingView(rootView: menuBarView)
            hostingView.onRightClick = { [weak self] in
                self?.statusItem.menu = self?.contextMenu
                self?.statusItem.button?.performClick(nil)
                self?.statusItem.menu = nil
            }
            hostingView.translatesAutoresizingMaskIntoConstraints = false
            
            // Important: Allow the hosting view to pass clicks through if needed, 
            // but here we are handling clicks in SwiftUI, so we keep interaction enabled.
            
            button.addSubview(hostingView)
            
            // Constraints to fill the button. 
            // We need to ensure the button's size is also driven by the hostingView's intrinsic content size.
            NSLayoutConstraint.activate([
                hostingView.topAnchor.constraint(equalTo: button.topAnchor),
                hostingView.bottomAnchor.constraint(equalTo: button.bottomAnchor),
                hostingView.leadingAnchor.constraint(equalTo: button.leadingAnchor),
                hostingView.trailingAnchor.constraint(equalTo: button.trailingAnchor),
                
                // Drive the button's size from the hosting view
                button.widthAnchor.constraint(equalTo: hostingView.widthAnchor),
                button.heightAnchor.constraint(equalTo: hostingView.heightAnchor)
            ])
        }
    }
    
    func setupContextMenu() {
        contextMenu = NSMenu()
        
        // Settings
        let settingsItem = NSMenuItem(title: NSLocalizedString("Settings", comment: "Settings"), action: #selector(openSettings), keyEquivalent: ",")
        contextMenu.addItem(settingsItem)

        let petToggleItem = NSMenuItem(
            title: NSLocalizedString("桌面宠物", comment: "Toggle Desktop Pet"),
            action: #selector(toggleDesktopPet),
            keyEquivalent: ""
        )
        petToggleItem.target = self
        petToggleItem.state = isDesktopPetEnabled ? .on : .off
        contextMenu.addItem(petToggleItem)
        self.petToggleMenuItem = petToggleItem

        let petSizeTitle = NSLocalizedString("Pet Size", comment: "Pet Size")
        let petSizeItem = NSMenuItem(title: petSizeTitle, action: nil, keyEquivalent: "")
        let petSizeMenu = NSMenu(title: petSizeTitle)
        for size in DesktopPetSize.allCases {
            let item = NSMenuItem(
                title: size.rawValue,
                action: #selector(selectPetSize(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = size.rawValue
            petSizeMenu.addItem(item)
        }
        petSizeItem.submenu = petSizeMenu
        petSizeItem.isEnabled = isDesktopPetEnabled
        contextMenu.addItem(petSizeItem)
        self.petSizeMenuItem = petSizeItem
        self.petSizeMenu = petSizeMenu
        
        contextMenu.addItem(NSMenuItem.separator())
        
        // Quit
        let quitItem = NSMenuItem(title: NSLocalizedString("Quit", comment: "Quit"), action: #selector(quitApp), keyEquivalent: "q")
        contextMenu.addItem(quitItem)
    }

    @objc func toggleDesktopPet() {
        isDesktopPetEnabled.toggle()
        syncDesktopPetLifecycle()
    }

    private func syncDesktopPetLifecycle() {
        let enabled = isDesktopPetEnabled
        petToggleMenuItem?.state = enabled ? .on : .off
        petSizeMenuItem?.isEnabled = enabled

        if enabled {
            if desktopPetWindowController == nil {
                let controller = DesktopPetWindowController(
                    appState: appState,
                    menu: contextMenu
                )
                controller.onSizeChange = { [weak self] _ in
                    self?.refreshPetSizeMenuState()
                }
                controller.onFrameChange = { [weak self] in
                    self?.syncPermissionBubbles(
                        self?.appState.agentStatusStore.pendingPermissionRequests ?? []
                    )
                }
                desktopPetWindowController = controller
            }
            refreshPetSizeMenuState()
            desktopPetWindowController?.show()
        } else {
            desktopPetWindowController?.teardown()
            desktopPetWindowController = nil
        }
    }

    @objc func selectPetSize(_ sender: NSMenuItem) {
        guard
            let rawValue = sender.representedObject as? String,
            let size = DesktopPetSize(rawValue: rawValue)
        else {
            return
        }

        desktopPetWindowController?.setSize(size)
        refreshPetSizeMenuState()
    }

    func refreshPetSizeMenuState() {
        let activeSize = desktopPetWindowController?.selectedSize ?? .defaultValue
        for item in petSizeMenu?.items ?? [] {
            guard
                let rawValue = item.representedObject as? String,
                let size = DesktopPetSize(rawValue: rawValue)
            else {
                item.state = .off
                continue
            }

            item.state = size == activeSize ? .on : .off
        }
    }

    @objc func openSettings() {
        // 云效面板层级更高，先收起，避免设置窗口被挡住
        YunxiaoPanel.shared.close()
        if !isDetailPersistent { detachDetailContent() }
        if settingsWindow == nil {
            let settingsView = SettingsView(appState: appState)
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 700, height: 500),
                styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            window.title = NSLocalizedString("Settings", comment: "Settings")
            window.center()
            window.isReleasedWhenClosed = false
            window.titlebarAppearsTransparent = true
            window.toolbarStyle = .unified
            
            window.contentView = NSHostingView(rootView: settingsView.environmentObject(appState))
            settingsWindow = window
        }
        
        settingsWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc func quitApp() {
        NSApplication.shared.terminate(nil)
    }

    // MARK: - 主菜单

    /// accessory App 没有可见的菜单栏，但 AppKit 仍通过 mainMenu 分发菜单快捷键。
    /// 之前没有 mainMenu，所以在云效面板、设置窗口里按 ⌘, 无响应，输入框里 ⌘C/⌘V 也可能失效。
    private func setupMainMenu() {
        let mainMenu = NSMenu()

        // App 菜单
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        let settingsItem = NSMenuItem(title: NSLocalizedString("Settings", comment: "Settings") + "…",
                                      action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        appMenu.addItem(settingsItem)
        appMenu.addItem(.separator())
        // 不给 ⌘Q：唤出云效面板时 HiBar 会成为前台，避免顺手 ⌘Q 把常驻的菜单栏 App 退出
        let quitItem = NSMenuItem(title: NSLocalizedString("Quit", comment: "Quit"),
                                  action: #selector(quitApp), keyEquivalent: "")
        quitItem.target = self
        appMenu.addItem(quitItem)
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)

        // Edit 菜单：标准选择器发给第一响应者（输入框）
        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu
        mainMenu.addItem(editItem)

        // Window 菜单
        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowItem.submenu = windowMenu
        mainMenu.addItem(windowItem)

        NSApp.mainMenu = mainMenu
    }

    // MARK: - 云效快捷键

    /// 默认 Option+W (keyCode=13, modifiers=.option)
    /// 使用 Carbon RegisterEventHotKey，适合菜单栏 app 的全局热键。
    func registerYunxiaoHotkey() {
        unregisterYunxiaoHotkey()

        let keyCode: UInt32 = {
            let v = UserDefaults.standard.integer(forKey: "yunxiaoHotkeyKeyCode")
            return v > 0 ? UInt32(v) : UInt32(kVK_ANSI_W)
        }()
        let nsRawMods: UInt = {
            let v = UserDefaults.standard.integer(forKey: "yunxiaoHotkeyModifiers")
            return v > 0 ? UInt(v) : NSEvent.ModifierFlags.option.rawValue
        }()
        let carbonMods = carbonModifierFlags(from: NSEvent.ModifierFlags(rawValue: nsRawMods))

        let hotKeyID = EventHotKeyID(signature: OSType(0x48425958), id: 1) // "HBYX"
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: OSType(kEventHotKeyPressed))

        let handlerStatus = InstallEventHandler(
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
                if status == noErr && hotKeyID.signature == OSType(0x48425958) && hotKeyID.id == 1 {
                    NSLog("[HiBar][YunxiaoHotkey] triggered")
                    DispatchQueue.main.async { YunxiaoPanel.shared.toggle() }
                    return noErr
                }
                // 不是自己的热键（如悬停 ⌘,），继续传给其他处理器
                return OSStatus(eventNotHandledErr)
            },
            1,
            &eventType,
            nil,
            &yunxiaoHotKeyHandler
        )

        let registerStatus = RegisterEventHotKey(
            keyCode,
            carbonMods,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &yunxiaoHotKeyRef
        )

        NSLog("[HiBar][YunxiaoHotkey] register keyCode=\(keyCode) nsMods=\(nsRawMods) carbonMods=\(carbonMods) handlerStatus=\(handlerStatus) registerStatus=\(registerStatus)")
    }

    func unregisterYunxiaoHotkey() {
        if let ref = yunxiaoHotKeyRef {
            UnregisterEventHotKey(ref)
            yunxiaoHotKeyRef = nil
        }
        if let handler = yunxiaoHotKeyHandler {
            RemoveEventHandler(handler)
            yunxiaoHotKeyHandler = nil
        }
    }

    private func carbonModifierFlags(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var result: UInt32 = 0
        if flags.contains(.command) { result |= UInt32(cmdKey) }
        if flags.contains(.option)  { result |= UInt32(optionKey) }
        if flags.contains(.control) { result |= UInt32(controlKey) }
        if flags.contains(.shift)   { result |= UInt32(shiftKey) }
        return result
    }

    func applicationWillTerminate(_ notification: Notification) {
        unregisterYunxiaoHotkey()
        permissionBubbleManager?.closeAll()
        desktopPetWindowController?.teardown()
        desktopPetWindowController = nil
        stopAgentBridge()
    }
    
    func createDetailPanel() {
        // Create a borderless, floating panel
        detailPanel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 100),
            styleMask: [.nonactivatingPanel, .fullSizeContentView], 
            backing: .buffered,
            defer: false
        )
        detailPanel.isFloatingPanel = true
        detailPanel.level = .floating // Show above most things
        detailPanel.collectionBehavior = [.canJoinAllSpaces, .transient]
        detailPanel.backgroundColor = .clear
        detailPanel.hasShadow = true
        // 隐藏时不挂载 SwiftUI 视图树，杜绝后台空转重绘
        detailPanel.contentView = nil
    }

    private func attachDetailContentIfNeeded() {
        guard detailPanel.contentView == nil else { return }
        let contentView = DetailView(appState: appState, onHoverChange: { [weak self] isHovering in
            self?.isHoveringPanel = isHovering
            HoverSettingsShortcut.shared.setHovering(isHovering, source: "detailPanel")
            self?.updateDetailVisibility()
        })
            .background(VisualEffectView(material: .hudWindow, blendingMode: .behindWindow))
            .cornerRadius(8)
        detailPanel.contentView = NSHostingView(rootView: contentView)
    }

    private func detachDetailContent() {
        detailPanel.orderOut(nil)
        detailPanel.contentView = nil
    }

    private func observeDetailPanelLayoutChanges() {
        HoverPanelConfig.shared.$sections
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                DispatchQueue.main.async { self?.resizeDetailPanelIfVisible() }
            }
            .store(in: &subscriptions)

        appState.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                DispatchQueue.main.async { self?.resizeDetailPanelIfVisible() }
            }
            .store(in: &subscriptions)
    }

    private func resizeDetailPanelIfVisible() {
        guard detailPanel?.isVisible == true,
              let button = statusItem.button,
              let window = button.window else { return }
        detailPanel.contentView?.layoutSubtreeIfNeeded()
        let panelSize = detailPanel.contentView?.fittingSize ?? CGSize(width: 300, height: 100)
        guard abs(detailPanel.frame.height - panelSize.height) > 0.5
                || abs(detailPanel.frame.width - panelSize.width) > 0.5 else { return }
        let buttonRect = window.convertToScreen(button.frame)
        let x = buttonRect.origin.x + (buttonRect.width - panelSize.width) / 2
        let y = buttonRect.origin.y - panelSize.height - 5
        detailPanel.setFrame(NSRect(x: x, y: y, width: panelSize.width, height: panelSize.height), display: true)
    }
    
    func toggleDetailPersistence() {
        if isDetailPersistent {
            hideDetail()
        } else {
            showDetail(persistent: true)
        }
    }
    
    func showDetail(persistent: Bool) {
        if persistent {
            isDetailPersistent = true
            setupClickMonitor()
        }
        
        // Hide popover if showing
        if popover.isShown {
            popover.performClose(nil)
        }
        
        updateDetailVisibility()
    }
    
    func hideDetail() {
        isDetailPersistent = false
        isHoveringIcon = false
        isHoveringPanel = false
        HoverSettingsShortcut.shared.setHovering(false, source: "statusItem")
        HoverSettingsShortcut.shared.setHovering(false, source: "detailPanel")
        removeClickMonitor()
        detachDetailContent()
    }
    
    private func setupClickMonitor() {
        if localClickMonitor == nil {
            localClickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
                self?.handleOutsideClick(event: event)
                return event
            }
        }
        
        if globalClickMonitor == nil {
            globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
                self?.handleOutsideClick(event: event)
            }
        }
    }
    
    private func handleOutsideClick(event: NSEvent) {
        guard isDetailPersistent else { return }
        
        // If the click is not in the detail panel and not in the status item button, close it
        if let window = event.window, window == detailPanel {
            return
        }
        
        if let button = statusItem.button, let window = button.window, event.window == window {
            // Click on the menu bar button is handled by the button itself (toggle logic)
            return
        }
        
        // Clicked outside
        hideDetail()
    }
    
    private func removeClickMonitor() {
        if let monitor = localClickMonitor {
            NSEvent.removeMonitor(monitor)
            localClickMonitor = nil
        }
        if let monitor = globalClickMonitor {
            NSEvent.removeMonitor(monitor)
            globalClickMonitor = nil
        }
    }
    
    func togglePopover() {
        if let button = statusItem.button {
            if popover.isShown {
                popover.performClose(nil)
            } else {
                // Hide detail panel if showing
                hideDetail()
                
                popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
                // Activate app to ensure text field focus
                NSApp.activate(ignoringOtherApps: true)
            }
        }
    }
    
    func handleHover(_ isHovering: Bool) {
        isHoveringIcon = isHovering
        HoverSettingsShortcut.shared.setHovering(isHovering, source: "statusItem")
        updateDetailVisibility()
    }

    private func updateDetailVisibility() {
        // Do not show detail if popover (editor) is open
        if popover.isShown { return }
        
        if isDetailPersistent || isHoveringIcon || isHoveringPanel {
            // Cancel any pending close timer
            closeTimer?.invalidate()
            closeTimer = nil
            
            if !detailPanel.isVisible {
                if let button = statusItem.button, let window = button.window {
                    attachDetailContentIfNeeded()
                    detailPanel.contentView?.layoutSubtreeIfNeeded()
                    let buttonRect = window.convertToScreen(button.frame)
                    let panelSize = detailPanel.contentView?.fittingSize ?? CGSize(width: 300, height: 100)
                    detailPanel.setContentSize(panelSize)
                    
                    // Calculate position: Centered below the menu item
                    let x = buttonRect.origin.x + (buttonRect.width - panelSize.width) / 2
                    let y = buttonRect.origin.y - panelSize.height - 5
                    
                    detailPanel.setFrameOrigin(NSPoint(x: x, y: y))
                    detailPanel.orderFront(nil)
                }
            }
        } else {
            // Delay closing to allow moving mouse from icon to panel
            if closeTimer == nil {
                closeTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: false) { [weak self] _ in
                    Task { @MainActor [weak self] in
                        guard let self = self else { return }
                        if !self.isDetailPersistent && !self.isHoveringIcon && !self.isHoveringPanel {
                            self.detachDetailContent()
                        }
                        self.closeTimer = nil
                    }
                }
            }
        }
    }

    private func startAgentBridgeIfAvailable() {
        guard bridgeProcess == nil else {
            logAgentBridge("Launch skipped because helper is already running.")
            return
        }

        guard let executableURL = bundledAgentBridgeExecutableURL() else {
            let expectedPath = Bundle.main.bundleURL
                .appendingPathComponent("Contents", isDirectory: true)
                .appendingPathComponent("Helpers", isDirectory: true)
                .appendingPathComponent("AgentBridge", isDirectory: false)
                .path
            logAgentBridge("Helper executable not found at \(expectedPath)")
            return
        }

        logAgentBridge("Launching helper from \(executableURL.path)")

        let process = Process()
        let stdinPipe = Pipe()
        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()

        process.executableURL = executableURL
        process.standardInput = stdinPipe
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe
        process.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async {
                self?.logAgentBridge("Helper terminated.")
                self?.stopAgentBridge(clearProcess: false)
                self?.appState.agentStatusStore.clearAll()
            }
        }

        stdoutPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else {
                return
            }

            DispatchQueue.main.async {
                self?.ingestBridgeOutput(data)
            }
        }

        stderrPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else {
                return
            }

            let text = String(decoding: data, as: UTF8.self)
            for line in text.split(separator: "\n", omittingEmptySubsequences: true) {
                DispatchQueue.main.async {
                    self?.logAgentBridge(String(line))
                }
            }
        }

        do {
            try process.run()
            bridgeStdinPipe = stdinPipe
            bridgeStdoutPipe = stdoutPipe
            bridgeStderrPipe = stderrPipe
            bridgeProcess = process
            logAgentBridge("Helper started with pid \(process.processIdentifier)")
        } catch {
            bridgeStdinPipe = nil
            stdoutPipe.fileHandleForReading.readabilityHandler = nil
            bridgeStdoutPipe = nil
            stderrPipe.fileHandleForReading.readabilityHandler = nil
            bridgeStderrPipe = nil
            bridgeProcess = nil
            logAgentBridge("Failed to launch helper: \(error.localizedDescription)")
        }
    }

    private func stopAgentBridge(clearProcess: Bool = true) {
        try? bridgeStdinPipe?.fileHandleForWriting.close()
        bridgeStdinPipe = nil
        bridgeStdoutPipe?.fileHandleForReading.readabilityHandler = nil
        bridgeStdoutPipe = nil
        bridgeStderrPipe?.fileHandleForReading.readabilityHandler = nil
        bridgeStderrPipe = nil
        bridgeOutputBuffer.removeAll(keepingCapacity: false)

        guard clearProcess, let bridgeProcess else {
            return
        }

        if bridgeProcess.isRunning {
            bridgeProcess.terminate()
        }

        self.bridgeProcess = nil
    }

    private func bundledAgentBridgeExecutableURL() -> URL? {
        let candidate = Bundle.main.bundleURL
            .appendingPathComponent("Contents", isDirectory: true)
            .appendingPathComponent("Helpers", isDirectory: true)
            .appendingPathComponent("AgentBridge", isDirectory: false)

        guard FileManager.default.isExecutableFile(atPath: candidate.path) else {
            return nil
        }

        return candidate
    }

    private func logAgentBridge(_ message: String) {
        print("[AgentBridge] \(message)")
    }

    private var isRunningUnderXCTest: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    private func logCodexAccessProbe() {
        guard let passwordEntry = getpwuid(getuid()) else {
            logAgentBridge("Codex probe failed: could not resolve user home directory.")
            return
        }

        let homeDirectory = String(cString: passwordEntry.pointee.pw_dir)
        let codexSessionsPath = (homeDirectory as NSString).appendingPathComponent(".codex/sessions")
        let fileManager = FileManager.default
        let exists = fileManager.fileExists(atPath: codexSessionsPath)
        let readable = fileManager.isReadableFile(atPath: codexSessionsPath)

        logAgentBridge(
            "Codex probe path=\(codexSessionsPath) exists=\(exists) readable=\(readable)"
        )
    }

    private func ingestBridgeOutput(_ data: Data) {
        bridgeOutputBuffer.append(data)

        while let newlineIndex = bridgeOutputBuffer.firstIndex(of: 0x0A) {
            let frame = bridgeOutputBuffer.prefix(upTo: newlineIndex)
            bridgeOutputBuffer.removeSubrange(...newlineIndex)

            guard !frame.isEmpty else {
                continue
            }

            do {
                try bridgeClient.handle(messageData: Data(frame))
            } catch {
                continue
            }
        }
    }

    private func observePermissionRequests() {
        appState.agentStatusStore.$pendingPermissionRequests
            .receive(on: DispatchQueue.main)
            .sink { [weak self] requests in
                self?.syncPermissionBubbles(requests)
            }
            .store(in: &subscriptions)
    }

    private func syncPermissionBubbles(_ requests: [PendingPermissionRequest]) {
        guard let permissionBubbleManager else {
            return
        }

        permissionBubbleManager.sync(
            requests: requests,
            visibleFrame: currentBubbleVisibleFrame(),
            petFrame: desktopPetWindowController?.panelFrame
        )
    }

    private func currentBubbleVisibleFrame() -> CGRect {
        Self.bubbleVisibleFrame(
            petVisibleFrame: desktopPetWindowController?.visibleScreenFrame,
            mouseLocation: NSEvent.mouseLocation,
            screens: NSScreen.screens.map {
                BubbleScreen(frame: $0.frame, visibleFrame: $0.visibleFrame)
            }
        )
    }

    nonisolated static func bubbleVisibleFrame(
        petVisibleFrame: CGRect?,
        mouseLocation: CGPoint,
        screens: [BubbleScreen]
    ) -> CGRect {
        if let petVisibleFrame {
            return petVisibleFrame
        }

        if let visibleFrame = screens.first(where: { $0.frame.contains(mouseLocation) })?.visibleFrame {
            return visibleFrame
        }

        return screens.first?.visibleFrame
            ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
    }

    private func sendPermissionDecision(
        requestID: String,
        isAllowed: Bool
    ) {
        do {
            let command = try bridgeClient.makePermissionDecisionCommand(
                requestID: requestID,
                isAllowed: isAllowed
            )
            try bridgeStdinPipe?.fileHandleForWriting.write(contentsOf: command)
            logAgentBridge(
                "Sent permission decision requestID=\(requestID) allowed=\(isAllowed)"
            )
        } catch {
            logAgentBridge("Failed to send permission decision: \(error.localizedDescription)")
        }
    }
}

// Reusable VisualEffectView
struct VisualEffectView: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    let blendingMode: NSVisualEffectView.BlendingMode

    func makeNSView(context: Context) -> NSVisualEffectView {
        let visualEffectView = NSVisualEffectView()
        visualEffectView.material = material
        visualEffectView.blendingMode = blendingMode
        visualEffectView.state = .active
        return visualEffectView
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
    }
}
