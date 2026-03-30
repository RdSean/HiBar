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
            claudeHookReceiver: MockClaudeHookReceiver(),
            claudePermissionBroker: MockClaudePermissionBroker()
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
            ),
            claudePermissionBroker: MockClaudePermissionBroker()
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
            claudePermissionBroker: MockClaudePermissionBroker(),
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
            claudePermissionBroker: MockClaudePermissionBroker(),
            completionNotifier: notifier
        )

        try server.refreshState(now: Date(timeIntervalSince1970: 1_710_000_171))

        XCTAssertEqual(notifier.completedEventKeys, ["Stop"])
    }

    func testRefreshStateOnlyPlaysLastCompletionSoundWhenMultipleCompletionsArriveTogether() throws {
        let codexCompletion = CodexMonitorEvent(
            session: BridgeSessionSnapshot(
                source: .codex,
                sessionID: "codex-session-1",
                state: .attention,
                updatedAt: Date(timeIntervalSince1970: 1_710_000_165),
                cwd: "/tmp/codex-project",
                sourcePID: nil,
                agentPID: nil,
                editor: nil,
                supportsFocus: false
            ),
            eventKey: "event_msg:task_complete"
        )
        let claudeCompletion = CodexMonitorEvent(
            session: BridgeSessionSnapshot(
                source: .claude,
                sessionID: "claude-session-1",
                state: .attention,
                updatedAt: Date(timeIntervalSince1970: 1_710_000_170),
                cwd: "/tmp/claude-project",
                sourcePID: nil,
                agentPID: nil,
                editor: nil,
                supportsFocus: false
            ),
            eventKey: "Stop"
        )
        let notifier = MockCompletionNotifier()
        let server = AgentBridgeServer(
            codexMonitor: MockCodexSessionMonitor(
                pollEvents: [codexCompletion]
            ),
            claudeHookReceiver: MockClaudeHookReceiver(
                pollEvents: [claudeCompletion]
            ),
            claudePermissionBroker: MockClaudePermissionBroker(),
            completionNotifier: notifier
        )

        try server.refreshState(now: Date(timeIntervalSince1970: 1_710_000_171))

        XCTAssertEqual(notifier.completedEventKeys, ["Stop"])
    }

    func testFirstRefreshAfterStartDoesNotReplayHistoricalCompletionSound() async throws {
        let session = BridgeSessionSnapshot(
            source: .codex,
            sessionID: "codex-session-1",
            state: .attention,
            updatedAt: Date(timeIntervalSince1970: 1_710_000_175),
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
            claudePermissionBroker: MockClaudePermissionBroker(),
            completionNotifier: notifier
        )

        try await server.start()
        try server.refreshState(now: Date(timeIntervalSince1970: 1_710_000_176))

        XCTAssertTrue(notifier.completedEventKeys.isEmpty)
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
            claudePermissionBroker: MockClaudePermissionBroker(),
            completionNotifier: notifier
        )

        try server.refreshState(now: Date(timeIntervalSince1970: 1_710_000_181))

        XCTAssertTrue(notifier.completedEventKeys.isEmpty)
    }

    func testRefreshStatePublishesDegradedSnapshotWhenPollingFails() {
        let server = AgentBridgeServer(
            codexMonitor: MockCodexSessionMonitor(
                pollError: MockCodexSessionMonitorError.pollFailed
            ),
            claudePermissionBroker: MockClaudePermissionBroker()
        )

        XCTAssertThrowsError(
            try server.refreshState(now: Date(timeIntervalSince1970: 1_710_000_200))
        )
        XCTAssertEqual(server.latestSnapshot?.helperStatus, .degraded)
        XCTAssertEqual(server.latestSnapshot?.sessions, [])
    }

    func testServerStartsAndStops() async throws {
        let server = AgentBridgeServer(claudePermissionBroker: MockClaudePermissionBroker())

        XCTAssertFalse(server.isRunning)

        try await server.start()
        XCTAssertTrue(server.isRunning)

        await server.stop()
        XCTAssertFalse(server.isRunning)
    }

    func testHandleFocusSessionForwardsRequestToFocusHandler() async throws {
        let recorder = CommandRecorder()
        let server = AgentBridgeServer(
            claudePermissionBroker: MockClaudePermissionBroker(),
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
        let broker = MockClaudePermissionBroker()
        let server = AgentBridgeServer(
            claudePermissionBroker: broker
        )

        try await server.handle(
            .permissionDecision(
                BridgePermissionDecision(requestID: "perm-5", isAllowed: true)
            )
        )

        XCTAssertEqual(
            broker.resolvedDecisions,
            [BridgePermissionDecision(requestID: "perm-5", isAllowed: true)]
        )
    }

    func testRefreshStatePublishesPendingPermissionRequestFromBroker() throws {
        let broker = MockClaudePermissionBroker(
            pendingRequests: [
                PendingPermissionRequest(
                    id: "perm-1",
                    toolName: "Bash",
                    commandPreview: "git status"
                )
            ]
        )
        let server = AgentBridgeServer(
            codexMonitor: MockCodexSessionMonitor(),
            claudeHookReceiver: MockClaudeHookReceiver(),
            claudePermissionBroker: broker
        )

        try server.refreshState(now: Date(timeIntervalSince1970: 1_710_000_211))

        XCTAssertEqual(
            server.latestSnapshot?.pendingPermissionRequest,
            PendingPermissionRequest(
                id: "perm-1",
                toolName: "Bash",
                commandPreview: "git status"
            )
        )
    }

    func testRefreshStateAutoDismissesPendingClaudePermissionWhenTerminalAlreadyAnswered() throws {
        let broker = MockClaudePermissionBroker(
            pendingRequests: [
                PendingPermissionRequest(
                    id: "perm-1",
                    toolName: "Bash",
                    commandPreview: "git status"
                )
            ]
        )
        let server = AgentBridgeServer(
            codexMonitor: MockCodexSessionMonitor(),
            claudeHookReceiver: MockClaudeHookReceiver(
                pollEvents: [
                    CodexMonitorEvent(
                        session: BridgeSessionSnapshot(
                            source: .claude,
                            sessionID: "claude-session-1",
                            state: .working,
                            updatedAt: Date(timeIntervalSince1970: 1_710_000_220),
                            cwd: "/tmp/project",
                            sourcePID: nil,
                            agentPID: nil,
                            editor: nil,
                            supportsFocus: false
                        ),
                        eventKey: "PostToolUse"
                    )
                ]
            ),
            claudePermissionBroker: broker
        )

        try server.refreshState(now: Date(timeIntervalSince1970: 1_710_000_221))

        XCTAssertEqual(broker.autoDismissedSessionIDs, ["claude-session-1"])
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

    func recordFocus(_ request: BridgeFocusRequest) {
        lock.lock()
        focusRequests.append(request)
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

private final class MockClaudePermissionBroker: ClaudePermissionBrokering {
    private let lock = NSLock()
    private(set) var pendingRequests: [PendingPermissionRequest]
    private(set) var resolvedDecisions: [BridgePermissionDecision] = []
    private(set) var autoDismissedSessionIDs: [String] = []

    init(pendingRequests: [PendingPermissionRequest] = []) {
        self.pendingRequests = pendingRequests
    }

    func enqueue(
        request: ClaudePermissionRequest,
        receivedAt: Date
    ) async throws -> ClaudePermissionDecisionOutcome {
        fatalError("Not needed in bridge server tests")
    }

    func resolve(decision: BridgePermissionDecision) {
        lock.lock()
        resolvedDecisions.append(decision)
        pendingRequests.removeAll { $0.id == decision.requestID }
        lock.unlock()
    }

    func resolveAnsweredInTerminal(for sessionID: String) {
        lock.lock()
        autoDismissedSessionIDs.append(sessionID)
        pendingRequests.removeAll()
        lock.unlock()
    }

    func denyAllPendingRequests() {
        lock.lock()
        pendingRequests.removeAll()
        lock.unlock()
    }
}
