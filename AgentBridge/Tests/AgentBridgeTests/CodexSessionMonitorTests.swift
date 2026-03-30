import XCTest
@testable import AgentBridge

final class CodexSessionMonitorTests: XCTestCase {
    func testPollReadsIncrementalLinesFromRecentRolloutFile() throws {
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: rootURL, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: rootURL) }

        let dayDirectory = rootURL
            .appendingPathComponent("2026", isDirectory: true)
            .appendingPathComponent("03", isDirectory: true)
            .appendingPathComponent("26", isDirectory: true)
        try FileManager.default.createDirectory(at: dayDirectory, withIntermediateDirectories: true)

        let fileURL = dayDirectory.appendingPathComponent(
            "rollout-2026-03-26T14-50-00-019d23d4-f1a9-7633-b9c7-758327137228.jsonl"
        )
        try (
            #"{"type":"session_meta","payload":{"cwd":"/tmp/project"}}"# + "\n" +
            #"{"type":"event_msg","payload":{"type":"task_started"}}"# + "\n"
        )
        .write(to: fileURL, atomically: true, encoding: .utf8)

        let now = Date(timeIntervalSince1970: 1_774_532_400)
        let monitor = CodexSessionMonitor(
            baseDirectory: rootURL,
            recentFileThreshold: 60 * 60 * 24
        )

        let firstPollEvents = try monitor.poll(now: now)
        XCTAssertEqual(firstPollEvents.map(\.eventKey), ["session_meta", "event_msg:task_started"])

        let fileHandle = try FileHandle(forWritingTo: fileURL)
        try fileHandle.seekToEnd()
        try fileHandle.write(contentsOf: Data(#"{"type":"response_item","payload":{"type":"function_call"}}"#.utf8))
        try fileHandle.write(contentsOf: Data("\n".utf8))
        try fileHandle.close()

        let secondPollEvents = try monitor.poll(now: now)
        XCTAssertEqual(secondPollEvents.map(\.eventKey), ["response_item:function_call"])
        XCTAssertEqual(secondPollEvents.last?.session.state, .working)
    }

    func testPollFindsRecentlyUpdatedRolloutInOlderDateDirectory() throws {
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: rootURL, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: rootURL) }

        let oldDayDirectory = rootURL
            .appendingPathComponent("2026", isDirectory: true)
            .appendingPathComponent("03", isDirectory: true)
            .appendingPathComponent("26", isDirectory: true)
        try FileManager.default.createDirectory(at: oldDayDirectory, withIntermediateDirectories: true)

        let fileURL = oldDayDirectory.appendingPathComponent(
            "rollout-2026-03-26T12-26-29-019d2864-d274-7c32-9463-0c32871048d4.jsonl"
        )
        try (
            #"{"type":"session_meta","payload":{"cwd":"/tmp/project"}}"# + "\n" +
            #"{"type":"response_item","payload":{"type":"function_call"}}"# + "\n"
        )
        .write(to: fileURL, atomically: true, encoding: .utf8)

        let now = Date(timeIntervalSince1970: 1_774_847_482) // 2026-03-30 13:11:22 +0800
        let monitor = CodexSessionMonitor(
            baseDirectory: rootURL,
            recentFileThreshold: 60 * 60 * 24 * 7
        )

        let events = try monitor.poll(now: now)

        XCTAssertEqual(events.map(\.eventKey), ["session_meta", "response_item:function_call"])
        XCTAssertEqual(events.last?.session.state, .working)
        XCTAssertEqual(events.last?.session.sessionID, "019d2864-d274-7c32-9463-0c32871048d4")
    }

    func testPollFindsRecentlyUpdatedRolloutInFifteenDayOldDirectory() throws {
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: rootURL, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: rootURL) }

        let oldDayDirectory = rootURL
            .appendingPathComponent("2026", isDirectory: true)
            .appendingPathComponent("03", isDirectory: true)
            .appendingPathComponent("15", isDirectory: true)
        try FileManager.default.createDirectory(at: oldDayDirectory, withIntermediateDirectories: true)

        let fileURL = oldDayDirectory.appendingPathComponent(
            "rollout-2026-03-15T12-26-29-019d2864-d274-7c32-9463-0c32871048d4.jsonl"
        )
        try (
            #"{"type":"session_meta","payload":{"cwd":"/tmp/project"}}"# + "\n" +
            #"{"type":"response_item","payload":{"type":"function_call"}}"# + "\n"
        )
        .write(to: fileURL, atomically: true, encoding: .utf8)

        let now = Date(timeIntervalSince1970: 1_774_847_482) // 2026-03-30 13:11:22 +0800
        let monitor = CodexSessionMonitor(
            baseDirectory: rootURL,
            recentFileThreshold: 60 * 60 * 24 * 30
        )

        let events = try monitor.poll(now: now)

        XCTAssertEqual(events.map(\.eventKey), ["session_meta", "response_item:function_call"])
        XCTAssertEqual(events.last?.session.state, .working)
        XCTAssertEqual(events.last?.session.sessionID, "019d2864-d274-7c32-9463-0c32871048d4")
    }

    func testIngestMapsJsonlEventsIntoSessionSnapshots() throws {
        let monitor = CodexSessionMonitor()
        let fileName = "rollout-2026-03-26T14-50-00-019d23d4-f1a9-7633-b9c7-758327137228.jsonl"
        let receivedAt = Date(timeIntervalSince1970: 1_710_000_100)
        let lines = [
            #"{"type":"session_meta","payload":{"cwd":"/tmp/project"}}"#,
            #"{"type":"event_msg","payload":{"type":"task_started"}}"#,
            #"{"type":"response_item","payload":{"type":"function_call"}}"#
        ]

        let events = try monitor.ingest(
            fileName: fileName,
            lines: lines,
            receivedAt: receivedAt
        )

        XCTAssertEqual(events.map(\.session.state), [.idle, .thinking, .working])
        XCTAssertEqual(events.last?.session.cwd, "/tmp/project")
        XCTAssertEqual(events.last?.session.source, .codex)
        XCTAssertEqual(
            events.last?.session.sessionID,
            "019d23d4-f1a9-7633-b9c7-758327137228"
        )
        XCTAssertEqual(events.last?.eventKey, "response_item:function_call")
        XCTAssertFalse(events.last?.session.supportsFocus ?? true)
    }

    func testIngestIgnoresUnknownOrMalformedEvents() throws {
        let monitor = CodexSessionMonitor()
        let fileName = "rollout-2026-03-26T14-50-00-019d23d4-f1a9-7633-b9c7-758327137228.jsonl"

        let events = try monitor.ingest(
            fileName: fileName,
            lines: [
                "not-json",
                #"{"type":"event_msg","payload":{"type":"unmapped_event"}}"#
            ],
            receivedAt: Date(timeIntervalSince1970: 1_710_000_200)
        )

        XCTAssertTrue(events.isEmpty)
    }

    func testCleanupStaleWorkingSessionsDecayToIdle() throws {
        let staleThreshold: TimeInterval = 300
        let monitor = CodexSessionMonitor(staleThreshold: staleThreshold)
        let fileName = "rollout-2026-03-26T14-50-00-019d23d4-f1a9-7633-b9c7-758327137228.jsonl"

        _ = try monitor.ingest(
            fileName: fileName,
            lines: [#"{"type":"event_msg","payload":{"type":"agent_message"}}"#],
            receivedAt: Date(timeIntervalSince1970: 1_710_000_000)
        )

        let cleanupEvents = monitor.cleanupStaleSessions(
            now: Date(timeIntervalSince1970: 1_710_000_301)
        )

        XCTAssertEqual(cleanupEvents.count, 1)
        XCTAssertEqual(cleanupEvents.first?.session.state, .idle)
        XCTAssertEqual(cleanupEvents.first?.eventKey, "stale-cleanup")
    }

    func testCleanupReturnsAttentionSessionsToIdleAfterOneShotDelay() throws {
        let monitor = CodexSessionMonitor(
            staleThreshold: 300,
            oneShotReturnThreshold: 4
        )
        let fileName = "rollout-2026-03-26T14-50-00-019d23d4-f1a9-7633-b9c7-758327137228.jsonl"

        _ = try monitor.ingest(
            fileName: fileName,
            lines: [#"{"type":"event_msg","payload":{"type":"task_complete"}}"#],
            receivedAt: Date(timeIntervalSince1970: 1_710_000_000)
        )

        let cleanupEvents = monitor.cleanupStaleSessions(
            now: Date(timeIntervalSince1970: 1_710_000_005)
        )

        XCTAssertEqual(cleanupEvents.count, 1)
        XCTAssertEqual(cleanupEvents.first?.session.state, .idle)
        XCTAssertEqual(cleanupEvents.first?.eventKey, "stale-cleanup")
    }
}
