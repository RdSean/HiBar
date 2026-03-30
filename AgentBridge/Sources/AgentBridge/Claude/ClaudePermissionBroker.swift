import Foundation

struct ClaudePermissionRequest: Equatable {
    let toolName: String
    let toolInput: [String: String]
    let sessionID: String
}

struct ClaudePermissionDecisionOutcome: Equatable {
    let isAllowed: Bool
}

protocol ClaudePermissionBrokering: AnyObject {
    var pendingRequests: [PendingPermissionRequest] { get }

    func enqueue(
        request: ClaudePermissionRequest,
        receivedAt: Date
    ) async throws -> ClaudePermissionDecisionOutcome

    func resolve(decision: BridgePermissionDecision)
    func resolveAnsweredInTerminal(for sessionID: String)
    func denyAllPendingRequests()
}

final class ClaudePermissionBroker: ClaudePermissionBrokering, @unchecked Sendable {
    private struct PendingContext {
        let request: PendingPermissionRequest
        let sessionID: String
        let continuation: CheckedContinuation<ClaudePermissionDecisionOutcome, Error>
    }

    private let lock = NSLock()
    private var pendingOrder: [String] = []
    private var pendingContextsByID: [String: PendingContext] = [:]

    var pendingRequests: [PendingPermissionRequest] {
        lock.lock()
        defer { lock.unlock() }
        return pendingOrder.compactMap { pendingContextsByID[$0]?.request }
    }

    func enqueue(
        request: ClaudePermissionRequest,
        receivedAt: Date
    ) async throws -> ClaudePermissionDecisionOutcome {
        let requestID = UUID().uuidString
        let pendingRequest = PendingPermissionRequest(
            id: requestID,
            toolName: request.toolName,
            commandPreview: Self.commandPreview(
                toolName: request.toolName,
                toolInput: request.toolInput
            )
        )

        return try await withCheckedThrowingContinuation { continuation in
            lock.lock()
            pendingOrder.append(requestID)
            pendingContextsByID[requestID] = PendingContext(
                request: pendingRequest,
                sessionID: request.sessionID,
                continuation: continuation
            )
            lock.unlock()
        }
    }

    func resolve(decision: BridgePermissionDecision) {
        let context = removeContext(forRequestID: decision.requestID)
        context?.continuation.resume(
            returning: ClaudePermissionDecisionOutcome(isAllowed: decision.isAllowed)
        )
    }

    func resolveAnsweredInTerminal(for sessionID: String) {
        let contexts = removeContexts(forSessionID: sessionID)
        for context in contexts {
            context.continuation.resume(
                returning: ClaudePermissionDecisionOutcome(isAllowed: false)
            )
        }
    }

    func denyAllPendingRequests() {
        let contexts = removeAllContexts()
        for context in contexts {
            context.continuation.resume(
                returning: ClaudePermissionDecisionOutcome(isAllowed: false)
            )
        }
    }

    deinit {
        denyAllPendingRequests()
    }

    private func removeContext(forRequestID requestID: String) -> PendingContext? {
        lock.lock()
        defer { lock.unlock() }

        pendingOrder.removeAll { $0 == requestID }
        return pendingContextsByID.removeValue(forKey: requestID)
    }

    private func removeContexts(forSessionID sessionID: String) -> [PendingContext] {
        lock.lock()
        defer { lock.unlock() }

        let matchingIDs = pendingContextsByID.compactMap { key, context in
            context.sessionID == sessionID ? key : nil
        }
        pendingOrder.removeAll { matchingIDs.contains($0) }
        return matchingIDs.compactMap { pendingContextsByID.removeValue(forKey: $0) }
    }

    private func removeAllContexts() -> [PendingContext] {
        lock.lock()
        defer { lock.unlock() }

        let contexts = pendingOrder.compactMap { pendingContextsByID[$0] }
        pendingOrder.removeAll(keepingCapacity: false)
        pendingContextsByID.removeAll(keepingCapacity: false)
        return contexts
    }

    private static func commandPreview(
        toolName: String,
        toolInput: [String: String]
    ) -> String {
        let rawValue: String

        switch toolName {
        case "Bash":
            rawValue = toolInput["command"] ?? ""
        case "Edit", "Write", "Read":
            rawValue = toolInput["file_path"] ?? ""
        case "Glob", "Grep":
            rawValue = toolInput["pattern"] ?? ""
        default:
            rawValue = toolInput.values.first ?? ""
        }

        let fallback = rawValue.isEmpty ? "{}" : rawValue
        return truncated(fallback, maxLength: 120)
    }

    private static func truncated(_ value: String, maxLength: Int) -> String {
        guard value.count > maxLength else {
            return value
        }

        let endIndex = value.index(value.startIndex, offsetBy: maxLength - 1)
        return String(value[..<endIndex]) + "…"
    }
}
