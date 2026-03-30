import Foundation

enum ClaudeVersionStatus: String, Equatable {
    case known
    case unknown
}

struct ClaudeVersionInfo: Equatable {
    let version: String?
    let source: String?
    let status: ClaudeVersionStatus
}

enum ClaudeVersionDetectorError: Error {
    case commandFailed
}

struct ClaudeVersionDetector {
    let homeDirectoryURL: URL
    let runCommand: (String, [String]) throws -> String

    init(
        homeDirectoryURL: URL = FileManager.default.homeDirectoryForCurrentUser,
        runCommand: @escaping (String, [String]) throws -> String = ClaudeVersionDetector.defaultRunCommand
    ) {
        self.homeDirectoryURL = homeDirectoryURL
        self.runCommand = runCommand
    }

    func detect() -> ClaudeVersionInfo {
        let localBinPath = homeDirectoryURL
            .appendingPathComponent(".local", isDirectory: true)
            .appendingPathComponent("bin", isDirectory: true)
            .appendingPathComponent("claude", isDirectory: false)
            .path
        let claudeLocalPath = homeDirectoryURL
            .appendingPathComponent(".claude", isDirectory: true)
            .appendingPathComponent("local", isDirectory: true)
            .appendingPathComponent("claude", isDirectory: false)
            .path

        let candidates: [(path: String, arguments: [String], source: String)] = [
            (localBinPath, ["--version"], localBinPath),
            (claudeLocalPath, ["--version"], claudeLocalPath),
            ("/opt/homebrew/bin/claude", ["--version"], "/opt/homebrew/bin/claude"),
            ("/usr/local/bin/claude", ["--version"], "/usr/local/bin/claude"),
            ("/usr/bin/env", ["claude", "--version"], "PATH:claude")
        ]

        for candidate in candidates {
            guard let version = detectedVersion(
                output: try? runCommand(candidate.path, candidate.arguments)
            ) else {
                continue
            }

            return ClaudeVersionInfo(
                version: version,
                source: candidate.source,
                status: .known
            )
        }

        return ClaudeVersionInfo(version: nil, source: nil, status: .unknown)
    }

    private func detectedVersion(output: String?) -> String? {
        guard let output else { return nil }

        let pattern = #"\d+\.\d+\.\d+"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return nil
        }

        let range = NSRange(output.startIndex..., in: output)
        guard let match = regex.firstMatch(in: output, range: range),
              let swiftRange = Range(match.range, in: output) else {
            return nil
        }

        return String(output[swiftRange])
    }

    private static func defaultRunCommand(
        executablePath: String,
        arguments: [String]
    ) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executablePath)
        process.arguments = arguments

        let outputPipe = Pipe()
        process.standardOutput = outputPipe
        process.standardError = outputPipe

        do {
            try process.run()
        } catch {
            throw ClaudeVersionDetectorError.commandFailed
        }

        process.waitUntilExit()

        guard process.terminationStatus == 0 else {
            throw ClaudeVersionDetectorError.commandFailed
        }

        let data = outputPipe.fileHandleForReading.readDataToEndOfFile()
        return String(decoding: data, as: UTF8.self)
    }
}

struct ClaudeHookInstallResult: Equatable {
    let added: Int
    let skipped: Int
    let updated: Int
    let removed: Int
    let version: String?
    let versionStatus: ClaudeVersionStatus
    let versionSource: String?
}

enum ClaudeHookInstallerError: Error {
    case invalidSettingsFormat
}

struct ClaudeHookInstaller {
    private struct VersionedHook {
        let eventName: String
        let minimumVersion: String
    }

    private let permissionEventName = "PermissionRequest"
    private let permissionPath = "/permission"

    private let coreHookEvents = [
        "SessionStart",
        "SessionEnd",
        "UserPromptSubmit",
        "PreToolUse",
        "PostToolUse",
        "PostToolUseFailure",
        "Stop",
        "SubagentStart",
        "SubagentStop",
        "Notification",
        "Elicitation",
        "WorktreeCreate"
    ]
    private let versionedHooks = [
        VersionedHook(eventName: "PreCompact", minimumVersion: "2.1.76"),
        VersionedHook(eventName: "PostCompact", minimumVersion: "2.1.76"),
        VersionedHook(eventName: "StopFailure", minimumVersion: "2.1.78")
    ]

    let settingsURL: URL
    let helperExecutablePath: String
    let permissionServerURL: URL
    let versionInfoProvider: () -> ClaudeVersionInfo

    init(
        settingsURL: URL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".claude", isDirectory: true)
            .appendingPathComponent("settings.json", isDirectory: false),
        helperExecutablePath: String,
        permissionServerURL: URL = URL(string: "http://127.0.0.1:44556/permission")!,
        versionInfoProvider: @escaping () -> ClaudeVersionInfo = {
            ClaudeVersionDetector().detect()
        }
    ) {
        self.settingsURL = settingsURL
        self.helperExecutablePath = helperExecutablePath
        self.permissionServerURL = permissionServerURL
        self.versionInfoProvider = versionInfoProvider
    }

    func install() throws -> ClaudeHookInstallResult {
        var rootObject = try readSettings()
        var hooks = rootObject["hooks"] as? [String: Any] ?? [:]
        let versionInfo = versionInfoProvider()
        let supportedVersionedEvents = supportedVersionedEventNames(for: versionInfo)
        var added = 0
        var skipped = 0
        var updated = 0
        var removed = 0

        if versionInfo.status == .known {
            let reconcileResult = reconcileUnsupportedVersionedHooks(
                in: hooks,
                supportedVersionedEvents: supportedVersionedEvents
            )
            hooks = reconcileResult.hooks
            removed = reconcileResult.removed
        }

        for eventName in coreHookEvents + supportedVersionedEvents {
            var entries = normalizedEntries(from: hooks[eventName])
            let syncResult = syncCommandHook(
                in: entries,
                eventName: eventName,
                desiredCommand: command(for: eventName)
            )

            if syncResult.found {
                entries = syncResult.entries
                if syncResult.changed {
                    updated += 1
                } else {
                skipped += 1
                }
            } else {
                entries.append([
                    "matcher": "",
                    "hooks": [[
                        "type": "command",
                        "command": command(for: eventName)
                    ]]
                ])
                added += 1
            }
            hooks[eventName] = entries
        }

        var permissionEntries = normalizedEntries(from: hooks[permissionEventName])
        let httpHookSyncResult = syncHTTPHook(
            in: permissionEntries,
            desiredURL: permissionServerURL.absoluteString
        )

        if httpHookSyncResult.found {
            permissionEntries = httpHookSyncResult.entries
            if httpHookSyncResult.changed {
                updated += 1
            } else {
                skipped += 1
            }
        } else {
            permissionEntries.append([
                "matcher": "",
                "hooks": [[
                    "type": "http",
                    "url": permissionServerURL.absoluteString,
                    "timeout": 600
                ]]
            ])
            added += 1
        }
        hooks[permissionEventName] = permissionEntries

        rootObject["hooks"] = hooks
        try persist(rootObject)
        return ClaudeHookInstallResult(
            added: added,
            skipped: skipped,
            updated: updated,
            removed: removed,
            version: versionInfo.version,
            versionStatus: versionInfo.status,
            versionSource: versionInfo.source
        )
    }

    private func readSettings() throws -> [String: Any] {
        guard FileManager.default.fileExists(atPath: settingsURL.path) else {
            return [:]
        }

        let data = try Data(contentsOf: settingsURL)
        let object = try JSONSerialization.jsonObject(with: data)
        guard let dictionary = object as? [String: Any] else {
            throw ClaudeHookInstallerError.invalidSettingsFormat
        }
        return dictionary
    }

    private func persist(_ rootObject: [String: Any]) throws {
        let directoryURL = settingsURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        let data = try JSONSerialization.data(withJSONObject: rootObject, options: [.prettyPrinted, .sortedKeys])
        let temporaryURL = directoryURL
            .appendingPathComponent(".\(settingsURL.lastPathComponent).\(UUID().uuidString).tmp")

        do {
            try data.write(to: temporaryURL, options: .atomic)

            if FileManager.default.fileExists(atPath: settingsURL.path) {
                _ = try FileManager.default.replaceItemAt(settingsURL, withItemAt: temporaryURL)
            } else {
                try FileManager.default.moveItem(at: temporaryURL, to: settingsURL)
            }
        } catch {
            try? FileManager.default.removeItem(at: temporaryURL)
            throw error
        }
    }

    private func normalizedEntries(from value: Any?) -> [[String: Any]] {
        if let entries = value as? [[String: Any]] {
            return entries
        }
        if let entry = value as? [String: Any] {
            return [entry]
        }
        return []
    }

    private func command(for eventName: String) -> String {
        "\"\(helperExecutablePath)\" --claude-hook \(eventName)"
    }

    private func supportedVersionedEventNames(for versionInfo: ClaudeVersionInfo) -> [String] {
        guard versionInfo.status == .known, let version = versionInfo.version else {
            return []
        }

        return versionedHooks.compactMap { hook in
            versionLessThan(version, hook.minimumVersion) ? nil : hook.eventName
        }
    }

    private func versionLessThan(_ lhs: String, _ rhs: String) -> Bool {
        let left = lhs.split(separator: ".").map { Int($0) ?? 0 }
        let right = rhs.split(separator: ".").map { Int($0) ?? 0 }
        let maxCount = max(left.count, right.count)

        for index in 0..<maxCount {
            let leftValue = index < left.count ? left[index] : 0
            let rightValue = index < right.count ? right[index] : 0
            if leftValue < rightValue { return true }
            if leftValue > rightValue { return false }
        }

        return false
    }

    private func syncCommandHook(
        in entries: [[String: Any]],
        eventName: String,
        desiredCommand: String
    ) -> (entries: [[String: Any]], found: Bool, changed: Bool) {
        var found = false
        var changed = false

        let updatedEntries = entries.map { entry -> [String: Any] in
            var entry = entry

            if let command = entry["command"] as? String,
               isManagedHookCommand(command, eventName: eventName) {
                found = true
                if command != desiredCommand {
                    entry["command"] = desiredCommand
                    changed = true
                }
            }

            if var nestedHooks = entry["hooks"] as? [[String: Any]] {
                for index in nestedHooks.indices {
                    guard let command = nestedHooks[index]["command"] as? String,
                          isManagedHookCommand(command, eventName: eventName) else {
                        continue
                    }

                    found = true
                    if command != desiredCommand {
                        nestedHooks[index]["command"] = desiredCommand
                        changed = true
                    }
                }
                entry["hooks"] = nestedHooks
            }

            return entry
        }

        return (updatedEntries, found, changed)
    }

    private func syncHTTPHook(
        in entries: [[String: Any]],
        desiredURL: String
    ) -> (entries: [[String: Any]], found: Bool, changed: Bool) {
        var found = false
        var changed = false

        let updatedEntries = entries.map { entry -> [String: Any] in
            var entry = entry

            if let url = entry["url"] as? String,
               isManagedPermissionHookURL(url) {
                found = true
                if url != desiredURL {
                    entry["url"] = desiredURL
                    changed = true
                }
            }

            if var nestedHooks = entry["hooks"] as? [[String: Any]] {
                for index in nestedHooks.indices {
                    guard let url = nestedHooks[index]["url"] as? String,
                          isManagedPermissionHookURL(url) else {
                        continue
                    }

                    found = true
                    if url != desiredURL {
                        nestedHooks[index]["url"] = desiredURL
                        changed = true
                    }
                }
                entry["hooks"] = nestedHooks
            }

            return entry
        }

        return (updatedEntries, found, changed)
    }

    private func reconcileUnsupportedVersionedHooks(
        in hooks: [String: Any],
        supportedVersionedEvents: [String]
    ) -> (hooks: [String: Any], removed: Int) {
        let supported = Set(supportedVersionedEvents)
        var hooks = hooks
        var removed = 0

        for hook in versionedHooks where !supported.contains(hook.eventName) {
            guard let existingEntries = hooks[hook.eventName] else {
                continue
            }

            let entries = normalizedEntries(from: existingEntries)
            let filtered = removeManagedHooks(from: entries, eventName: hook.eventName)
            removed += filtered.removed

            if filtered.entries.isEmpty {
                hooks.removeValue(forKey: hook.eventName)
            } else {
                hooks[hook.eventName] = filtered.entries
            }
        }

        return (hooks, removed)
    }

    private func removeManagedHooks(
        from entries: [[String: Any]],
        eventName: String
    ) -> (entries: [[String: Any]], removed: Int) {
        var removed = 0
        var nextEntries: [[String: Any]] = []

        for entry in entries {
            var entry = entry

            if let command = entry["command"] as? String,
               isManagedHookCommand(command, eventName: eventName) {
                removed += 1
                continue
            }

            if var nestedHooks = entry["hooks"] as? [[String: Any]] {
                nestedHooks.removeAll { nested in
                    guard let command = nested["command"] as? String else {
                        return false
                    }

                    let shouldRemove = isManagedHookCommand(command, eventName: eventName)
                    if shouldRemove {
                        removed += 1
                    }
                    return shouldRemove
                }

                if nestedHooks.isEmpty, entry["command"] == nil {
                    continue
                }

                entry["hooks"] = nestedHooks
            }

            nextEntries.append(entry)
        }

        return (nextEntries, removed)
    }

    private func isManagedHookCommand(_ command: String, eventName: String) -> Bool {
        command.contains("AgentBridge") && command.contains("--claude-hook \(eventName)")
    }

    private func isManagedPermissionHookURL(_ url: String) -> Bool {
        url.contains("127.0.0.1") && url.contains(permissionPath)
    }
}
