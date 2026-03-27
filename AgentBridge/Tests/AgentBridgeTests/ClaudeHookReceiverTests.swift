import XCTest
@testable import AgentBridge

final class ClaudeHookReceiverTests: XCTestCase {
    func testRecordHookPersistsEventAndPollMapsToClaudeSnapshot() throws {
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: rootURL, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: rootURL) }

        let receiver = ClaudeHookReceiver(inboxFileURL: rootURL.appendingPathComponent("claude.jsonl"))
        try receiver.recordHook(
            eventName: "PreToolUse",
            stdinData: Data(#"{"session_id":"claude-session-1","cwd":"/tmp/claude-project"}"#.utf8),
            receivedAt: Date(timeIntervalSince1970: 1_710_000_000)
        )

        let events = try receiver.poll(now: Date(timeIntervalSince1970: 1_710_000_001))

        XCTAssertEqual(events.count, 1)
        XCTAssertEqual(events.first?.session.source, .claude)
        XCTAssertEqual(events.first?.session.sessionID, "claude-session-1")
        XCTAssertEqual(events.first?.session.state, .working)
        XCTAssertEqual(events.first?.session.cwd, "/tmp/claude-project")
        XCTAssertEqual(events.first?.eventKey, "PreToolUse")
    }

    func testRecordHookMapsPreCompactToSweepingSnapshot() throws {
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: rootURL, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: rootURL) }

        let receiver = ClaudeHookReceiver(inboxFileURL: rootURL.appendingPathComponent("claude.jsonl"))
        try receiver.recordHook(
            eventName: "PreCompact",
            stdinData: Data(#"{"session_id":"claude-session-sweep","cwd":"/tmp/claude-project"}"#.utf8),
            receivedAt: Date(timeIntervalSince1970: 1_710_000_010)
        )

        let events = try receiver.poll(now: Date(timeIntervalSince1970: 1_710_000_011))

        XCTAssertEqual(events.count, 1)
        XCTAssertEqual(events.first?.session.state, .sweeping)
        XCTAssertEqual(events.first?.eventKey, "PreCompact")
    }

    func testRecordHookMapsStopFailureToErrorSnapshot() throws {
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: rootURL, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: rootURL) }

        let receiver = ClaudeHookReceiver(inboxFileURL: rootURL.appendingPathComponent("claude.jsonl"))
        try receiver.recordHook(
            eventName: "StopFailure",
            stdinData: Data(#"{"session_id":"claude-session-error","cwd":"/tmp/claude-project"}"#.utf8),
            receivedAt: Date(timeIntervalSince1970: 1_710_000_020)
        )

        let events = try receiver.poll(now: Date(timeIntervalSince1970: 1_710_000_021))

        XCTAssertEqual(events.count, 1)
        XCTAssertEqual(events.first?.session.state, .error)
        XCTAssertEqual(events.first?.eventKey, "StopFailure")
    }

    func testCleanupStaleClaudeWorkingSessionsDecayToIdle() throws {
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: rootURL, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: rootURL) }

        let receiver = ClaudeHookReceiver(
            inboxFileURL: rootURL.appendingPathComponent("claude.jsonl"),
            staleThreshold: 60
        )
        try receiver.recordHook(
            eventName: "PreToolUse",
            stdinData: Data(#"{"session_id":"claude-session-2","cwd":"/tmp/claude-project"}"#.utf8),
            receivedAt: Date(timeIntervalSince1970: 1_710_000_000)
        )
        _ = try receiver.poll(now: Date(timeIntervalSince1970: 1_710_000_000))

        let cleanupEvents = receiver.cleanupStaleSessions(
            now: Date(timeIntervalSince1970: 1_710_000_061)
        )

        XCTAssertEqual(cleanupEvents.count, 1)
        XCTAssertEqual(cleanupEvents.first?.session.source, .claude)
        XCTAssertEqual(cleanupEvents.first?.session.state, .idle)
        XCTAssertEqual(cleanupEvents.first?.eventKey, "stale-cleanup")
    }

    func testCleanupReturnsClaudeAttentionSessionsToIdleAfterOneShotDelay() throws {
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: rootURL, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: rootURL) }

        let receiver = ClaudeHookReceiver(
            inboxFileURL: rootURL.appendingPathComponent("claude.jsonl"),
            staleThreshold: 60,
            oneShotReturnThreshold: 4
        )
        try receiver.recordHook(
            eventName: "Stop",
            stdinData: Data(#"{"session_id":"claude-session-3","cwd":"/tmp/claude-project"}"#.utf8),
            receivedAt: Date(timeIntervalSince1970: 1_710_000_000)
        )
        _ = try receiver.poll(now: Date(timeIntervalSince1970: 1_710_000_000))

        let cleanupEvents = receiver.cleanupStaleSessions(
            now: Date(timeIntervalSince1970: 1_710_000_005)
        )

        XCTAssertEqual(cleanupEvents.count, 1)
        XCTAssertEqual(cleanupEvents.first?.session.source, .claude)
        XCTAssertEqual(cleanupEvents.first?.session.state, .idle)
        XCTAssertEqual(cleanupEvents.first?.eventKey, "stale-cleanup")
    }
}
