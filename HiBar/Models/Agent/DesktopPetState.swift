import AppKit

enum DesktopPetSize: String, CaseIterable, Equatable {
    case s = "S"
    case m = "M"
    case l = "L"

    static let defaultValue: DesktopPetSize = .s

    init(storedValue: String?) {
        self = DesktopPetSize(rawValue: storedValue ?? "") ?? .defaultValue
    }

    var nsSize: NSSize {
        switch self {
        case .s:
            return NSSize(width: 200, height: 200)
        case .m:
            return NSSize(width: 280, height: 280)
        case .l:
            return NSSize(width: 360, height: 360)
        }
    }
}

enum DesktopPetDisplayState: String, Equatable {
    case idle
    case thinking
    case working
    case sweeping
    case juggling
    case carrying
    case attention
    case notification
    case error
    case sleeping
}

struct DesktopPetState: Equatable {
    let state: DesktopPetDisplayState
    let svgName: String
    let title: String
    let subtitle: String
    let dominantSessionID: String?
    let tracksEyes: Bool

    init(
        statusStore: AgentStatusStore,
        idleSVGOverride: String? = nil
    ) {
        if let pendingPermissionRequest = statusStore.pendingPermissionRequest {
            state = .notification
            svgName = "clawd-notification.svg"
            title = "\(pendingPermissionRequest.toolName) Approval"
            subtitle = pendingPermissionRequest.commandPreview
            dominantSessionID = statusStore.displaySessionID
            tracksEyes = false
            return
        }

        if let transientDisplay = statusStore.transientDisplay {
            state = DesktopPetDisplayState(transientDisplay.state)
            svgName = DesktopPetState.resolveSVG(
                for: state,
                sessions: statusStore.sessions
            )
            title = statusStore.displayTitle
            subtitle = statusStore.displaySubtitle
            dominantSessionID = statusStore.displaySessionID
            tracksEyes = false
            return
        }

        if let session = statusStore.dominantSession {
            state = DesktopPetDisplayState(session.state)
            if state == .idle, let idleSVGOverride {
                svgName = idleSVGOverride
            } else {
                svgName = DesktopPetState.resolveSVG(
                    for: state,
                    sessions: statusStore.sessions
                )
            }
            title = "\(session.source.displayName) \(session.state.displayName)"
            subtitle = session.cwd ?? session.editor ?? "Agent session active"
            dominantSessionID = session.sessionID
            tracksEyes = svgName == "clawd-idle-follow.svg"
            return
        }

        switch statusStore.helperStatus {
        case .disconnected:
            state = .sleeping
            svgName = "clawd-sleeping.svg"
            title = "Pet Sleeping"
            subtitle = "Launch HiBar to wake it up"
            dominantSessionID = nil
            tracksEyes = false
        case .degraded:
            state = .error
            svgName = "clawd-error.svg"
            title = "Bridge Degraded"
            subtitle = "Check helper status"
            dominantSessionID = nil
            tracksEyes = false
        case .starting, .connected:
            state = .idle
            svgName = idleSVGOverride ?? "clawd-idle-follow.svg"
            title = "Bridge Ready"
            subtitle = "Waiting for agent activity"
            dominantSessionID = nil
            tracksEyes = svgName == "clawd-idle-follow.svg"
        }
    }

    static func resolveSVG(
        for state: DesktopPetDisplayState,
        sessions: [AgentSession]
    ) -> String {
        switch state {
        case .idle:
            return "clawd-idle-follow.svg"
        case .thinking:
            return "clawd-working-thinking.svg"
        case .working:
            return resolveWorkingSVG(sessions: sessions)
        case .sweeping:
            return "clawd-working-sweeping.svg"
        case .juggling:
            return resolveJugglingSVG(sessions: sessions)
        case .carrying:
            return "clawd-working-carrying.svg"
        case .attention:
            return "clawd-happy.svg"
        case .notification:
            return "clawd-notification.svg"
        case .error:
            return "clawd-error.svg"
        case .sleeping:
            return "clawd-sleeping.svg"
        }
    }

    private static func resolveWorkingSVG(sessions: [AgentSession]) -> String {
        let activeWorkingCount = sessions.reduce(into: 0) { partialResult, session in
            switch session.state {
            case .working, .thinking, .juggling:
                partialResult += 1
            case .idle, .sweeping, .attention, .error, .notification, .sleeping, .carrying:
                break
            }
        }

        if activeWorkingCount >= 3 {
            return "clawd-working-building.svg"
        }

        if activeWorkingCount >= 2 {
            return "clawd-working-juggling.svg"
        }

        return "clawd-working-typing.svg"
    }

    private static func resolveJugglingSVG(sessions: [AgentSession]) -> String {
        let jugglingCount = sessions.reduce(into: 0) { partialResult, session in
            if session.state == .juggling {
                partialResult += 1
            }
        }

        if jugglingCount >= 2 {
            return "clawd-working-conducting.svg"
        }

        return "clawd-working-juggling.svg"
    }
}

private extension DesktopPetDisplayState {
    init(_ displayState: AgentDisplayState) {
        switch displayState {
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

    init(_ sessionState: AgentSessionState) {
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
