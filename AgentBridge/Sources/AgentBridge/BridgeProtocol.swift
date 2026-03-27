import Foundation

protocol BridgeCommandHandling: AnyObject {
    func handle(_ message: BridgeMessage) async throws
}

protocol BridgeStateStreaming: AnyObject {
    var onStateSnapshot: (@Sendable (BridgeStateSnapshot) -> Void)? { get set }
}
