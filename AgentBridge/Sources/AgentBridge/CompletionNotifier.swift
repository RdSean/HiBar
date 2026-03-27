import Foundation

protocol CompletionNotifying {
    func notifyCompletion(for event: CodexMonitorEvent)
}

struct SystemSonarCompletionNotifier: CompletionNotifying {
    private let executableURL = URL(fileURLWithPath: "/usr/bin/afplay")
    private let soundURL = URL(fileURLWithPath: "/System/Library/Sounds/Sonar.aiff")

    func notifyCompletion(for event: CodexMonitorEvent) {
        let process = Process()
        process.executableURL = executableURL
        process.arguments = [soundURL.path]

        do {
            try process.run()
        } catch {
            fputs(
                "[AgentBridge] Failed to play completion sound for \(event.eventKey): \(error)\n",
                stderr
            )
        }
    }
}
