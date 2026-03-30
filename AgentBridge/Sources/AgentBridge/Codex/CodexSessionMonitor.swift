import Foundation

struct CodexMonitorEvent: Equatable {
    let session: BridgeSessionSnapshot
    let eventKey: String
}

protocol CodexSessionMonitoring: AnyObject {
    func poll(now: Date) throws -> [CodexMonitorEvent]
    func cleanupStaleSessions(now: Date) -> [CodexMonitorEvent]
}

enum CodexSessionMonitorError: Error {
    case invalidFileName(String)
}

final class CodexSessionMonitor {
    private struct TrackedFile {
        var offset: UInt64
        var partialLine: String
        let sessionID: String
    }

    private struct TrackedSession {
        var cwd: String?
        var lastEventAt: Date
        var lastState: BridgeSessionState?
    }

    private let baseDirectory: URL
    private let mapper: CodexEventMapper
    private let staleThreshold: TimeInterval
    private let oneShotReturnThreshold: TimeInterval
    private let recentFileThreshold: TimeInterval
    private let directoryLookbackDays: Int
    private var trackedFiles: [URL: TrackedFile] = [:]
    private var trackedSessions: [String: TrackedSession] = [:]

    init(
        baseDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".codex", isDirectory: true)
            .appendingPathComponent("sessions", isDirectory: true),
        mapper: CodexEventMapper = CodexEventMapper(),
        staleThreshold: TimeInterval = 300,
        oneShotReturnThreshold: TimeInterval = 4,
        recentFileThreshold: TimeInterval = 120,
        directoryLookbackDays: Int = 15
    ) {
        self.baseDirectory = baseDirectory
        self.mapper = mapper
        self.staleThreshold = staleThreshold
        self.oneShotReturnThreshold = oneShotReturnThreshold
        self.recentFileThreshold = recentFileThreshold
        self.directoryLookbackDays = directoryLookbackDays
    }

    func ingest(
        fileName: String,
        lines: [String],
        receivedAt: Date
    ) throws -> [CodexMonitorEvent] {
        let sessionID = try Self.extractSessionID(from: fileName)
        var tracked = trackedSessions[sessionID] ?? TrackedSession(
            cwd: nil,
            lastEventAt: receivedAt,
            lastState: nil
        )
        var events: [CodexMonitorEvent] = []

        for line in lines {
            guard
                let data = line.data(using: .utf8),
                let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                let type = object["type"] as? String
            else {
                continue
            }

            let payload = object["payload"] as? [String: Any]
            let subtype = payload?["type"] as? String

            if type == "session_meta", let cwd = payload?["cwd"] as? String {
                tracked.cwd = cwd
            }

            guard let state = mapper.state(forType: type, subtype: subtype) else {
                continue
            }

            if tracked.lastState == state, state == .working {
                continue
            }

            tracked.lastState = state
            tracked.lastEventAt = receivedAt

            let session = BridgeSessionSnapshot(
                source: .codex,
                sessionID: sessionID,
                state: state,
                updatedAt: receivedAt,
                cwd: tracked.cwd,
                sourcePID: nil,
                agentPID: nil,
                editor: nil,
                supportsFocus: false
            )
            let eventKey = subtype.map { "\(type):\($0)" } ?? type
            events.append(CodexMonitorEvent(session: session, eventKey: eventKey))
        }

        trackedSessions[sessionID] = tracked
        return events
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
                source: .codex,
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

    func poll(now: Date) throws -> [CodexMonitorEvent] {
        var events: [CodexMonitorEvent] = []
        let fileManager = FileManager.default

        for directory in sessionDirectories(for: now) {
            guard let fileURLs = try? fileManager.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: [.contentModificationDateKey],
                options: [.skipsHiddenFiles]
            ) else {
                continue
            }

            for fileURL in fileURLs.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                let fileName = fileURL.lastPathComponent
                guard fileName.hasPrefix("rollout-"), fileName.hasSuffix(".jsonl") else {
                    continue
                }

                if trackedFiles[fileURL] == nil {
                    let values = try? fileURL.resourceValues(forKeys: [.contentModificationDateKey])
                    if let modifiedAt = values?.contentModificationDate,
                       now.timeIntervalSince(modifiedAt) > recentFileThreshold {
                        continue
                    }

                    let sessionID = try Self.extractSessionID(from: fileName)
                    trackedFiles[fileURL] = TrackedFile(
                        offset: 0,
                        partialLine: "",
                        sessionID: sessionID
                    )
                }

                guard var trackedFile = trackedFiles[fileURL] else {
                    continue
                }

                let fileData = try Data(contentsOf: fileURL)
                let currentSize = UInt64(fileData.count)
                guard currentSize > trackedFile.offset else {
                    continue
                }

                let incrementalData = fileData.subdata(
                    in: Int(trackedFile.offset) ..< Int(currentSize)
                )
                trackedFile.offset = currentSize

                let text = trackedFile.partialLine + String(decoding: incrementalData, as: UTF8.self)
                var segments = text.components(separatedBy: "\n")
                trackedFile.partialLine = segments.popLast() ?? ""
                trackedFiles[fileURL] = trackedFile

                if !segments.isEmpty {
                    events.append(
                        contentsOf: try ingest(
                            sessionID: trackedFile.sessionID,
                            lines: segments,
                            receivedAt: now
                        )
                    )
                }
            }
        }

        return events
    }

    static func extractSessionID(from fileName: String) throws -> String {
        let baseName = fileName.replacingOccurrences(of: ".jsonl", with: "")
        let parts = baseName.split(separator: "-")

        guard parts.count >= 10 else {
            throw CodexSessionMonitorError.invalidFileName(fileName)
        }

        return parts.suffix(5).joined(separator: "-")
    }

    private func sessionDirectories(for now: Date) -> [URL] {
        var directories: [URL] = []
        let calendar = Calendar(identifier: .gregorian)

        for dayOffset in 0 ... directoryLookbackDays {
            guard let date = calendar.date(byAdding: .day, value: -dayOffset, to: now) else {
                continue
            }
            let components = calendar.dateComponents([.year, .month, .day], from: date)
            guard let year = components.year, let month = components.month, let day = components.day else {
                continue
            }

            directories.append(
                baseDirectory
                    .appendingPathComponent(String(year), isDirectory: true)
                    .appendingPathComponent(String(format: "%02d", month), isDirectory: true)
                    .appendingPathComponent(String(format: "%02d", day), isDirectory: true)
            )
        }

        return directories
    }

    private func ingest(
        sessionID: String,
        lines: [String],
        receivedAt: Date
    ) throws -> [CodexMonitorEvent] {
        var tracked = trackedSessions[sessionID] ?? TrackedSession(
            cwd: nil,
            lastEventAt: receivedAt,
            lastState: nil
        )
        var events: [CodexMonitorEvent] = []

        for line in lines {
            guard
                let data = line.data(using: .utf8),
                let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                let type = object["type"] as? String
            else {
                continue
            }

            let payload = object["payload"] as? [String: Any]
            let subtype = payload?["type"] as? String

            if type == "session_meta", let cwd = payload?["cwd"] as? String {
                tracked.cwd = cwd
            }

            guard let state = mapper.state(forType: type, subtype: subtype) else {
                continue
            }

            if tracked.lastState == state, state == .working {
                continue
            }

            tracked.lastState = state
            tracked.lastEventAt = receivedAt

            let session = BridgeSessionSnapshot(
                source: .codex,
                sessionID: sessionID,
                state: state,
                updatedAt: receivedAt,
                cwd: tracked.cwd,
                sourcePID: nil,
                agentPID: nil,
                editor: nil,
                supportsFocus: false
            )
            let eventKey = subtype.map { "\(type):\($0)" } ?? type
            events.append(CodexMonitorEvent(session: session, eventKey: eventKey))
        }

        trackedSessions[sessionID] = tracked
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
}

extension CodexSessionMonitor: CodexSessionMonitoring {}
