import Foundation
import Network

final class ClaudePermissionHTTPServer: @unchecked Sendable {
    private struct HTTPRequest {
        let method: String
        let path: String
        let body: Data
    }

    private struct ClaudePermissionPayload: Decodable {
        let toolName: String?
        let toolInput: [String: JSONValue]?
        let sessionID: String?

        enum CodingKeys: String, CodingKey {
            case toolName = "tool_name"
            case toolInput = "tool_input"
            case sessionID = "session_id"
        }
    }

    private enum JSONValue: Decodable {
        case string(String)
        case number(Double)
        case bool(Bool)
        case array([JSONValue])
        case object([String: JSONValue])
        case null

        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if container.decodeNil() {
                self = .null
            } else if let value = try? container.decode(String.self) {
                self = .string(value)
            } else if let value = try? container.decode(Double.self) {
                self = .number(value)
            } else if let value = try? container.decode(Bool.self) {
                self = .bool(value)
            } else if let value = try? container.decode([String: JSONValue].self) {
                self = .object(value)
            } else if let value = try? container.decode([JSONValue].self) {
                self = .array(value)
            } else {
                throw DecodingError.typeMismatch(
                    JSONValue.self,
                    DecodingError.Context(
                        codingPath: decoder.codingPath,
                        debugDescription: "Unsupported JSON value"
                    )
                )
            }
        }

        var stringValue: String? {
            switch self {
            case .string(let value):
                return value
            case .number(let value):
                return String(value)
            case .bool(let value):
                return value ? "true" : "false"
            case .array(let values):
                return values.compactMap(\.stringValue).joined(separator: ", ")
            case .object(let values):
                if let first = values.values.compactMap(\.stringValue).first {
                    return first
                }
                return nil
            case .null:
                return nil
            }
        }
    }

    private let broker: any ClaudePermissionBrokering
    private let queue = DispatchQueue(label: "com.1more.hibar.agentbridge.permission-http")
    private let port: UInt16
    private var listener: NWListener?

    init(
        port: UInt16 = 44556,
        broker: any ClaudePermissionBrokering
    ) {
        self.port = port
        self.broker = broker
    }

    var serverURL: URL {
        URL(string: "http://127.0.0.1:\(port)/permission")!
    }

    func start() throws {
        let listener = try NWListener(using: .tcp, on: NWEndpoint.Port(rawValue: port)!)
        listener.newConnectionHandler = { [weak self] connection in
            self?.handle(connection: connection)
        }
        let listeningPort = port
        listener.stateUpdateHandler = { state in
            switch state {
            case .failed(let error):
                fputs("[AgentBridge] Permission HTTP server failed: \(error)\n", stderr)
            case .ready:
                fputs("[AgentBridge] Permission HTTP server listening on 127.0.0.1:\(listeningPort)\n", stderr)
            default:
                break
            }
        }
        listener.start(queue: queue)
        self.listener = listener
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }

    private func handle(connection: NWConnection) {
        connection.start(queue: queue)
        receive(on: connection, buffer: Data())
    }

    private func receive(on connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, error in
            guard let self else {
                connection.cancel()
                return
            }

            if let error {
                fputs("[AgentBridge] Permission HTTP receive failed: \(error)\n", stderr)
                connection.cancel()
                return
            }

            var nextBuffer = buffer
            if let data {
                nextBuffer.append(data)
            }

            if let request = self.parsedRequest(from: nextBuffer) {
                Task {
                    let response = await self.responseData(for: request)
                    connection.send(content: response, completion: .contentProcessed { _ in
                        connection.cancel()
                    })
                }
                return
            }

            if isComplete {
                let response = self.makeHTTPResponse(status: 400, body: Data("bad request".utf8), contentType: "text/plain")
                connection.send(content: response, completion: .contentProcessed { _ in
                    connection.cancel()
                })
                return
            }

            self.receive(on: connection, buffer: nextBuffer)
        }
    }

    private func parsedRequest(from data: Data) -> HTTPRequest? {
        let delimiter = Data("\r\n\r\n".utf8)
        guard let headerRange = data.range(of: delimiter) else {
            return nil
        }

        let headerData = data.subdata(in: 0..<headerRange.lowerBound)
        guard let headerText = String(data: headerData, encoding: .utf8) else {
            return nil
        }

        let headerLines = headerText.components(separatedBy: "\r\n")
        guard let requestLine = headerLines.first else {
            return nil
        }

        let requestParts = requestLine.split(separator: " ")
        guard requestParts.count >= 2 else {
            return nil
        }

        let method = String(requestParts[0])
        let path = String(requestParts[1])
        let contentLength = headerLines
            .dropFirst()
            .compactMap { line -> Int? in
                let parts = line.split(separator: ":", maxSplits: 1)
                guard
                    parts.count == 2,
                    parts[0].lowercased() == "content-length"
                else {
                    return nil
                }
                return Int(parts[1].trimmingCharacters(in: .whitespaces))
            }
            .first ?? 0

        let bodyStart = headerRange.upperBound
        guard data.count >= bodyStart + contentLength else {
            return nil
        }

        let body = data.subdata(in: bodyStart..<(bodyStart + contentLength))
        return HTTPRequest(method: method, path: path, body: body)
    }

    private func responseData(for request: HTTPRequest) async -> Data {
        guard request.method == "POST", request.path == "/permission" else {
            return makeHTTPResponse(status: 404, body: Data(), contentType: "text/plain")
        }

        do {
            let payload = try JSONDecoder().decode(ClaudePermissionPayload.self, from: request.body)
            let brokerRequest = ClaudePermissionRequest(
                toolName: payload.toolName ?? "Unknown",
                toolInput: (payload.toolInput ?? [:]).compactMapValues(\.stringValue),
                sessionID: payload.sessionID ?? "default"
            )
            let outcome = try await broker.enqueue(
                request: brokerRequest,
                receivedAt: Date()
            )
            let decisionBody = Data(
                """
                {"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"\(outcome.isAllowed ? "allow" : "deny")"}}}
                """.utf8
            )
            return makeHTTPResponse(
                status: 200,
                body: decisionBody,
                contentType: "application/json"
            )
        } catch {
            return makeHTTPResponse(
                status: 400,
                body: Data("bad json".utf8),
                contentType: "text/plain"
            )
        }
    }

    private func makeHTTPResponse(
        status: Int,
        body: Data,
        contentType: String
    ) -> Data {
        let statusText: String
        switch status {
        case 200:
            statusText = "OK"
        case 400:
            statusText = "Bad Request"
        case 404:
            statusText = "Not Found"
        default:
            statusText = "Error"
        }

        var response = Data()
        response.append("HTTP/1.1 \(status) \(statusText)\r\n".data(using: .utf8)!)
        response.append("Content-Type: \(contentType)\r\n".data(using: .utf8)!)
        response.append("Content-Length: \(body.count)\r\n".data(using: .utf8)!)
        response.append("Connection: close\r\n\r\n".data(using: .utf8)!)
        response.append(body)
        return response
    }
}
