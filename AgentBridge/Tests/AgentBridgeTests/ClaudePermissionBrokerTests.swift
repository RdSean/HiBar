import XCTest
@testable import AgentBridge

final class ClaudePermissionBrokerTests: XCTestCase {
    func testEnqueuePublishesPendingRequestAndResolvesAllowDecision() async throws {
        let broker = ClaudePermissionBroker()
        let request = ClaudePermissionRequest(
            toolName: "Bash",
            toolInput: ["command": "git status"],
            sessionID: "claude-session-1"
        )

        let task = Task {
            try await broker.enqueue(
                request: request,
                receivedAt: Date(timeIntervalSince1970: 1_710_000_300)
            )
        }

        try await Task.sleep(for: .milliseconds(50))

        let pending = try XCTUnwrap(broker.pendingRequests.first)
        XCTAssertEqual(pending.toolName, "Bash")
        XCTAssertEqual(pending.commandPreview, "git status")

        broker.resolve(
            decision: BridgePermissionDecision(
                requestID: pending.id,
                isAllowed: true
            )
        )

        let outcome = try await task.value

        XCTAssertTrue(outcome.isAllowed)
        XCTAssertTrue(broker.pendingRequests.isEmpty)
    }

    func testAnsweredInTerminalAutoDismissesPendingRequestAsDenied() async throws {
        let broker = ClaudePermissionBroker()
        let request = ClaudePermissionRequest(
            toolName: "Read",
            toolInput: ["file_path": "/tmp/file.txt"],
            sessionID: "claude-session-2"
        )

        let task = Task {
            try await broker.enqueue(
                request: request,
                receivedAt: Date(timeIntervalSince1970: 1_710_000_320)
            )
        }

        try await Task.sleep(for: .milliseconds(50))

        XCTAssertEqual(broker.pendingRequests.count, 1)
        broker.resolveAnsweredInTerminal(for: "claude-session-2")

        let outcome = try await task.value

        XCTAssertFalse(outcome.isAllowed)
        XCTAssertTrue(broker.pendingRequests.isEmpty)
    }
}
