import Foundation
import Combine

enum AgentDisplayState: String, Equatable {
    case idle
    case thinking
    case working
    case sweeping
    case attention
    case error
    case notification
    case sleeping
    case carrying
    case juggling

    init(sessionState: AgentSessionState) {
        switch sessionState {
        case .idle:
            self = .idle
        case .thinking:
            self = .thinking
        case .working:
            self = .working
        case .sweeping:
            self = .sweeping
        case .attention:
            self = .attention
        case .error:
            self = .error
        case .notification:
            self = .notification
        case .sleeping:
            self = .sleeping
        case .carrying:
            self = .carrying
        case .juggling:
            self = .juggling
        }
    }
}

struct AgentTransientDisplay: Equatable {
    let sourceDisplayName: String
    let state: AgentDisplayState
    let subtitle: String
    let dominantSessionID: String?
    let expiresAt: Date
}

final class AgentStatusStore: ObservableObject {
    @Published private(set) var sessions: [AgentSession] = []
    @Published private(set) var helperStatus: BridgeHelperStatus = .disconnected
    @Published private(set) var pendingPermissionRequests: [PendingPermissionRequest] = []
    @Published private(set) var transientDisplay: AgentTransientDisplay?

    private let nowProvider: () -> Date
    private var transientDisplayTimer: Timer?

    init(nowProvider: @escaping () -> Date = Date.init) {
        self.nowProvider = nowProvider
    }

    var pendingPermissionRequest: PendingPermissionRequest? {
        pendingPermissionRequests.first
    }

    var menuBarStatusText: String? {
        if let pendingPermissionRequest {
            return "\(pendingPermissionRequest.toolName) Approval"
        }

        if let transientDisplay = activeTransientDisplay {
            return "\(transientDisplay.sourceDisplayName) \(transientDisplay.state.displayName)"
        }

        switch helperStatus {
        case .disconnected:
            return nil
        case .starting:
            return "Bridge Starting"
        case .degraded:
            return "Bridge Degraded"
        case .connected:
            guard let dominantSession else {
                return "Bridge Ready"
            }
            return "\(dominantSession.source.displayName) \(dominantSession.state.displayName)"
        }
    }

    var agentDebugLines: [String] {
        var lines = ["Bridge: \(helperStatus.displayName)"]

        if let transientDisplay = activeTransientDisplay {
            lines.append(
                "Session: \(transientDisplay.sourceDisplayName) / \(transientDisplay.state.displayName)"
            )

            if !transientDisplay.subtitle.isEmpty {
                lines.append("Path: \(transientDisplay.subtitle)")
            }
        } else if let dominantSession {
            lines.append(
                "Session: \(dominantSession.source.displayName) / \(dominantSession.state.displayName)"
            )

            if let cwd = dominantSession.cwd, !cwd.isEmpty {
                lines.append("Path: \(cwd)")
            }

            if let editor = dominantSession.editor, !editor.isEmpty {
                lines.append("Editor: \(editor)")
            }
        }

        if let pendingPermissionRequest {
            lines.append(
                "Approval: \(pendingPermissionRequest.toolName) · \(pendingPermissionRequest.commandPreview)"
            )
        }

        return lines
    }

    var dominantSession: AgentSession? {
        sessions.max { lhs, rhs in
            let leftPriority = priority(for: lhs.state)
            let rightPriority = priority(for: rhs.state)
            if leftPriority == rightPriority {
                return lhs.updatedAt < rhs.updatedAt
            }
            return leftPriority < rightPriority
        }
    }

    var dominantDisplayState: AgentDisplayState {
        if let transientDisplay = activeTransientDisplay {
            return transientDisplay.state
        }
        guard let dominantSession else { return .idle }
        return AgentDisplayState(sessionState: dominantSession.state)
    }

    var displaySessionID: String? {
        activeTransientDisplay?.dominantSessionID ?? dominantSession?.sessionID
    }

    var displayTitle: String {
        if let transientDisplay = activeTransientDisplay {
            return "\(transientDisplay.sourceDisplayName) \(transientDisplay.state.displayName)"
        }
        guard let dominantSession else {
            return "Bridge Ready"
        }
        return "\(dominantSession.source.displayName) \(dominantSession.state.displayName)"
    }

    var displaySubtitle: String {
        if let transientDisplay = activeTransientDisplay {
            return transientDisplay.subtitle
        }
        guard let dominantSession else {
            return "Waiting for agent activity"
        }
        return dominantSession.cwd ?? dominantSession.editor ?? "Agent session active"
    }

    func apply(session: AgentSession) {
        if let existingIndex = sessions.firstIndex(where: { $0.id == session.id }) {
            sessions[existingIndex] = session
        } else {
            sessions.append(session)
        }
        sessions.sort { $0.updatedAt > $1.updatedAt }
    }

    func apply(snapshot: BridgeStateSnapshot) {
        helperStatus = snapshot.helperStatus
        pendingPermissionRequests = snapshot.pendingPermissionRequests
        let previousSessionsByID = Dictionary(uniqueKeysWithValues: sessions.map { ($0.id, $0) })
        var newestTransientDisplay: AgentTransientDisplay?

        sessions = snapshot.sessions
            .map { snapshot in
                let source = snapshot.source
                let sessionID = snapshot.sessionID
                let state = snapshot.state
                let updatedAt = snapshot.updatedAt
                let cwd = snapshot.cwd
                let sourcePID = snapshot.sourcePID
                let agentPID = snapshot.agentPID
                let editor = snapshot.editor

                let session = AgentSession(
                    source: source,
                    sessionID: sessionID,
                    state: state,
                    updatedAt: updatedAt,
                    cwd: cwd,
                    sourcePID: sourcePID,
                    agentPID: agentPID,
                    editor: editor
                )

                if let transientState = transientDisplayState(for: state) {
                    let candidate = AgentTransientDisplay(
                        sourceDisplayName: source.displayName,
                        state: transientState,
                        subtitle: cwd ?? editor ?? "Agent session active",
                        dominantSessionID: session.id,
                        expiresAt: updatedAt.addingTimeInterval(transientDuration(for: transientState))
                    )
                    if newestTransientDisplay == nil || candidate.expiresAt > newestTransientDisplay!.expiresAt {
                        newestTransientDisplay = candidate
                    }

                    return AgentSession(
                        source: source,
                        sessionID: sessionID,
                        state: .idle,
                        updatedAt: updatedAt,
                        cwd: cwd ?? previousSessionsByID[session.id]?.cwd,
                        sourcePID: sourcePID,
                        agentPID: agentPID,
                        editor: editor ?? previousSessionsByID[session.id]?.editor
                    )
                }

                return session
            }
            .sorted { $0.updatedAt > $1.updatedAt }

        if let newestTransientDisplay {
            setTransientDisplay(newestTransientDisplay)
        } else {
            expireTransientDisplayIfNeeded()
        }
    }

    func clearAll() {
        sessions.removeAll()
        pendingPermissionRequests.removeAll()
        helperStatus = .disconnected
        transientDisplayTimer?.invalidate()
        transientDisplayTimer = nil
        transientDisplay = nil
    }

    private func priority(for state: AgentSessionState) -> Int {
        switch state {
        case .error:
            return 100
        case .notification:
            return 90
        case .attention:
            return 80
        case .sweeping:
            return 75
        case .working:
            return 70
        case .juggling:
            return 65
        case .carrying:
            return 64
        case .thinking:
            return 60
        case .idle:
            return 20
        case .sleeping:
            return 10
        }
    }

    private var activeTransientDisplay: AgentTransientDisplay? {
        expireTransientDisplayIfNeeded()
        return transientDisplay
    }

    private func setTransientDisplay(_ transientDisplay: AgentTransientDisplay) {
        self.transientDisplay = transientDisplay
        transientDisplayTimer?.invalidate()

        let interval = max(0, transientDisplay.expiresAt.timeIntervalSince(nowProvider()))
        guard interval > 0 else {
            expireTransientDisplayIfNeeded()
            return
        }

        transientDisplayTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: false) { [weak self] _ in
            self?.expireTransientDisplayIfNeeded(force: true)
        }
    }

    private func expireTransientDisplayIfNeeded(force: Bool = false) {
        guard let transientDisplay else { return }
        guard force || nowProvider() >= transientDisplay.expiresAt else { return }

        transientDisplayTimer?.invalidate()
        transientDisplayTimer = nil
        self.transientDisplay = nil
    }
}

private extension BridgeHelperStatus {
    var displayName: String {
        switch self {
        case .disconnected:
            return "Disconnected"
        case .starting:
            return "Starting"
        case .connected:
            return "Connected"
        case .degraded:
            return "Degraded"
        }
    }
}

private extension AgentDisplayState {
    var displayName: String {
        switch self {
        case .idle:
            return "Idle"
        case .thinking:
            return "Thinking"
        case .working:
            return "Working"
        case .sweeping:
            return "Sweeping"
        case .attention:
            return "Attention"
        case .error:
            return "Error"
        case .notification:
            return "Notice"
        case .sleeping:
            return "Sleeping"
        case .carrying:
            return "Carrying"
        case .juggling:
            return "Juggling"
        }
    }
}

private extension AgentStatusStore {
    func transientDisplayState(for state: AgentSessionState) -> AgentDisplayState? {
        switch state {
        case .attention:
            return .attention
        case .error:
            return .error
        case .notification:
            return .notification
        case .carrying:
            return .carrying
        case .sweeping:
            return .sweeping
        case .idle, .thinking, .working, .sleeping, .juggling:
            return nil
        }
    }

    func transientDuration(for state: AgentDisplayState) -> TimeInterval {
        switch state {
        case .attention:
            return 4
        case .error:
            return 5
        case .notification:
            return 4
        case .carrying:
            return 3
        case .sweeping:
            return 2
        case .idle, .thinking, .working, .sleeping, .juggling:
            return 0
        }
    }
}
