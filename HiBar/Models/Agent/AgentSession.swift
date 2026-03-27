import Foundation

enum AgentSource: String, Codable, CaseIterable {
    case claude
    case codex
    case copilot

    var displayName: String {
        switch self {
        case .claude:
            return "Claude"
        case .codex:
            return "Codex"
        case .copilot:
            return "Copilot"
        }
    }
}

enum AgentSessionState: String, Codable, CaseIterable {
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

struct AgentSession: Identifiable, Codable, Equatable {
    let source: AgentSource
    let sessionID: String
    var state: AgentSessionState
    var updatedAt: Date
    var cwd: String?
    var sourcePID: Int?
    var agentPID: Int?
    var editor: String?

    var id: String {
        "\(source.rawValue):\(sessionID)"
    }

    var supportsFocus: Bool {
        sourcePID != nil || agentPID != nil
    }
}
