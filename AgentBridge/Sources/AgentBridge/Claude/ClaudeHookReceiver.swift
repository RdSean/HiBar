import Foundation
import Darwin

protocol ClaudeHookReceiving: AnyObject {
    func recordHook(eventName: String, stdinData: Data, receivedAt: Date) throws
    func poll(now: Date) throws -> [CodexMonitorEvent]
    func cleanupStaleSessions(now: Date) -> [CodexMonitorEvent]
}

private struct ClaudeHookEnvelope: Codable {
    let eventName: String
    let sessionID: String
    let cwd: String?
    let recordedAt: Date

    enum CodingKeys: String, CodingKey {
        case eventName
        case sessionID = "session_id"
        case cwd
        case recordedAt
    }
}

private struct ClaudeStdinPayload: Decodable {
    let sessionID: String?
    let cwd: String?

    enum CodingKeys: String, CodingKey {
        case sessionID = "session_id"
        case cwd
    }
}

final class ClaudeHookReceiver: ClaudeHookReceiving {
    private struct TrackedSession {
        var cwd: String?
        var lastEventAt: Date
        var lastState: BridgeSessionState?
    }

    private let inboxFileURL: URL
    private let mapper: ClaudeEventMapper
    private let staleThreshold: TimeInterval
    private let oneShotReturnThreshold: TimeInterval
    private var trackedOffset: UInt64 = 0
    private var partialLine = ""
    private var trackedSessions: [String: TrackedSession] = [:]

    init(
        inboxFileURL: URL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".hibar", isDirectory: true)
            .appendingPathComponent("agentbridge", isDirectory: true)
            .appendingPathComponent("claude-events.jsonl", isDirectory: false),
        mapper: ClaudeEventMapper = ClaudeEventMapper(),
        staleThreshold: TimeInterval = 300,
        oneShotReturnThreshold: TimeInterval = 4
    ) {
        self.inboxFileURL = inboxFileURL
        self.mapper = mapper
        self.staleThreshold = staleThreshold
        self.oneShotReturnThreshold = oneShotReturnThreshold
    }

    func recordHook(eventName: String, stdinData: Data, receivedAt: Date) throws {
        let payload = try JSONDecoder().decode(ClaudeStdinPayload.self, from: stdinData)
        let envelope = ClaudeHookEnvelope(
            eventName: eventName,
            sessionID: payload.sessionID ?? "default",
            cwd: payload.cwd,
            recordedAt: receivedAt
        )

        let directoryURL = inboxFileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)

        var line = try JSONEncoder().encode(envelope)
        line.append(0x0A)

        try appendLineAtomically(line)
    }

    func poll(now: Date) throws -> [CodexMonitorEvent] {
        guard FileManager.default.fileExists(atPath: inboxFileURL.path) else {
            return []
        }

        let fileData = try Data(contentsOf: inboxFileURL)
        let currentSize = UInt64(fileData.count)
        guard currentSize > trackedOffset else {
            return []
        }

        let incrementalData = fileData.subdata(in: Int(trackedOffset) ..< Int(currentSize))
        trackedOffset = currentSize

        let text = partialLine + String(decoding: incrementalData, as: UTF8.self)
        var segments = text.components(separatedBy: "\n")
        partialLine = segments.popLast() ?? ""

        return try ingest(lines: segments)
    }

    func cleanupStaleSessions(now: Date) -> [CodexMonitorEvent] {
        var events: [CodexMonitorEvent] = []

        for (sessionID, var tracked) in trackedSessions {
            let age = now.timeIntervalSince(tracked.lastEventAt)
            guard let nextState = cleanupState(for: tracked.lastState, age: age) else {
                continue
            }

            tracked.lastState = nextState
            tracked.lastEventAt = now
            trackedSessions[sessionID] = tracked

            let session = BridgeSessionSnapshot(
                source: .claude,
                sessionID: sessionID,
                state: nextState,
                updatedAt: now,
                cwd: tracked.cwd,
                sourcePID: nil,
                agentPID: nil,
                editor: nil,
                supportsFocus: false
            )
            events.append(CodexMonitorEvent(session: session, eventKey: "stale-cleanup"))
        }

        return events
    }

    private func ingest(lines: [String]) throws -> [CodexMonitorEvent] {
        var events: [CodexMonitorEvent] = []

        for line in lines where !line.isEmpty {
            guard
                let data = line.data(using: .utf8),
                let envelope = try? JSONDecoder().decode(ClaudeHookEnvelope.self, from: data),
                let state = mapper.state(for: envelope.eventName)
            else {
                continue
            }

            let previous = trackedSessions[envelope.sessionID]
            trackedSessions[envelope.sessionID] = TrackedSession(
                cwd: envelope.cwd ?? previous?.cwd,
                lastEventAt: envelope.recordedAt,
                lastState: state
            )

            let session = BridgeSessionSnapshot(
                source: .claude,
                sessionID: envelope.sessionID,
                state: state,
                updatedAt: envelope.recordedAt,
                cwd: envelope.cwd ?? previous?.cwd,
                sourcePID: nil,
                agentPID: nil,
                editor: nil,
                supportsFocus: false
            )
            events.append(CodexMonitorEvent(session: session, eventKey: envelope.eventName))
        }

        return events
    }

    private func cleanupState(
        for state: BridgeSessionState?,
        age: TimeInterval
    ) -> BridgeSessionState? {
        switch state {
        case .working, .thinking, .juggling:
            guard age > staleThreshold else { return nil }
            return .idle
        case .attention, .error, .notification, .carrying, .sweeping:
            guard age > oneShotReturnThreshold else { return nil }
            return .idle
        default:
            return nil
        }
    }

    private func appendLineAtomically(_ line: Data) throws {
        let mode = mode_t(S_IRUSR | S_IWUSR | S_IRGRP | S_IROTH)
        let descriptor = open(inboxFileURL.path, O_WRONLY | O_CREAT | O_APPEND, mode)
        guard descriptor >= 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        defer { close(descriptor) }

        try line.withUnsafeBytes { rawBuffer in
            guard var baseAddress = rawBuffer.baseAddress else {
                return
            }

            var remaining = rawBuffer.count
            while remaining > 0 {
                let written = Darwin.write(descriptor, baseAddress, remaining)
                if written < 0 {
                    if errno == EINTR {
                        continue
                    }
                    throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
                }

                remaining -= written
                baseAddress = baseAddress.advanced(by: written)
            }
        }
    }
}
