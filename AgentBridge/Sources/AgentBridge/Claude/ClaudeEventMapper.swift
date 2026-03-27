import Foundation

struct ClaudeEventMapper {
    func state(for eventName: String) -> BridgeSessionState? {
        switch eventName {
        case "SessionStart":
            return .idle
        case "SessionEnd":
            return .sleeping
        case "UserPromptSubmit":
            return .thinking
        case "PreToolUse", "PostToolUse", "SubagentStop":
            return .working
        case "PreCompact":
            return .sweeping
        case "PostToolUseFailure", "StopFailure":
            return .error
        case "Stop", "PostCompact":
            return .attention
        case "SubagentStart":
            return .juggling
        case "Notification", "Elicitation":
            return .notification
        case "WorktreeCreate":
            return .carrying
        default:
            return nil
        }
    }
}
