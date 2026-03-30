import Foundation

private actor ServerRuntime {
    private let server: AgentBridgeServer

    init(server: AgentBridgeServer) {
        self.server = server
    }

    func setOnStateSnapshot(
        _ handler: @escaping @Sendable (BridgeStateSnapshot) -> Void
    ) {
        server.onStateSnapshot = handler
    }

    func start() async throws {
        try await server.start()
    }

    func handle(_ message: BridgeMessage) async throws {
        try await server.handle(message)
    }

    func refreshState(now: Date) throws {
        try server.refreshState(now: now)
    }
}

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

let claudeHookReceiver = ClaudeHookReceiver()
let claudePermissionBroker = ClaudePermissionBroker()
let permissionHTTPServer = ClaudePermissionHTTPServer(
    broker: claudePermissionBroker
)
let server = AgentBridgeServer(
    claudeHookReceiver: claudeHookReceiver,
    claudePermissionBroker: claudePermissionBroker
)
private let runtime = ServerRuntime(server: server)
let framer = BridgeMessageFramer()

do {
    try permissionHTTPServer.start()
    _ = try ClaudeHookInstaller(
        helperExecutablePath: CommandLine.arguments[0],
        permissionServerURL: permissionHTTPServer.serverURL
    ).install()
} catch {
    fputs("[AgentBridge] Failed to install Claude hooks: \(error)\n", stderr)
}

await runtime.setOnStateSnapshot { snapshot in
    let message = BridgeMessage.stateSnapshot(snapshot)
    guard let data = try? framer.encode(message) else {
        return
    }

    try? FileHandle.standardOutput.write(contentsOf: data)
}

try await runtime.start()
Task {
    var frameBuffer = Data()

    do {
        for try await byte in FileHandle.standardInput.bytes {
            if byte == 0x0A {
                guard !frameBuffer.isEmpty else {
                    continue
                }

                do {
                    let message = try framer.decode(frameBuffer)
                    try await runtime.handle(message)
                } catch {
                    fputs("[AgentBridge] Failed to decode stdin command: \(error)\n", stderr)
                }
                frameBuffer.removeAll(keepingCapacity: true)
            } else {
                frameBuffer.append(byte)
            }
        }
    } catch {
        fputs("[AgentBridge] Stdin command loop stopped: \(error)\n", stderr)
    }
}

while true {
    try? await runtime.refreshState(now: Date())
    try await Task.sleep(for: .seconds(1))
}
