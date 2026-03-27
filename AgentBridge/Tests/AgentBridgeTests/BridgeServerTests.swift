import XCTest
@testable import AgentBridge

final class BridgeServerTests: XCTestCase {
    func testRefreshStatePublishesConnectedSnapshotFromCodexEvents() throws {
        let session = BridgeSessionSnapshot(
            source: .codex,
            sessionID: "codex-session-1",
            state: .working,
            updatedAt: Date(timeIntervalSince1970: 1_710_000_100),
            cwd: "/tmp/project",
            sourcePID: nil,
            agentPID: nil,
            editor: nil,
            supportsFocus: false
        )
        let monitor = MockCodexSessionMonitor(
            pollEvents: [
                CodexMonitorEvent(
                    session: session,
                    eventKey: "response_item:function_call"
                )
            ]
        )
        let server = AgentBridgeServer(
            codexMonitor: monitor,
            claudeHookReceiver: MockClaudeHookReceiver()
        )
        let recorder = SnapshotRecorder()
        server.onStateSnapshot = { snapshot in
            recorder.record(snapshot)
        }

        try server.refreshState(now: Date(timeIntervalSince1970: 1_710_000_101))

        XCTAssertEqual(server.latestSnapshot?.helperStatus, .connected)
        XCTAssertEqual(server.latestSnapshot?.sessions, [session])
        XCTAssertEqual(recorder.snapshots.last?.sessions, [session])
        XCTAssertEqual(recorder.snapshots.last?.helperStatus, .connected)
    }

    func testRefreshStatePublishesConnectedSnapshotFromClaudeEvents() throws {
        let session = BridgeSessionSnapshot(
            source: .claude,
            sessionID: "claude-session-1",
            state: .thinking,
            updatedAt: Date(timeIntervalSince1970: 1_710_000_150),
            cwd: "/tmp/claude-project",
            sourcePID: nil,
            agentPID: nil,
            editor: nil,
            supportsFocus: false
        )
        let server = AgentBridgeServer(
            codexMonitor: MockCodexSessionMonitor(),
            claudeHookReceiver: MockClaudeHookReceiver(
                pollEvents: [
                    CodexMonitorEvent(
                        session: session,
                        eventKey: "UserPromptSubmit"
                    )
                ]
            )
        )

        try server.refreshState(now: Date(timeIntervalSince1970: 1_710_000_151))

        XCTAssertEqual(server.latestSnapshot?.helperStatus, .connected)
        XCTAssertEqual(server.latestSnapshot?.sessions, [session])
    }

    func testRefreshStatePlaysCompletionSoundForCodexTaskComplete() throws {
        let session = BridgeSessionSnapshot(
            source: .codex,
            sessionID: "codex-session-1",
            state: .attention,
            updatedAt: Date(timeIntervalSince1970: 1_710_000_160),
            cwd: "/tmp/project",
            sourcePID: nil,
            agentPID: nil,
            editor: nil,
            supportsFocus: false
        )
        let notifier = MockCompletionNotifier()
        let server = AgentBridgeServer(
            codexMonitor: MockCodexSessionMonitor(
                pollEvents: [
                    CodexMonitorEvent(
                        session: session,
                        eventKey: "event_msg:task_complete"
                    )
                ]
            ),
            claudeHookReceiver: MockClaudeHookReceiver(),
            completionNotifier: notifier
        )

        try server.refreshState(now: Date(timeIntervalSince1970: 1_710_000_161))

        XCTAssertEqual(notifier.completedEventKeys, ["event_msg:task_complete"])
    }

    func testRefreshStatePlaysCompletionSoundForClaudeStop() throws {
        let session = BridgeSessionSnapshot(
            source: .claude,
            sessionID: "claude-session-1",
            state: .attention,
            updatedAt: Date(timeIntervalSince1970: 1_710_000_170),
            cwd: "/tmp/project",
            sourcePID: nil,
            agentPID: nil,
            editor: nil,
            supportsFocus: false
        )
        let notifier = MockCompletionNotifier()
        let server = AgentBridgeServer(
            codexMonitor: MockCodexSessionMonitor(),
            claudeHookReceiver: MockClaudeHookReceiver(
                pollEvents: [
                    CodexMonitorEvent(
                        session: session,
                        eventKey: "Stop"
                    )
                ]
            ),
            completionNotifier: notifier
        )

        try server.refreshState(now: Date(timeIntervalSince1970: 1_710_000_171))

        XCTAssertEqual(notifier.completedEventKeys, ["Stop"])
    }

    func testRefreshStateDoesNotPlayCompletionSoundForStaleCleanup() throws {
        let session = BridgeSessionSnapshot(
            source: .codex,
            sessionID: "codex-session-1",
            state: .attention,
            updatedAt: Date(timeIntervalSince1970: 1_710_000_180),
            cwd: "/tmp/project",
            sourcePID: nil,
            agentPID: nil,
            editor: nil,
            supportsFocus: false
        )
        let notifier = MockCompletionNotifier()
        let server = AgentBridgeServer(
            codexMonitor: MockCodexSessionMonitor(
                cleanupEvents: [
                    CodexMonitorEvent(
                        session: session,
                        eventKey: "stale-cleanup"
                    )
                ]
            ),
            claudeHookReceiver: MockClaudeHookReceiver(),
            completionNotifier: notifier
        )

        try server.refreshState(now: Date(timeIntervalSince1970: 1_710_000_181))

        XCTAssertTrue(notifier.completedEventKeys.isEmpty)
    }

    func testRefreshStatePublishesDegradedSnapshotWhenPollingFails() {
        let server = AgentBridgeServer(
            codexMonitor: MockCodexSessionMonitor(
                pollError: MockCodexSessionMonitorError.pollFailed
            )
        )

        XCTAssertThrowsError(
            try server.refreshState(now: Date(timeIntervalSince1970: 1_710_000_200))
        )
        XCTAssertEqual(server.latestSnapshot?.helperStatus, .degraded)
        XCTAssertEqual(server.latestSnapshot?.sessions, [])
    }

    func testServerStartsAndStops() async throws {
        let server = AgentBridgeServer()

        XCTAssertFalse(server.isRunning)

        try await server.start()
        XCTAssertTrue(server.isRunning)

        await server.stop()
        XCTAssertFalse(server.isRunning)
    }

    func testHandleFocusSessionForwardsRequestToFocusHandler() async throws {
        let recorder = CommandRecorder()
        let server = AgentBridgeServer(
            onFocusRequest: { request in
                recorder.recordFocus(request)
            }
        )

        try await server.handle(
            .focusSession(BridgeFocusRequest(sessionID: "session-42"))
        )

        XCTAssertEqual(
            recorder.focusRequests,
            [BridgeFocusRequest(sessionID: "session-42")]
        )
    }

    func testHandlePermissionDecisionForwardsDecisionToPermissionHandler() async throws {
        let recorder = CommandRecorder()
        let server = AgentBridgeServer(
            onPermissionDecision: { decision in
                recorder.recordDecision(decision)
            }
        )

        try await server.handle(
            .permissionDecision(
                BridgePermissionDecision(requestID: "perm-5", isAllowed: true)
            )
        )

        XCTAssertEqual(
            recorder.permissionDecisions,
            [BridgePermissionDecision(requestID: "perm-5", isAllowed: true)]
        )
    }

    func testStateSnapshotRoundTripsThroughJSON() throws {
        let snapshot = BridgeStateSnapshot(
            sessions: [
                BridgeSessionSnapshot(
                    source: .claude,
                    sessionID: "session-1",
                    state: .working,
                    updatedAt: Date(timeIntervalSince1970: 1_710_000_000),
                    cwd: "/tmp/project",
                    sourcePID: 123,
                    agentPID: 456,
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
            generatedAt: Date(timeIntervalSince1970: 1_710_000_005)
        )

        let encoded = try JSONEncoder().encode(
            BridgeMessage.stateSnapshot(snapshot)
        )
        let decoded = try JSONDecoder().decode(BridgeMessage.self, from: encoded)

        XCTAssertEqual(decoded, .stateSnapshot(snapshot))
    }
}

private enum MockCodexSessionMonitorError: Error {
    case pollFailed
}

private final class SnapshotRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private(set) var snapshots: [BridgeStateSnapshot] = []

    func record(_ snapshot: BridgeStateSnapshot) {
        lock.lock()
        snapshots.append(snapshot)
        lock.unlock()
    }
}

private final class CommandRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private(set) var focusRequests: [BridgeFocusRequest] = []
    private(set) var permissionDecisions: [BridgePermissionDecision] = []

    func recordFocus(_ request: BridgeFocusRequest) {
        lock.lock()
        focusRequests.append(request)
        lock.unlock()
    }

    func recordDecision(_ decision: BridgePermissionDecision) {
        lock.lock()
        permissionDecisions.append(decision)
        lock.unlock()
    }
}

private final class MockCompletionNotifier: CompletionNotifying, @unchecked Sendable {
    private let lock = NSLock()
    private(set) var completedEventKeys: [String] = []

    func notifyCompletion(for event: CodexMonitorEvent) {
        lock.lock()
        completedEventKeys.append(event.eventKey)
        lock.unlock()
    }
}

private final class MockCodexSessionMonitor: CodexSessionMonitoring {
    var pollEvents: [CodexMonitorEvent]
    var cleanupEvents: [CodexMonitorEvent]
    let pollError: Error?

    init(
        pollEvents: [CodexMonitorEvent] = [],
        cleanupEvents: [CodexMonitorEvent] = [],
        pollError: Error? = nil
    ) {
        self.pollEvents = pollEvents
        self.cleanupEvents = cleanupEvents
        self.pollError = pollError
    }

    func poll(now: Date) throws -> [CodexMonitorEvent] {
        if let pollError {
            throw pollError
        }
        return pollEvents
    }

    func cleanupStaleSessions(now: Date) -> [CodexMonitorEvent] {
        cleanupEvents
    }
}

private final class MockClaudeHookReceiver: ClaudeHookReceiving {
    var pollEvents: [CodexMonitorEvent]
    var cleanupEvents: [CodexMonitorEvent]

    init(
        pollEvents: [CodexMonitorEvent] = [],
        cleanupEvents: [CodexMonitorEvent] = []
    ) {
        self.pollEvents = pollEvents
        self.cleanupEvents = cleanupEvents
    }

    func recordHook(eventName: String, stdinData: Data, receivedAt: Date) throws {}

    func poll(now: Date) throws -> [CodexMonitorEvent] {
        pollEvents
    }

    func cleanupStaleSessions(now: Date) -> [CodexMonitorEvent] {
        cleanupEvents
    }
}
