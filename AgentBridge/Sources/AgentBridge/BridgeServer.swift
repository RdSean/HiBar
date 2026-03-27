import Foundation

final class AgentBridgeServer: BridgeCommandHandling, BridgeStateStreaming {
    private let codexMonitor: any CodexSessionMonitoring
    private let claudeHookReceiver: any ClaudeHookReceiving
    private let completionNotifier: any CompletionNotifying
    private let onFocusRequest: @Sendable (BridgeFocusRequest) -> Void
    private let onPermissionDecision: @Sendable (BridgePermissionDecision) -> Void
    private var sessionsByID: [String: BridgeSessionSnapshot] = [:]

    private(set) var isRunning = false
    private(set) var latestSnapshot: BridgeStateSnapshot?
    var onStateSnapshot: (@Sendable (BridgeStateSnapshot) -> Void)?

    init(
        codexMonitor: any CodexSessionMonitoring = CodexSessionMonitor(),
        claudeHookReceiver: any ClaudeHookReceiving = ClaudeHookReceiver(),
        completionNotifier: any CompletionNotifying = SystemSonarCompletionNotifier(),
        onFocusRequest: @escaping @Sendable (BridgeFocusRequest) -> Void = { _ in },
        onPermissionDecision: @escaping @Sendable (BridgePermissionDecision) -> Void = { _ in }
    ) {
        self.codexMonitor = codexMonitor
        self.claudeHookReceiver = claudeHookReceiver
        self.completionNotifier = completionNotifier
        self.onFocusRequest = onFocusRequest
        self.onPermissionDecision = onPermissionDecision
    }

    func start() async throws {
        isRunning = true
        publishSnapshot(
            helperStatus: .starting,
            generatedAt: Date()
        )
    }

    func stop() async {
        isRunning = false
    }

    func handle(_ message: BridgeMessage) async throws {
        switch message {
        case .stateSnapshot:
            break
        case .focusSession(let request):
            onFocusRequest(request)
        case .permissionDecision(let decision):
            onPermissionDecision(decision)
        }
    }

    func refreshState(now: Date) throws {
        do {
            let events = try codexMonitor.poll(now: now)
                + claudeHookReceiver.poll(now: now)
                + codexMonitor.cleanupStaleSessions(now: now)
                + claudeHookReceiver.cleanupStaleSessions(now: now)
            for event in events {
                let existingSession = sessionsByID[sessionKey(for: event.session)]
                if shouldNotifyCompletion(for: event, previousSession: existingSession) {
                    completionNotifier.notifyCompletion(for: event)
                }
                sessionsByID[sessionKey(for: event.session)] = event.session
            }

            publishSnapshot(
                helperStatus: .connected,
                generatedAt: now
            )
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
            pendingPermissionRequest: nil,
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
}
