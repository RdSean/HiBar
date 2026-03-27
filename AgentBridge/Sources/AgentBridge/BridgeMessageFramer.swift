import Foundation

struct BridgeMessageFramer {
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    func encode(_ message: BridgeMessage) throws -> Data {
        var data = try encoder.encode(message)
        data.append(0x0A)
        return data
    }

    func decode(_ data: Data) throws -> BridgeMessage {
        var frame = data
        if frame.last == 0x0A {
            frame.removeLast()
        }
        return try decoder.decode(BridgeMessage.self, from: frame)
    }
}
