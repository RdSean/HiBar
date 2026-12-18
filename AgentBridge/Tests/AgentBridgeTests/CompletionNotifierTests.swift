import XCTest
@testable import AgentBridge

final class CompletionNotifierTests: XCTestCase {
    func testNotifierRetainsRunningProcessUntilTermination() {
        let launcher = MockProcessLauncher()
        let notifier = SystemSonarCompletionNotifier(processLauncher: launcher)
        let event = CodexMonitorEvent(
            session: BridgeSessionSnapshot(
                source: .codex,
                sessionID: "codex-session-1",
                state: .attention,
                updatedAt: Date(timeIntervalSince1970: 1_710_000_200),
                cwd: "/tmp/project",
                sourcePID: nil,
                agentPID: nil,
                editor: nil,
                supportsFocus: false
            ),
            eventKey: "event_msg:task_complete"
        )

        notifier.notifyCompletion(for: event)

        XCTAssertEqual(launcher.launchedProcesses.count, 1)
        XCTAssertTrue(launcher.launchedProcesses[0].didRun)
        XCTAssertEqual(notifier.activeProcessCount, 1)

        launcher.launchedProcesses[0].finish()

        XCTAssertEqual(notifier.activeProcessCount, 0)
    }
}

private final class MockProcessLauncher: ProcessLaunching {
    private(set) var launchedProcesses: [MockRunningProcess] = []

    func makeProcess(
        executableURL: URL,
        arguments: [String]
    ) -> any RunningProcess {
        let process = MockRunningProcess(
            executableURL: executableURL,
            arguments: arguments
        )
        launchedProcesses.append(process)
        return process
    }
}

private final class MockRunningProcess: RunningProcess {
    let executableURL: URL
    let arguments: [String]
    private var terminationHandler: (@Sendable () -> Void)?
    private(set) var didRun = false

    init(
        executableURL: URL,
        arguments: [String]
    ) {
        self.executableURL = executableURL
        self.arguments = arguments
    }

    func setTerminationHandler(_ handler: @escaping @Sendable () -> Void) {
        terminationHandler = handler
    }

    func run() throws {
        didRun = true
    }

    func finish() {
        terminationHandler?()
    }
}
