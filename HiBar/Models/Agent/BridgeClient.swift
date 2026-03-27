import Foundation

enum BridgeHelperStatus: String, Codable, Equatable {
    case disconnected
    case starting
    case connected
    case degraded
}

struct PendingPermissionRequest: Codable, Equatable {
    let id: String
    let toolName: String
    let commandPreview: String
}

struct BridgeSessionSnapshot: Codable, Equatable {
    let source: AgentSource
    let sessionID: String
    let state: AgentSessionState
    let updatedAt: Date
    let cwd: String?
    let sourcePID: Int?
    let agentPID: Int?
    let editor: String?
    let supportsFocus: Bool
}

struct BridgeStateSnapshot: Codable, Equatable {
    let sessions: [BridgeSessionSnapshot]
    let helperStatus: BridgeHelperStatus
    let pendingPermissionRequest: PendingPermissionRequest?
    let generatedAt: Date
}

struct BridgeFocusRequest: Codable, Equatable {
    let sessionID: String
}

struct BridgePermissionDecision: Codable, Equatable {
    let requestID: String
    let isAllowed: Bool
}

enum BridgeMessage: Codable, Equatable {
    case stateSnapshot(BridgeStateSnapshot)
    case focusSession(BridgeFocusRequest)
    case permissionDecision(BridgePermissionDecision)

    private enum CodingKeys: String, CodingKey {
        case kind
        case stateSnapshot
        case focusRequest
        case permissionDecision
    }

    private enum Kind: String, Codable {
        case stateSnapshot
        case focusSession
        case permissionDecision
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try container.decode(Kind.self, forKey: .kind)

        switch kind {
        case .stateSnapshot:
            self = .stateSnapshot(
                try container.decode(BridgeStateSnapshot.self, forKey: .stateSnapshot)
            )
        case .focusSession:
            self = .focusSession(
                try container.decode(BridgeFocusRequest.self, forKey: .focusRequest)
            )
        case .permissionDecision:
            self = .permissionDecision(
                try container.decode(BridgePermissionDecision.self, forKey: .permissionDecision)
            )
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)

        switch self {
        case .stateSnapshot(let snapshot):
            try container.encode(Kind.stateSnapshot, forKey: .kind)
            try container.encode(snapshot, forKey: .stateSnapshot)
        case .focusSession(let request):
            try container.encode(Kind.focusSession, forKey: .kind)
            try container.encode(request, forKey: .focusRequest)
        case .permissionDecision(let decision):
            try container.encode(Kind.permissionDecision, forKey: .kind)
            try container.encode(decision, forKey: .permissionDecision)
        }
    }
}

final class BridgeClient {
    private let statusStore: AgentStatusStore
    private let decoder = JSONDecoder()
    private let encoder = JSONEncoder()

    init(statusStore: AgentStatusStore) {
        self.statusStore = statusStore
    }

    func handle(messageData: Data) throws {
        let message = try decoder.decode(BridgeMessage.self, from: messageData)
        handle(message)
    }

    func handle(_ message: BridgeMessage) {
        switch message {
        case .stateSnapshot(let snapshot):
            statusStore.apply(snapshot: snapshot)
        case .focusSession, .permissionDecision:
            break
        }
    }

    func makeFocusCommand(for sessionID: String) throws -> Data {
        try encoder.encode(
            BridgeMessage.focusSession(BridgeFocusRequest(sessionID: sessionID))
        )
    }

    func makePermissionDecisionCommand(
        requestID: String,
        isAllowed: Bool
    ) throws -> Data {
        try encoder.encode(
            BridgeMessage.permissionDecision(
                BridgePermissionDecision(requestID: requestID, isAllowed: isAllowed)
            )
        )
    }
}
