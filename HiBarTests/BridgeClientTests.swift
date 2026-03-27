import XCTest
@testable import HiBar

final class BridgeClientTests: XCTestCase {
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
        XCTAssertEqual(store.sessions.map(\.sessionID), ["session-1"])
        XCTAssertEqual(store.dominantDisplayState, .working)
    }

    func testBridgeClientEncodesFocusCommand() throws {
        let client = BridgeClient(statusStore: AgentStatusStore())

        let data = try client.makeFocusCommand(for: "session-99")
        let decoded = try JSONDecoder().decode(BridgeMessage.self, from: data)

        XCTAssertEqual(
            decoded,
            .focusSession(BridgeFocusRequest(sessionID: "session-99"))
        )
    }

    func testBridgeClientEncodesPermissionDecision() throws {
        let client = BridgeClient(statusStore: AgentStatusStore())

        let data = try client.makePermissionDecisionCommand(
            requestID: "perm-2",
            isAllowed: true
        )
        let decoded = try JSONDecoder().decode(BridgeMessage.self, from: data)

        XCTAssertEqual(
            decoded,
            .permissionDecision(
                BridgePermissionDecision(requestID: "perm-2", isAllowed: true)
            )
        )
    }
}
