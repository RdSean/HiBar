import Foundation

final class AgentBridgeServer: BridgeCommandHandling, BridgeStateStreaming, @unchecked Sendable {
    private let codexMonitor: any CodexSessionMonitoring
    private let claudeHookReceiver: any ClaudeHookReceiving
    private let claudePermissionBroker: any ClaudePermissionBrokering
    private let completionNotifier: any CompletionNotifying
    private let onFocusRequest: @Sendable (BridgeFocusRequest) -> Void
    private var sessionsByID: [String: BridgeSessionSnapshot] = [:]
    private var suppressCompletionNotificationsUntilConnectedSnapshot = false

    private(set) var isRunning = false
    private(set) var latestSnapshot: BridgeStateSnapshot?
    var onStateSnapshot: (@Sendable (BridgeStateSnapshot) -> Void)?

    init(
        codexMonitor: any CodexSessionMonitoring = CodexSessionMonitor(),
        claudeHookReceiver: any ClaudeHookReceiving = ClaudeHookReceiver(),
        claudePermissionBroker: any ClaudePermissionBrokering = ClaudePermissionBroker(),
        completionNotifier: any CompletionNotifying = SystemSonarCompletionNotifier(),
        onFocusRequest: @escaping @Sendable (BridgeFocusRequest) -> Void = { _ in }
    ) {
        self.codexMonitor = codexMonitor
        self.claudeHookReceiver = claudeHookReceiver
        self.claudePermissionBroker = claudePermissionBroker
        self.completionNotifier = completionNotifier
        self.onFocusRequest = onFocusRequest
    }

    func start() async throws {
        isRunning = true
        suppressCompletionNotificationsUntilConnectedSnapshot = true
        publishSnapshot(
            helperStatus: .starting,
            generatedAt: Date()
        )
    }

    func stop() async {
        claudePermissionBroker.denyAllPendingRequests()
        isRunning = false
    }

    func handle(_ message: BridgeMessage) async throws {
        switch message {
        case .stateSnapshot:
            break
        case .focusSession(let request):
            onFocusRequest(request)
        case .permissionDecision(let decision):
            claudePermissionBroker.resolve(decision: decision)
        }
    }

    func refreshState(now: Date) throws {
        do {
            let events = try codexMonitor.poll(now: now)
                + claudeHookReceiver.poll(now: now)
                + codexMonitor.cleanupStaleSessions(now: now)
                + claudeHookReceiver.cleanupStaleSessions(now: now)
            var lastCompletionEvent: CodexMonitorEvent?
            for event in events {
                let existingSession = sessionsByID[sessionKey(for: event.session)]
                if !suppressCompletionNotificationsUntilConnectedSnapshot,
                   shouldNotifyCompletion(for: event, previousSession: existingSession) {
                    lastCompletionEvent = event
                }
                autoDismissPermissionIfNeeded(for: event)
                sessionsByID[sessionKey(for: event.session)] = event.session
            }

            if let lastCompletionEvent {
                fputs(
                    "[AgentBridge] Playing completion sound for \(lastCompletionEvent.session.source.rawValue) session=\(lastCompletionEvent.session.sessionID) event=\(lastCompletionEvent.eventKey)\n",
                    stderr
                )
                completionNotifier.notifyCompletion(for: lastCompletionEvent)
            }

            publishSnapshot(
                helperStatus: .connected,
                generatedAt: now
            )
            suppressCompletionNotificationsUntilConnectedSnapshot = false
        } catch {
            publishSnapshot(
                helperStatus: .degraded,
                generatedAt: now
            )
            throw error
        }
    }

    private func publishSnapshot(
        helperStatus: BridgeHelperStatus,
        generatedAt: Date
    ) {
        let snapshot = BridgeStateSnapshot(
            sessions: sessionsByID.values.sorted { lhs, rhs in
                if lhs.updatedAt == rhs.updatedAt {
                    return lhs.sessionID < rhs.sessionID
                }
                return lhs.updatedAt > rhs.updatedAt
            },
            helperStatus: helperStatus,
            pendingPermissionRequests: claudePermissionBroker.pendingRequests,
            generatedAt: generatedAt
        )
        latestSnapshot = snapshot
        onStateSnapshot?(snapshot)
    }

    private func sessionKey(for session: BridgeSessionSnapshot) -> String {
        "\(session.source.rawValue):\(session.sessionID)"
    }

    private func shouldNotifyCompletion(
        for event: CodexMonitorEvent,
        previousSession: BridgeSessionSnapshot?
    ) -> Bool {
        guard event.session.state == .attention else {
            return false
        }

        guard previousSession?.state != .attention else {
            return false
        }

        switch (event.session.source, event.eventKey) {
        case (.codex, "event_msg:task_complete"):
            return true
        case (.claude, "Stop"):
            return true
        default:
            return false
        }
    }

    private func autoDismissPermissionIfNeeded(for event: CodexMonitorEvent) {
        guard event.session.source == .claude else {
            return
        }

        switch event.eventKey {
        case "PostToolUse", "PostToolUseFailure", "Stop":
            claudePermissionBroker.resolveAnsweredInTerminal(for: event.session.sessionID)
        default:
            break
        }
    }
}
