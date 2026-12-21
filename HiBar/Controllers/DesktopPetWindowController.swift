import AppKit
import Combine

struct DesktopPetScreen {
    let frame: CGRect
    let visibleFrame: CGRect
}

struct DesktopPetMovementBounds {
    let minX: CGFloat
    let maxX: CGFloat
    let minY: CGFloat
    let maxY: CGFloat
}

final class DesktopPetIdleAnimationController {
    struct AnimationOption: Equatable {
        let svgName: String
        let duration: TimeInterval
    }

    static let idleThreshold: TimeInterval = 5
    static let defaultIdleSVG = "clawd-idle-follow.svg"
    static let animationOptions: [AnimationOption] = [
        AnimationOption(svgName: "clawd-idle-look.svg", duration: 6.5),
        AnimationOption(svgName: "clawd-working-debugger.svg", duration: 14),
        AnimationOption(svgName: "clawd-idle-reading.svg", duration: 14)
    ]

    private let randomIndexProvider: (Int) -> Int

    private(set) var currentIdleSVG = defaultIdleSVG
    private var lastCursorLocation: CGPoint?
    private var mouseStillSince: Date?
    private var activeAnimationEndTime: Date?
    private var hasPlayedAnimationSinceMovement = false
    private var wasEligibleForIdleAnimation = false

    init(randomIndexProvider: @escaping (Int) -> Int = { Int.random(in: 0..<$0) }) {
        self.randomIndexProvider = randomIndexProvider
    }

    func update(
        now: Date = Date(),
        cursorLocation: CGPoint,
        isEligibleForIdleAnimation: Bool
    ) -> String {
        guard isEligibleForIdleAnimation else {
            reset()
            return Self.defaultIdleSVG
        }

        if !wasEligibleForIdleAnimation {
            wasEligibleForIdleAnimation = true
            currentIdleSVG = Self.defaultIdleSVG
            lastCursorLocation = cursorLocation
            mouseStillSince = now
            activeAnimationEndTime = nil
            hasPlayedAnimationSinceMovement = false
            return currentIdleSVG
        }

        let didMove = lastCursorLocation.map { $0 != cursorLocation } ?? false
        lastCursorLocation = cursorLocation

        if didMove {
            mouseStillSince = now
            activeAnimationEndTime = nil
            hasPlayedAnimationSinceMovement = false
            currentIdleSVG = Self.defaultIdleSVG
            return currentIdleSVG
        }

        if let activeAnimationEndTime, now >= activeAnimationEndTime {
            self.activeAnimationEndTime = nil
            currentIdleSVG = Self.defaultIdleSVG
            return currentIdleSVG
        }

        if
            !hasPlayedAnimationSinceMovement,
            activeAnimationEndTime == nil,
            let mouseStillSince,
            now.timeIntervalSince(mouseStillSince) >= Self.idleThreshold
        {
        
            let options = Self.animationOptions
            let pickedIndex = min(max(randomIndexProvider(options.count), 0), options.count - 1)
            let picked = options[pickedIndex]
            currentIdleSVG = picked.svgName
            print("[Pet准备切换动画了 ] \(picked.svgName)")
            activeAnimationEndTime = now.addingTimeInterval(picked.duration)
            hasPlayedAnimationSinceMovement = true
        }

        return currentIdleSVG
    }

    private func reset() {
        currentIdleSVG = Self.defaultIdleSVG
        lastCursorLocation = nil
        mouseStillSince = nil
        activeAnimationEndTime = nil
        hasPlayedAnimationSinceMovement = false
        wasEligibleForIdleAnimation = false
    }
}

final class DesktopPetPanel: NSPanel {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}

@MainActor
final class DesktopPetWindowController {
    private enum PersistenceKeys {
        static let originX = "desktopPet.origin.x"
        static let originY = "desktopPet.origin.y"
        static let size = "desktopPet.size"
    }
    private enum ClampRatios {
        static let left: CGFloat = 0.25
        static let right: CGFloat = 0.25
        static let top: CGFloat = 0.6
        static let bottom: CGFloat = 0.04
    }

    private let appState: AppState
    private let menu: NSMenu?
    private let userDefaults: UserDefaults
    private let panel: NSPanel
    private let petView: DesktopPetView

    private var subscriptions = Set<AnyCancellable>()
    private var eyeTrackingTimer: Timer?
    private var currentPetState: DesktopPetState
    private(set) var selectedSize: DesktopPetSize
    private var isCursorPollingPaused = false
    private var lastEyeOffset = CGPoint.zero
    private var hasSentZeroEyeOffset = false
    private let idleAnimationController = DesktopPetIdleAnimationController()
    private var nativeDragStartMouseLocation: CGPoint?
    private var nativeDragStartPanelOrigin: CGPoint?
    private var nativeDragLocalMonitor: Any?
    private var nativeDragGlobalMonitor: Any?
    var onSizeChange: ((DesktopPetSize) -> Void)?
    var onFrameChange: (() -> Void)?

    init(appState: AppState, menu: NSMenu? = nil, userDefaults: UserDefaults = .standard) {
        self.appState = appState
        self.menu = menu
        self.userDefaults = userDefaults
        self.currentPetState = DesktopPetState(
            statusStore: appState.agentStatusStore
        )
        self.selectedSize = DesktopPetSize(
            storedValue: userDefaults.string(forKey: PersistenceKeys.size)
        )

        let panel = DesktopPetPanel(
            contentRect: NSRect(origin: .zero, size: selectedSize.nsSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = false

        let petView = DesktopPetView(size: selectedSize)
        self.petView = petView
        panel.contentView = petView
        self.panel = panel

        bindCallbacks()
        observeStatusStore()
        petView.render(currentPetState)
    }

    func show() {
        positionPanel()
        panel.orderFrontRegardless()
        startEyeTracking()
        renderCurrentState()
    }

    func hide() {
        endNativeDrag()
        stopEyeTracking()
        HoverSettingsShortcut.shared.setHovering(false, source: "desktopPet")
        panel.orderOut(nil)
    }

    /// 关闭桌面宠物时调用：停掉所有定时器、事件监听、Combine 订阅并释放 WKWebView
    func teardown() {
        hide()
        subscriptions.removeAll()
        onSizeChange = nil
        onFrameChange = nil
        petView.teardown()
        panel.contentView = nil
        panel.close()
    }

    func refreshLayout() {
        positionPanel()
    }

    var visibleScreenFrame: CGRect {
        let screen = panel.screen
            ?? screenContaining(point: panel.frame.center)
            ?? NSScreen.main
            ?? NSScreen.screens.first
        return screen?.visibleFrame ?? panel.frame
    }

    var panelFrame: CGRect {
        panel.frame
    }

    func setSize(_ size: DesktopPetSize) {
        guard selectedSize != size else {
            return
        }

        selectedSize = size
        userDefaults.set(size.rawValue, forKey: PersistenceKeys.size)

        let nextSize = size.nsSize
        petView.setPreferredSize(size)
        let nextOrigin = clampedPanelOrigin(
            for: panel.frame.origin,
            size: nextSize
        )

        panel.setFrame(
            NSRect(origin: nextOrigin, size: nextSize),
            display: panel.isVisible
        )
        persistPanelOrigin()
        onFrameChange?()
        onSizeChange?(size)

        if currentPetState.tracksEyes {
            updateEyeTracking()
        }
    }

    private func bindCallbacks() {
        petView.onFocusSession = { [weak self] in
            self?.focusDominantSession()
        }
        petView.onPauseCursorPolling = { [weak self] in
            self?.isCursorPollingPaused = true
            self?.resetEyesIfNeeded()
        }
        petView.onResumeCursorPolling = { [weak self] in
            self?.isCursorPollingPaused = false
            self?.renderCurrentState()
        }
        petView.onShowContextMenu = { [weak self] in
            self?.showContextMenu()
        }
        petView.onDragEnd = { [weak self] in
            self?.persistPanelOrigin()
        }
        petView.onBeginNativeDrag = { [weak self] in
            self?.beginNativeDrag()
        }
        petView.onEndNativeDrag = { [weak self] in
            self?.requestEndNativeDragFromRenderer()
        }
        petView.onDebugLog = { message in
            print("[DesktopPet] \(message)")
        }
    }

    private func observeStatusStore() {
        let store = appState.agentStatusStore
        Publishers.CombineLatest3(
            store.$sessions,
            store.$helperStatus,
            store.$pendingPermissionRequests
        )
        .receive(on: DispatchQueue.main)
        .sink { [weak self] _, _, _ in
            self?.renderCurrentState()
        }
        .store(in: &subscriptions)
    }

    private func renderCurrentState() {
        currentPetState = DesktopPetState(
            statusStore: appState.agentStatusStore,
            idleSVGOverride: currentIdleSVGOverride
        )
        petView.render(currentPetState)

        if currentPetState.tracksEyes {
            hasSentZeroEyeOffset = false
            updateEyeTracking()
        } else {
            resetEyesIfNeeded()
        }
    }

    private func positionPanel() {
        let fittingSize = selectedSize.nsSize
        panel.setContentSize(fittingSize)

        if let persistedOrigin = restoredPanelOrigin(for: fittingSize) {
            panel.setFrameOrigin(persistedOrigin)
            print("[DesktopPet] Restored frame \(panel.frame)")
            onFrameChange?()
            return
        }

        guard let screen = panel.screen ?? NSScreen.main ?? NSScreen.screens.first else {
            return
        }

        let visibleFrame = screen.visibleFrame
        let x = visibleFrame.maxX - fittingSize.width - 28
        let y = visibleFrame.minY + 28
        panel.setFrameOrigin(NSPoint(x: x, y: y))
        print("[DesktopPet] Panel frame \(panel.frame)")
        onFrameChange?()
    }

    private func startEyeTracking() {
        guard eyeTrackingTimer == nil else {
            return
        }

        eyeTrackingTimer = Timer.scheduledTimer(
            withTimeInterval: 1.0 / 15.0, // 15Hz 兼顾流畅度与低 CPU 占用
            repeats: true
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.updateHoverShortcut()
                self?.updateEyeTracking()
            }
        }
    }

    /// 鼠标在宠物上时启用「⌘, 打开设置」（复用眼球追踪的定时器，无需额外权限）
    private func updateHoverShortcut() {
        let hovering = panel.isVisible && panel.frame.contains(NSEvent.mouseLocation)
        HoverSettingsShortcut.shared.setHovering(hovering, source: "desktopPet")
    }

    private func stopEyeTracking() {
        eyeTrackingTimer?.invalidate()
        eyeTrackingTimer = nil
    }

    private func updateEyeTracking() {
        let cursorLocation = NSEvent.mouseLocation
        syncIdleAnimation(cursorLocation: cursorLocation)

        guard panel.isVisible, currentPetState.tracksEyes, !isCursorPollingPaused else {
            resetEyesIfNeeded()
            return
        }

        let nextOffset = Self.computeEyeOffset(
            cursor: cursorLocation,
            panelFrame: panel.frame
        )
        guard nextOffset != lastEyeOffset || hasSentZeroEyeOffset else {
            return
        }

        lastEyeOffset = nextOffset
        hasSentZeroEyeOffset = nextOffset == .zero
        petView.setEyeOffset(dx: nextOffset.x, dy: nextOffset.y)
    }

    private var currentIdleSVGOverride: String? {
        let currentSVG = idleAnimationController.currentIdleSVG
        return currentSVG == DesktopPetIdleAnimationController.defaultIdleSVG ? nil : currentSVG
    }

    private func syncIdleAnimation(cursorLocation: CGPoint) {
        let previousOverride = currentIdleSVGOverride
        _ = idleAnimationController.update(
            now: Date(),
            cursorLocation: cursorLocation,
            isEligibleForIdleAnimation: isEligibleForIdleAnimation
        )

        guard previousOverride != currentIdleSVGOverride else {
            return
        }

        renderCurrentState()
    }

    private var isEligibleForIdleAnimation: Bool {
        Self.shouldEnableRandomIdleAnimation(
            for: appState.agentStatusStore,
            panelIsVisible: panel.isVisible
        )
    }

    nonisolated static func shouldEnableRandomIdleAnimation(
        for store: AgentStatusStore,
        panelIsVisible: Bool
    ) -> Bool {
        guard panelIsVisible else {
            return false
        }

        guard store.pendingPermissionRequest == nil else {
            return false
        }

        guard store.transientDisplay == nil else {
            return false
        }

        guard store.dominantDisplayState == .idle else {
            return false
        }

        switch store.helperStatus {
        case .starting, .connected:
            return true
        case .disconnected, .degraded:
            return false
        }
    }

    nonisolated static func computeEyeOffset(cursor: CGPoint, panelFrame: CGRect) -> CGPoint {
        let objectRect = CGRect(
            x: panelFrame.origin.x + panelFrame.width * -0.45,
            y: panelFrame.origin.y + panelFrame.height * -0.25,
            width: panelFrame.width * 1.9,
            height: panelFrame.height * 1.3
        )

        let eyeScreenX = objectRect.origin.x + objectRect.width * (22.0 / 45.0)
        let eyeScreenY = objectRect.origin.y + objectRect.height * (34.0 / 45.0)

        let relX = cursor.x - eyeScreenX
        let relY = eyeScreenY - cursor.y
        let distance = sqrt(relX * relX + relY * relY)
        let maxOffset: CGFloat = 3

        var dx: CGFloat = 0
        var dy: CGFloat = 0
        if distance > 1 {
            let scale = min(1, distance / 300)
            dx = (relX / distance) * maxOffset * scale
            dy = (relY / distance) * maxOffset * scale
        }

        dx = (dx * 2).rounded() / 2
        dy = (dy * 2).rounded() / 2
        dy = min(1.5, max(-1.5, dy))

        return CGPoint(x: dx, y: dy)
    }

    nonisolated static func computeContextMenuAnchor(
        cursor: CGPoint,
        panelFrame: CGRect,
        viewSize: CGSize
    ) -> CGPoint {
        let localX = cursor.x - panelFrame.minX
        let localY = cursor.y - panelFrame.minY

        let clampedX = min(max(localX, 0), viewSize.width)
        let clampedY = min(max(localY, 0), viewSize.height)

        return CGPoint(x: clampedX, y: clampedY)
    }

    private func resetEyesIfNeeded() {
        guard !hasSentZeroEyeOffset || lastEyeOffset != .zero else {
            return
        }

        lastEyeOffset = .zero
        hasSentZeroEyeOffset = true
        petView.setEyeOffset(dx: 0, dy: 0)
    }

    private func beginNativeDrag() {
        let cursorLocation = NSEvent.mouseLocation

        nativeDragStartMouseLocation = cursorLocation
        nativeDragStartPanelOrigin = panel.frame.origin

        if nativeDragLocalMonitor == nil {
            nativeDragLocalMonitor = NSEvent.addLocalMonitorForEvents(
                matching: [.leftMouseDragged, .leftMouseUp]
            ) { [weak self] event in
                self?.handleNativeDragEvent(event)
                return event
            }
        }

        if nativeDragGlobalMonitor == nil {
            nativeDragGlobalMonitor = NSEvent.addGlobalMonitorForEvents(
                matching: [.leftMouseDragged, .leftMouseUp]
            ) { [weak self] event in
                Task { @MainActor [weak self] in
                    self?.handleNativeDragEvent(event)
                }
            }
        }
    }

    private func handleNativeDragEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDragged:
            updateNativeDrag(cursorLocation: NSEvent.mouseLocation)
        case .leftMouseUp:
            endNativeDrag()
        default:
            break
        }
    }

    private func updateNativeDrag(cursorLocation: CGPoint) {
        guard
            let startMouseLocation = nativeDragStartMouseLocation,
            let startPanelOrigin = nativeDragStartPanelOrigin
        else {
            return
        }

        let proposedOrigin = CGPoint(
            x: startPanelOrigin.x + (cursorLocation.x - startMouseLocation.x),
            y: startPanelOrigin.y + (cursorLocation.y - startMouseLocation.y)
        )
        let availableScreens = NSScreen.screens.map {
            DesktopPetScreen(frame: $0.frame, visibleFrame: $0.visibleFrame)
        }
        guard let targetScreen = Self.targetScreen(
            proposedOrigin: proposedOrigin,
            size: panel.frame.size,
            cursorLocation: cursorLocation,
            currentScreen: panel.screen.map {
                DesktopPetScreen(frame: $0.frame, visibleFrame: $0.visibleFrame)
            },
            screens: availableScreens
        ) else {
            return
        }
        let movementBounds = Self.movementBounds(for: targetScreen, size: panel.frame.size)

        let nextOrigin = Self.draggedOrigin(
            startOrigin: startPanelOrigin,
            startCursorLocation: startMouseLocation,
            currentCursorLocation: cursorLocation,
            currentOrigin: panel.frame.origin,
            size: panel.frame.size,
            movementBounds: movementBounds
        )
        panel.setFrameOrigin(NSPoint(x: nextOrigin.x, y: nextOrigin.y))
        onFrameChange?()
    }

    private func endNativeDrag() {
        nativeDragStartMouseLocation = nil
        nativeDragStartPanelOrigin = nil

        if let nativeDragLocalMonitor {
            NSEvent.removeMonitor(nativeDragLocalMonitor)
            self.nativeDragLocalMonitor = nil
        }

        if let nativeDragGlobalMonitor {
            NSEvent.removeMonitor(nativeDragGlobalMonitor)
            self.nativeDragGlobalMonitor = nil
        }

        persistPanelOrigin()
    }

    private func requestEndNativeDragFromRenderer() {
        let pressedMouseButtons = Int(NSEvent.pressedMouseButtons)
        guard Self.shouldFinishNativeDrag(
            requestedByRenderer: true,
            pressedMouseButtons: pressedMouseButtons
        ) else {
            print("[DesktopPet] Deferring renderer drag end while left mouse is still pressed")
            return
        }

        endNativeDrag()
    }

    private func persistPanelOrigin() {
        userDefaults.set(panel.frame.origin.x, forKey: PersistenceKeys.originX)
        userDefaults.set(panel.frame.origin.y, forKey: PersistenceKeys.originY)
    }

    private func restoredPanelOrigin(for size: NSSize) -> NSPoint? {
        guard userDefaults.object(forKey: PersistenceKeys.originX) != nil,
              userDefaults.object(forKey: PersistenceKeys.originY) != nil else {
            return nil
        }

        let storedOrigin = NSPoint(
            x: userDefaults.double(forKey: PersistenceKeys.originX),
            y: userDefaults.double(forKey: PersistenceKeys.originY)
        )

        let screen = screenContaining(point: storedOrigin)
            ?? NSScreen.main
            ?? NSScreen.screens.first

        guard screen?.visibleFrame != nil else {
            return storedOrigin
        }

        return clampedPanelOrigin(
            for: storedOrigin,
            size: size,
            preferredScreen: screen
        )
    }

    private func clampedPanelOrigin(
        for proposedOrigin: NSPoint,
        size: NSSize,
        preferredScreen: NSScreen? = nil,
        currentOrigin: NSPoint? = nil,
        cursorLocation: CGPoint? = nil
    ) -> NSPoint {
        let availableScreens = NSScreen.screens.map {
            DesktopPetScreen(frame: $0.frame, visibleFrame: $0.visibleFrame)
        }
        let resolvedCursorLocation = cursorLocation ?? NSEvent.mouseLocation
        let targetScreen = Self.targetScreen(
            proposedOrigin: proposedOrigin,
            size: size,
            cursorLocation: resolvedCursorLocation,
            preferredScreen: preferredScreen.map {
                DesktopPetScreen(frame: $0.frame, visibleFrame: $0.visibleFrame)
            },
            currentScreen: panel.screen.map {
                DesktopPetScreen(frame: $0.frame, visibleFrame: $0.visibleFrame)
            },
            screens: availableScreens
        )

        guard let targetScreen else {
            return proposedOrigin
        }

        let movementBounds = Self.movementBounds(for: targetScreen, size: size)

        let clampedOrigin = Self.clampedOrigin(
            proposedOrigin: proposedOrigin,
            size: size,
            movementBounds: movementBounds,
            currentOrigin: currentOrigin,
            cursorLocation: cursorLocation
        )

        return NSPoint(x: clampedOrigin.x, y: clampedOrigin.y)
    }

    private func showContextMenu() {
        guard let menu else {
            return
        }

        let anchor = Self.computeContextMenuAnchor(
            cursor: NSEvent.mouseLocation,
            panelFrame: panel.frame,
            viewSize: petView.bounds.size
        )

        menu.popUp(
            positioning: nil,
            at: anchor,
            in: petView
        )
    }

    private func focusDominantSession() {
        guard let session = appState.agentStatusStore.dominantSession else {
            return
        }

        if let sourcePID = session.sourcePID,
           let application = NSRunningApplication(processIdentifier: pid_t(sourcePID)) {
            application.activate()
            return
        }

        if let agentPID = session.agentPID,
           let application = NSRunningApplication(processIdentifier: pid_t(agentPID)) {
            application.activate()
        }
    }

    private func screenContaining(point: CGPoint) -> NSScreen? {
        NSScreen.screens.first { $0.frame.contains(point) }
    }

    nonisolated static func targetScreen(
        proposedOrigin: CGPoint,
        size: CGSize,
        cursorLocation: CGPoint,
        preferredScreen: DesktopPetScreen? = nil,
        currentScreen: DesktopPetScreen? = nil,
        screens: [DesktopPetScreen]
    ) -> DesktopPetScreen? {
        if let preferredScreen {
            return preferredScreen
        }

        let proposedFrame = CGRect(origin: proposedOrigin, size: size)

        let candidates: [CGPoint] = [
            cursorLocation,
            proposedOrigin,
            proposedFrame.center
        ]

        for point in candidates {
            if let screen = screens.first(where: { $0.frame.contains(point) }) {
                return screen
            }
        }

        return currentScreen ?? screens.first
    }

    nonisolated static func movementBounds(
        for screen: DesktopPetScreen,
        size: CGSize = DesktopPetSize.defaultValue.nsSize
    ) -> DesktopPetMovementBounds {
        let leftMargin = size.width * ClampRatios.left
        let rightMargin = size.width * ClampRatios.right
        let topMargin = size.height * ClampRatios.top
        let bottomMargin = size.height * ClampRatios.bottom

        return DesktopPetMovementBounds(
            minX: screen.visibleFrame.minX - leftMargin,
            maxX: screen.visibleFrame.maxX + rightMargin,
            minY: screen.visibleFrame.minY - bottomMargin,
            maxY: screen.visibleFrame.maxY + topMargin
        )
    }

    nonisolated static func targetVisibleFrame(
        proposedOrigin: CGPoint,
        size: CGSize,
        cursorLocation: CGPoint,
        preferredVisibleFrame: CGRect? = nil,
        currentVisibleFrame: CGRect? = nil,
        screens: [DesktopPetScreen]
    ) -> CGRect? {
        targetScreen(
            proposedOrigin: proposedOrigin,
            size: size,
            cursorLocation: cursorLocation,
            preferredScreen: preferredVisibleFrame.map {
                DesktopPetScreen(frame: $0, visibleFrame: $0)
            },
            currentScreen: currentVisibleFrame.map {
                DesktopPetScreen(frame: $0, visibleFrame: $0)
            },
            screens: screens
        )?.visibleFrame
    }

    nonisolated static func clampedOrigin(
        proposedOrigin: CGPoint,
        size: CGSize,
        movementBounds: DesktopPetMovementBounds,
        currentOrigin: CGPoint? = nil,
        cursorLocation: CGPoint? = nil
    ) -> CGPoint {
        let clampedX = min(
            max(proposedOrigin.x, movementBounds.minX),
            movementBounds.maxX - size.width
        )
        var clampedY = min(
            max(proposedOrigin.y, movementBounds.minY),
            movementBounds.maxY - size.height
        )

        if let currentOrigin,
           let cursorLocation,
           proposedOrigin.y > currentOrigin.y,
           cursorLocation.y >= movementBounds.maxY - 24 {
            clampedY = movementBounds.maxY - size.height
        }

        return CGPoint(x: clampedX, y: clampedY)
    }

    nonisolated static func clampedOrigin(
        proposedOrigin: CGPoint,
        size: CGSize,
        visibleFrame: CGRect,
        currentOrigin: CGPoint? = nil,
        cursorLocation: CGPoint? = nil
    ) -> CGPoint {
        clampedOrigin(
            proposedOrigin: proposedOrigin,
            size: size,
            movementBounds: DesktopPetMovementBounds(
                minX: visibleFrame.minX,
                maxX: visibleFrame.maxX,
                minY: visibleFrame.minY,
                maxY: visibleFrame.maxY
            ),
            currentOrigin: currentOrigin,
            cursorLocation: cursorLocation
        )
    }

    nonisolated static func draggedOrigin(
        startOrigin: CGPoint,
        startCursorLocation: CGPoint,
        currentCursorLocation: CGPoint,
        currentOrigin: CGPoint? = nil,
        size: CGSize,
        movementBounds: DesktopPetMovementBounds
    ) -> CGPoint {
        let proposedOrigin = CGPoint(
            x: startOrigin.x + (currentCursorLocation.x - startCursorLocation.x),
            y: startOrigin.y + (currentCursorLocation.y - startCursorLocation.y)
        )

        return clampedOrigin(
            proposedOrigin: proposedOrigin,
            size: size,
            movementBounds: movementBounds,
            currentOrigin: currentOrigin ?? startOrigin,
            cursorLocation: currentCursorLocation
        )
    }

    nonisolated static func draggedOrigin(
        startOrigin: CGPoint,
        startCursorLocation: CGPoint,
        currentCursorLocation: CGPoint,
        currentOrigin: CGPoint? = nil,
        size: CGSize,
        visibleFrame: CGRect
    ) -> CGPoint {
        draggedOrigin(
            startOrigin: startOrigin,
            startCursorLocation: startCursorLocation,
            currentCursorLocation: currentCursorLocation,
            currentOrigin: currentOrigin,
            size: size,
            movementBounds: DesktopPetMovementBounds(
                minX: visibleFrame.minX,
                maxX: visibleFrame.maxX,
                minY: visibleFrame.minY,
                maxY: visibleFrame.maxY
            )
        )
    }

    nonisolated static func shouldFinishNativeDrag(
        requestedByRenderer: Bool,
        pressedMouseButtons: Int
    ) -> Bool {
        let leftMouseButtonMask = 1
        if requestedByRenderer, pressedMouseButtons & leftMouseButtonMask != 0 {
            return false
        }

        return true
    }
}

private extension CGRect {
    var center: CGPoint {
        CGPoint(x: midX, y: midY)
    }
}
