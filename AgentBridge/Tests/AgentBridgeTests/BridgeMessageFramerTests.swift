import XCTest
@testable import AgentBridge

final class BridgeMessageFramerTests: XCTestCase {
    func testEncodeAppendsNewlineDelimitedFrame() throws {
        let framer = BridgeMessageFramer()
        let message = BridgeMessage.focusSession(
            BridgeFocusRequest(sessionID: "session-42")
        )

        let encoded = try framer.encode(message)

        XCTAssertEqual(encoded.last, 0x0A)
        let decoded = try framer.decode(encoded)
        XCTAssertEqual(decoded, message)
    }

    func testDecodeAcceptsFrameWithoutTrailingNewline() throws {
        let framer = BridgeMessageFramer()
        let raw = try JSONEncoder().encode(
            BridgeMessage.permissionDecision(
                BridgePermissionDecision(requestID: "perm-7", isAllowed: false)
            )
        )

        let decoded: BridgeMessage = try framer.decode(raw)

        XCTAssertEqual(
            decoded,
            .permissionDecision(
                BridgePermissionDecision(requestID: "perm-7", isAllowed: false)
            )
        )
    }
}
