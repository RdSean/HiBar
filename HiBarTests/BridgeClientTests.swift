import XCTest
@testable import HiBar

final class BridgeClientTests: XCTestCase {
    private struct MessageFramer {
        func decode(_ data: Data) throws -> BridgeMessage {
            var frame = data
            if frame.last == 0x0A {
                frame.removeLast()
            }
            return try JSONDecoder().decode(BridgeMessage.self, from: frame)
        }
    }

    func testBridgeClientAppliesStateSnapshotToStatusStore() throws {
        let store = AgentStatusStore()
        let client = BridgeClient(statusStore: store)
        let message = BridgeMessage.stateSnapshot(
            BridgeStateSnapshot(
                sessions: [
                    BridgeSessionSnapshot(
                        source: .claude,
                        sessionID: "session-1",
                        state: .working,
                        updatedAt: Date(timeIntervalSince1970: 500),
                        cwd: "/tmp/project",
                        sourcePID: 42,
                        agentPID: 84,
                        editor: "Cursor",
                        supportsFocus: true
                    )
                ],
                helperStatus: .connected,
                pendingPermissionRequest: PendingPermissionRequest(
                    id: "perm-1",
                    toolName: "Bash",
                    commandPreview: "git status"
                ),
                generatedAt: Date(timeIntervalSince1970: 600)
            )
        )

        let data = try JSONEncoder().encode(message)
        try client.handle(messageData: data)

        XCTAssertEqual(store.helperStatus, .connected)
        XCTAssertEqual(store.pendingPermissionRequest?.id, "perm-1")
        XCTAssertEqual(store.pendingPermissionRequests.map(\.id), ["perm-1"])
        XCTAssertEqual(store.sessions.map(\.sessionID), ["session-1"])
        XCTAssertEqual(store.dominantDisplayState, .working)
    }

    func testBridgeClientEncodesFocusCommand() throws {
        let client = BridgeClient(statusStore: AgentStatusStore())
        let framer = MessageFramer()

        let data = try client.makeFocusCommand(for: "session-99")
        XCTAssertEqual(data.last, 0x0A)
        let decoded = try framer.decode(data)

        XCTAssertEqual(
            decoded,
            .focusSession(BridgeFocusRequest(sessionID: "session-99"))
        )
    }

    func testBridgeClientEncodesPermissionDecision() throws {
        let client = BridgeClient(statusStore: AgentStatusStore())
        let framer = MessageFramer()

        let data = try client.makePermissionDecisionCommand(
            requestID: "perm-2",
            isAllowed: true
        )
        XCTAssertEqual(data.last, 0x0A)
        let decoded = try framer.decode(data)

        XCTAssertEqual(
            decoded,
            .permissionDecision(
                BridgePermissionDecision(requestID: "perm-2", isAllowed: true)
            )
        )
    }
}
