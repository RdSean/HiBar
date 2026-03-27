import Foundation

struct CodexEventMapper {
    func state(forType type: String, subtype: String?) -> BridgeSessionState? {
        switch (type, subtype) {
        case ("session_meta", _):
            return .idle
        case ("event_msg", "task_started"), ("event_msg", "user_message"):
            return .thinking
        case ("event_msg", "agent_message"),
             ("response_item", "function_call"),
             ("response_item", "custom_tool_call"),
             ("response_item", "web_search_call"):
            return .working
        case ("event_msg", "task_complete"):
            return .attention
        case ("event_msg", "turn_aborted"):
            return .idle
        case ("event_msg", "context_compacted"):
            return .juggling
        default:
            return nil
        }
    }
}
