import AppKit
import Combine

struct DesktopPetScreen {
    let frame: CGRect
    let visibleFrame: CGRect
}

@MainActor
final class DesktopPetWindowController {
    private enum PersistenceKeys {
        static let originX = "desktopPet.origin.x"
        static let originY = "desktopPet.origin.y"
        static let size = "desktopPet.size"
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
    var onSizeChange: ((DesktopPetSize) -> Void)?
    var onFrameChange: (() -> Void)?

    init(appState: AppState, menu: NSMenu? = nil, userDefaults: UserDefaults = .standard) {
        self.appState = appState
        self.menu = menu
        self.userDefaults = userDefaults
        self.currentPetState = DesktopPetState(statusStore: appState.agentStatusStore)
        self.selectedSize = DesktopPetSize(
            storedValue: userDefaults.string(forKey: PersistenceKeys.size)
        )

        let panel = NSPanel(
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
        stopEyeTracking()
        panel.orderOut(nil)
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
        petView.onMoveWindowBy = { [weak self] dx, dy in
            self?.movePanelBy(dx: dx, dy: dy)
        }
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
        currentPetState = DesktopPetState(statusStore: appState.agentStatusStore)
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
            withTimeInterval: 0.05,
            repeats: true
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.updateEyeTracking()
            }
        }
    }

    private func stopEyeTracking() {
        eyeTrackingTimer?.invalidate()
        eyeTrackingTimer = nil
    }

    private func updateEyeTracking() {
        guard panel.isVisible, currentPetState.tracksEyes, !isCursorPollingPaused else {
            resetEyesIfNeeded()
            return
        }

        let nextOffset = Self.computeEyeOffset(
            cursor: NSEvent.mouseLocation,
            panelFrame: panel.frame
        )
        guard nextOffset != lastEyeOffset || hasSentZeroEyeOffset else {
            return
        }

        lastEyeOffset = nextOffset
        hasSentZeroEyeOffset = nextOffset == .zero
        petView.setEyeOffset(dx: nextOffset.x, dy: nextOffset.y)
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

    private func movePanelBy(dx: CGFloat, dy: CGFloat) {
        let newOrigin = CGPoint(
            x: panel.frame.origin.x + dx,
            y: panel.frame.origin.y - dy
        )

        panel.setFrameOrigin(
            clampedPanelOrigin(for: newOrigin, size: panel.frame.size)
        )
        onFrameChange?()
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
        preferredScreen: NSScreen? = nil
    ) -> NSPoint {
        let availableScreens = NSScreen.screens.map {
            DesktopPetScreen(frame: $0.frame, visibleFrame: $0.visibleFrame)
        }
        let visibleFrame = Self.targetVisibleFrame(
            proposedOrigin: proposedOrigin,
            size: size,
            cursorLocation: NSEvent.mouseLocation,
            preferredVisibleFrame: preferredScreen?.visibleFrame,
            currentVisibleFrame: panel.screen?.visibleFrame,
            screens: availableScreens
        )

        guard let visibleFrame else {
            return proposedOrigin
        }

        let clampedX = min(
            max(proposedOrigin.x, visibleFrame.minX),
            visibleFrame.maxX - size.width
        )
        let clampedY = min(
            max(proposedOrigin.y, visibleFrame.minY),
            visibleFrame.maxY - size.height
        )

        return NSPoint(x: clampedX, y: clampedY)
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

    nonisolated static func targetVisibleFrame(
        proposedOrigin: CGPoint,
        size: CGSize,
        cursorLocation: CGPoint,
        preferredVisibleFrame: CGRect? = nil,
        currentVisibleFrame: CGRect? = nil,
        screens: [DesktopPetScreen]
    ) -> CGRect? {
        if let preferredVisibleFrame {
            return preferredVisibleFrame
        }

        let proposedFrame = CGRect(origin: proposedOrigin, size: size)

        let candidates: [CGPoint] = [
            cursorLocation,
            proposedOrigin,
            proposedFrame.center
        ]

        for point in candidates {
            if let screen = screens.first(where: { $0.frame.contains(point) }) {
                return screen.visibleFrame
            }
        }

        return currentVisibleFrame ?? screens.first?.visibleFrame
    }
}

private extension CGRect {
    var center: CGPoint {
        CGPoint(x: midX, y: midY)
    }
}
