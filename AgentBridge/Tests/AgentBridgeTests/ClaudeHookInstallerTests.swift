import XCTest
@testable import AgentBridge

final class ClaudeHookInstallerTests: XCTestCase {
    func testInstallAddsClaudeHooksAndPreservesExistingConfig() throws {
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: rootURL, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: rootURL) }

        let settingsURL = rootURL.appendingPathComponent("settings.json")
        let existingConfig = """
        {
          "theme": "dark",
          "hooks": {
            "SessionStart": [
              {
                "matcher": "existing",
                "hooks": [
                  {
                    "type": "command",
                    "command": "echo hello"
                  }
                ]
              }
            ]
          }
        }
        """
        try existingConfig.write(to: settingsURL, atomically: true, encoding: .utf8)

        let installer = ClaudeHookInstaller(
            settingsURL: settingsURL,
            helperExecutablePath: "/Applications/HiBar.app/Contents/Helpers/AgentBridge"
        )

        let result = try installer.install()
        let object = try XCTUnwrap(
            JSONSerialization.jsonObject(
                with: try Data(contentsOf: settingsURL)
            ) as? [String: Any]
        )
        let hooks = try XCTUnwrap(object["hooks"] as? [String: Any])
        let sessionStart = try XCTUnwrap(hooks["SessionStart"] as? [[String: Any]])
        let userPromptSubmit = try XCTUnwrap(hooks["UserPromptSubmit"] as? [[String: Any]])

        XCTAssertGreaterThan(result.added, 0)
        XCTAssertEqual(object["theme"] as? String, "dark")
        XCTAssertEqual(sessionStart.count, 2)
        XCTAssertEqual(userPromptSubmit.count, 1)
    }

    func testInstallSkipsAlreadyRegisteredHooks() throws {
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: rootURL, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: rootURL) }

        let settingsURL = rootURL.appendingPathComponent("settings.json")
        let existingConfig = """
        {
          "hooks": {
            "SessionStart": [
              {
                "matcher": "",
                "hooks": [
                  {
                    "type": "command",
                    "command": "\\\"/Applications/HiBar.app/Contents/Helpers/AgentBridge\\\" --claude-hook SessionStart"
                  }
                ]
              }
            ]
          }
        }
        """
        try existingConfig.write(to: settingsURL, atomically: true, encoding: .utf8)

        let installer = ClaudeHookInstaller(
            settingsURL: settingsURL,
            helperExecutablePath: "/Applications/HiBar.app/Contents/Helpers/AgentBridge"
        )

        let result = try installer.install()
        let object = try XCTUnwrap(
            JSONSerialization.jsonObject(
                with: try Data(contentsOf: settingsURL)
            ) as? [String: Any]
        )
        let hooks = try XCTUnwrap(object["hooks"] as? [String: Any])
        let sessionStart = try XCTUnwrap(hooks["SessionStart"] as? [[String: Any]])

        XCTAssertGreaterThan(result.skipped, 0)
        XCTAssertEqual(sessionStart.count, 1)
    }

    func testInstallUpdatesStaleHelperPathWhenExistingCommandUsesOldAgentBridgePath() throws {
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: rootURL, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: rootURL) }

        let settingsURL = rootURL.appendingPathComponent("settings.json")
        let existingConfig = """
        {
          "hooks": {
            "Stop": [
              {
                "matcher": "",
                "hooks": [
                  {
                    "type": "command",
                    "command": "\\\"/old/path/AgentBridge\\\" --claude-hook Stop"
                  }
                ]
              }
            ]
          }
        }
        """
        try existingConfig.write(to: settingsURL, atomically: true, encoding: .utf8)

        let installer = ClaudeHookInstaller(
            settingsURL: settingsURL,
            helperExecutablePath: "/Applications/HiBar.app/Contents/Helpers/AgentBridge",
            versionInfoProvider: {
                ClaudeVersionInfo(version: "2.1.78", source: "test", status: .known)
            }
        )

        let result = try installer.install()
        let object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: try Data(contentsOf: settingsURL)) as? [String: Any]
        )
        let hooks = try XCTUnwrap(object["hooks"] as? [String: Any])
        let stopEntries = try XCTUnwrap(hooks["Stop"] as? [[String: Any]])
        let commands = commandHooks(in: stopEntries)

        XCTAssertEqual(result.updated, 1)
        XCTAssertEqual(commands.count, 1)
        XCTAssertEqual(
            commands.first,
            "\"/Applications/HiBar.app/Contents/Helpers/AgentBridge\" --claude-hook Stop"
        )
    }

    func testInstallAddsVersionedHooksWhenClaudeVersionSupportsThem() throws {
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: rootURL, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: rootURL) }

        let settingsURL = rootURL.appendingPathComponent("settings.json")
        let installer = ClaudeHookInstaller(
            settingsURL: settingsURL,
            helperExecutablePath: "/Applications/HiBar.app/Contents/Helpers/AgentBridge",
            versionInfoProvider: {
                ClaudeVersionInfo(version: "2.1.78", source: "test", status: .known)
            }
        )

        let result = try installer.install()
        let object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: try Data(contentsOf: settingsURL)) as? [String: Any]
        )
        let hooks = try XCTUnwrap(object["hooks"] as? [String: Any])

        XCTAssertEqual(result.versionStatus, .known)
        XCTAssertEqual(result.version, "2.1.78")
        XCTAssertNotNil(hooks["PreCompact"])
        XCTAssertNotNil(hooks["PostCompact"])
        XCTAssertNotNil(hooks["StopFailure"])
    }

    func testInstallSkipsVersionedHooksWhenClaudeVersionIsUnknown() throws {
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: rootURL, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: rootURL) }

        let settingsURL = rootURL.appendingPathComponent("settings.json")
        let installer = ClaudeHookInstaller(
            settingsURL: settingsURL,
            helperExecutablePath: "/Applications/HiBar.app/Contents/Helpers/AgentBridge",
            versionInfoProvider: {
                ClaudeVersionInfo(version: nil, source: nil, status: .unknown)
            }
        )

        let result = try installer.install()
        let object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: try Data(contentsOf: settingsURL)) as? [String: Any]
        )
        let hooks = try XCTUnwrap(object["hooks"] as? [String: Any])

        XCTAssertEqual(result.versionStatus, .unknown)
        XCTAssertNil(hooks["PreCompact"])
        XCTAssertNil(hooks["PostCompact"])
        XCTAssertNil(hooks["StopFailure"])
    }

    func testInstallAddsPermissionRequestHTTPHook() throws {
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: rootURL, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: rootURL) }

        let settingsURL = rootURL.appendingPathComponent("settings.json")
        let installer = ClaudeHookInstaller(
            settingsURL: settingsURL,
            helperExecutablePath: "/Applications/HiBar.app/Contents/Helpers/AgentBridge",
            permissionServerURL: URL(string: "http://127.0.0.1:44556/permission")!
        )

        _ = try installer.install()
        let object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: try Data(contentsOf: settingsURL)) as? [String: Any]
        )
        let hooks = try XCTUnwrap(object["hooks"] as? [String: Any])
        let permissionEntries = try XCTUnwrap(hooks["PermissionRequest"] as? [[String: Any]])

        XCTAssertEqual(httpHookURLs(in: permissionEntries), ["http://127.0.0.1:44556/permission"])
    }

    func testInstallUpdatesStalePermissionRequestHTTPHookURL() throws {
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: rootURL, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: rootURL) }

        let settingsURL = rootURL.appendingPathComponent("settings.json")
        let existingConfig = """
        {
          "hooks": {
            "PermissionRequest": [
              {
                "matcher": "",
                "hooks": [
                  {
                    "type": "http",
                    "url": "http://127.0.0.1:23333/permission"
                  }
                ]
              }
            ]
          }
        }
        """
        try existingConfig.write(to: settingsURL, atomically: true, encoding: .utf8)

        let installer = ClaudeHookInstaller(
            settingsURL: settingsURL,
            helperExecutablePath: "/Applications/HiBar.app/Contents/Helpers/AgentBridge",
            permissionServerURL: URL(string: "http://127.0.0.1:44556/permission")!
        )

        let result = try installer.install()
        let object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: try Data(contentsOf: settingsURL)) as? [String: Any]
        )
        let hooks = try XCTUnwrap(object["hooks"] as? [String: Any])
        let permissionEntries = try XCTUnwrap(hooks["PermissionRequest"] as? [[String: Any]])

        XCTAssertEqual(result.updated, 1)
        XCTAssertEqual(httpHookURLs(in: permissionEntries), ["http://127.0.0.1:44556/permission"])
    }

    func testInstallRemovesUnsupportedVersionedHooksWhilePreservingThirdPartyEntries() throws {
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: rootURL, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: rootURL) }

        let settingsURL = rootURL.appendingPathComponent("settings.json")
        let existingConfig = """
        {
          "hooks": {
            "StopFailure": [
              {
                "matcher": "",
                "hooks": [
                  {
                    "type": "command",
                    "command": "\\\"/old/path/AgentBridge\\\" --claude-hook StopFailure"
                  }
                ]
              }
            ],
            "PreCompact": [
              {
                "matcher": "",
                "hooks": [
                  {
                    "type": "command",
                    "command": "node /tmp/third-party-hook.js PreCompact"
                  }
                ]
              }
            ]
          }
        }
        """
        try existingConfig.write(to: settingsURL, atomically: true, encoding: .utf8)

        let installer = ClaudeHookInstaller(
            settingsURL: settingsURL,
            helperExecutablePath: "/Applications/HiBar.app/Contents/Helpers/AgentBridge",
            versionInfoProvider: {
                ClaudeVersionInfo(version: "2.1.75", source: "test", status: .known)
            }
        )

        let result = try installer.install()
        let object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: try Data(contentsOf: settingsURL)) as? [String: Any]
        )
        let hooks = try XCTUnwrap(object["hooks"] as? [String: Any])
        let preCompact = try XCTUnwrap(hooks["PreCompact"] as? [[String: Any]])

        XCTAssertEqual(result.removed, 1)
        XCTAssertNil(hooks["StopFailure"])
        XCTAssertEqual(commandHooks(in: preCompact), ["node /tmp/third-party-hook.js PreCompact"])
    }

    func testClaudeVersionDetectorChecksMacAbsolutePathsBeforePathFallback() throws {
        var attemptedCommands: [String] = []
        let detector = ClaudeVersionDetector(
            homeDirectoryURL: URL(fileURLWithPath: "/Users/tester", isDirectory: true),
            runCommand: { executablePath, arguments in
                attemptedCommands.append(([executablePath] + arguments).joined(separator: " "))
                if executablePath == "/Users/tester/.claude/local/claude" {
                    return "Claude Code 2.1.78\n"
                }
                throw ClaudeVersionDetectorError.commandFailed
            }
        )

        let versionInfo = detector.detect()

        XCTAssertEqual(
            attemptedCommands,
            [
                "/Users/tester/.local/bin/claude --version",
                "/Users/tester/.claude/local/claude --version"
            ]
        )
        XCTAssertEqual(versionInfo.version, "2.1.78")
        XCTAssertEqual(versionInfo.source, "/Users/tester/.claude/local/claude")
        XCTAssertEqual(versionInfo.status, .known)
    }

    private func commandHooks(in entries: [[String: Any]]) -> [String] {
        var commands: [String] = []

        for entry in entries {
            if let command = entry["command"] as? String {
                commands.append(command)
            }

            if let nestedHooks = entry["hooks"] as? [[String: Any]] {
                for nested in nestedHooks {
                    if let command = nested["command"] as? String {
                        commands.append(command)
                    }
                }
            }
        }

        return commands
    }

    private func httpHookURLs(in entries: [[String: Any]]) -> [String] {
        var urls: [String] = []

        for entry in entries {
            if let url = entry["url"] as? String {
                urls.append(url)
            }

            if let nestedHooks = entry["hooks"] as? [[String: Any]] {
                for nested in nestedHooks {
                    if let url = nested["url"] as? String {
                        urls.append(url)
                    }
                }
            }
        }

        return urls
    }
}
