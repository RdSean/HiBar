import Foundation

if CommandLine.arguments.count >= 3, CommandLine.arguments[1] == "--claude-hook" {
    let eventName = CommandLine.arguments[2]
    let stdinData = try FileHandle.standardInput.readToEnd() ?? Data()
    let receiver = ClaudeHookReceiver()
    try receiver.recordHook(
        eventName: eventName,
        stdinData: stdinData,
        receivedAt: Date()
    )
    exit(0)
}

let server = AgentBridgeServer()
let framer = BridgeMessageFramer()

do {
    _ = try ClaudeHookInstaller(helperExecutablePath: CommandLine.arguments[0]).install()
} catch {
    fputs("[AgentBridge] Failed to install Claude hooks: \(error)\n", stderr)
}

server.onStateSnapshot = { snapshot in
    let message = BridgeMessage.stateSnapshot(snapshot)
    guard let data = try? framer.encode(message) else {
        return
    }

    try? FileHandle.standardOutput.write(contentsOf: data)
}

try await server.start()

while true {
    try? server.refreshState(now: Date())
    try await Task.sleep(for: .seconds(2))
}
