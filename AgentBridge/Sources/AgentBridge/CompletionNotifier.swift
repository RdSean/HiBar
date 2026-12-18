import Foundation

protocol CompletionNotifying {
    func notifyCompletion(for event: CodexMonitorEvent)
}

protocol RunningProcess: AnyObject {
    func setTerminationHandler(_ handler: @escaping @Sendable () -> Void)
    func run() throws
}

protocol ProcessLaunching {
    func makeProcess(
        executableURL: URL,
        arguments: [String]
    ) -> any RunningProcess
}

final class SystemSonarCompletionNotifier: CompletionNotifying, @unchecked Sendable {
    private let executableURL = URL(fileURLWithPath: "/usr/bin/afplay")
    private let soundURL = URL(fileURLWithPath: "/System/Library/Sounds/Glass.aiff")
    private let processLauncher: any ProcessLaunching
    private let lock = NSLock()
    private var activeProcesses: [ObjectIdentifier: any RunningProcess] = [:]

    init(processLauncher: any ProcessLaunching = FoundationProcessLauncher()) {
        self.processLauncher = processLauncher
    }

    var activeProcessCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return activeProcesses.count
    }

    func notifyCompletion(for event: CodexMonitorEvent) {
        let process = processLauncher.makeProcess(
            executableURL: executableURL,
            arguments: [soundURL.path]
        )
        let processID = ObjectIdentifier(process)

        process.setTerminationHandler { [weak self] in
            self?.removeActiveProcess(with: processID)
        }

        storeActiveProcess(process, id: processID)

        do {
            try process.run()
        } catch {
            removeActiveProcess(with: processID)
            fputs(
                "[AgentBridge] Failed to play completion sound for \(event.eventKey): \(error)\n",
                stderr
            )
        }
    }

    private func storeActiveProcess(_ process: any RunningProcess, id: ObjectIdentifier) {
        lock.lock()
        defer { lock.unlock() }
        activeProcesses[id] = process
    }

    private func removeActiveProcess(with id: ObjectIdentifier) {
        lock.lock()
        defer { lock.unlock() }
        activeProcesses.removeValue(forKey: id)
    }
}

private struct FoundationProcessLauncher: ProcessLaunching {
    func makeProcess(
        executableURL: URL,
        arguments: [String]
    ) -> any RunningProcess {
        FoundationRunningProcess(
            executableURL: executableURL,
            arguments: arguments
        )
    }
}

private final class FoundationRunningProcess: RunningProcess {
    private let process = Process()

    init(executableURL: URL, arguments: [String]) {
        process.executableURL = executableURL
        process.arguments = arguments
    }

    func setTerminationHandler(_ handler: @escaping @Sendable () -> Void) {
        process.terminationHandler = { _ in
            handler()
        }
    }

    func run() throws {
        try process.run()
    }
}
