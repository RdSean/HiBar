//
//  HiBarTests.swift
//  HiBarTests
//
//  Created by sean lee on 2025/12/22.
//

import XCTest
@testable import HiBar

final class HiBarTests: XCTestCase {
    func testAgentStatusStoreBuildsMenuBarStatusTextFromDominantSession() throws {
        let store = AgentStatusStore()

        store.apply(
            snapshot: BridgeStateSnapshot(
                sessions: [
                    BridgeSessionSnapshot(
                        source: .codex,
                        sessionID: "session-1",
                        state: .working,
                        updatedAt: Date(timeIntervalSince1970: 500),
                        cwd: "/tmp/project",
                        sourcePID: nil,
                        agentPID: nil,
                        editor: nil,
                        supportsFocus: false
                    )
                ],
                helperStatus: .connected,
                pendingPermissionRequest: nil,
                generatedAt: Date(timeIntervalSince1970: 600)
            )
        )

        XCTAssertEqual(store.menuBarStatusText, "Codex Working")
    }

    func testAgentStatusStoreBuildsBridgeReadyMenuTextWhenConnectedWithoutSessions() throws {
        let store = AgentStatusStore()

        store.apply(
            snapshot: BridgeStateSnapshot(
                sessions: [],
                helperStatus: .connected,
                pendingPermissionRequest: nil,
                generatedAt: Date(timeIntervalSince1970: 700)
            )
        )

        XCTAssertEqual(store.menuBarStatusText, "Bridge Ready")
    }

    func testAgentStatusStoreBuildsAgentDebugLines() throws {
        let store = AgentStatusStore(nowProvider: { Date(timeIntervalSince1970: 801) })

        store.apply(
            snapshot: BridgeStateSnapshot(
                sessions: [
                    BridgeSessionSnapshot(
                        source: .claude,
                        sessionID: "session-2",
                        state: .attention,
                        updatedAt: Date(timeIntervalSince1970: 800),
                        cwd: "/tmp/claude-project",
                        sourcePID: 42,
                        agentPID: nil,
                        editor: "Cursor",
                        supportsFocus: true
                    )
                ],
                helperStatus: .connected,
                pendingPermissionRequest: PendingPermissionRequest(
                    id: "perm-1",
                    toolName: "Bash",
                    commandPreview: "git status"
                ),
                generatedAt: Date(timeIntervalSince1970: 900)
            )
        )

        XCTAssertEqual(
            store.agentDebugLines,
            [
                "Bridge: Connected",
                "Session: Claude / Attention",
                "Path: /tmp/claude-project",
                "Approval: Bash · git status"
            ]
        )
    }

    func testAgentStatusStoreTracksMultiplePendingPermissionRequests() throws {
        let store = AgentStatusStore()
        let requests = [
            PendingPermissionRequest(
                id: "perm-1",
                toolName: "Bash",
                commandPreview: "git status"
            ),
            PendingPermissionRequest(
                id: "perm-2",
                toolName: "Read",
                commandPreview: "/tmp/file.txt"
            )
        ]

        store.apply(
            snapshot: BridgeStateSnapshot(
                sessions: [],
                helperStatus: .connected,
                pendingPermissionRequests: requests,
                generatedAt: Date(timeIntervalSince1970: 950)
            )
        )

        XCTAssertEqual(store.pendingPermissionRequests, requests)
        XCTAssertEqual(store.pendingPermissionRequest, requests.first)
    }

    func testAgentStatusStoreSortsSessionsByMostRecentUpdate() throws {
        let store = AgentStatusStore()
        let older = Date(timeIntervalSince1970: 100)
        let newer = Date(timeIntervalSince1970: 200)

        store.apply(
            session: AgentSession(
                source: .claude,
                sessionID: "older",
                state: .working,
                updatedAt: older,
                cwd: "/tmp/older",
                sourcePID: 1001,
                agentPID: 2001,
                editor: "code"
            )
        )
        store.apply(
            session: AgentSession(
                source: .codex,
                sessionID: "newer",
                state: .thinking,
                updatedAt: newer,
                cwd: "/tmp/newer",
                sourcePID: nil,
                agentPID: nil,
                editor: nil
            )
        )

        XCTAssertEqual(store.sessions.map(\.sessionID), ["newer", "older"])
    }

    func testAgentStatusStoreUsesHigherPriorityDisplayState() throws {
        let store = AgentStatusStore()

        store.apply(
            session: AgentSession(
                source: .claude,
                sessionID: "working",
                state: .working,
                updatedAt: Date(timeIntervalSince1970: 300),
                cwd: nil,
                sourcePID: 123,
                agentPID: 456,
                editor: nil
            )
        )
        store.apply(
            session: AgentSession(
                source: .codex,
                sessionID: "error",
                state: .error,
                updatedAt: Date(timeIntervalSince1970: 200),
                cwd: nil,
                sourcePID: nil,
                agentPID: nil,
                editor: nil
            )
        )

        XCTAssertEqual(store.dominantDisplayState, .error)
        XCTAssertEqual(store.dominantSession?.sessionID, "error")
    }

    func testAgentSessionDisablesFocusWhenPidMetadataIsMissing() throws {
        let missingPID = AgentSession(
            source: .codex,
            sessionID: "codex-no-pid",
            state: .working,
            updatedAt: Date(),
            cwd: nil,
            sourcePID: nil,
            agentPID: nil,
            editor: nil
        )
        let withPID = AgentSession(
            source: .claude,
            sessionID: "claude-pid",
            state: .working,
            updatedAt: Date(),
            cwd: nil,
            sourcePID: 321,
            agentPID: nil,
            editor: nil
        )

        XCTAssertFalse(missingPID.supportsFocus)
        XCTAssertTrue(withPID.supportsFocus)
    }

    func testDesktopPetStateUsesIdleFollowSvgWhenConnectedWithoutSessions() throws {
        let store = AgentStatusStore()
        store.apply(
            snapshot: BridgeStateSnapshot(
                sessions: [],
                helperStatus: .connected,
                pendingPermissionRequest: nil,
                generatedAt: Date(timeIntervalSince1970: 1_001)
            )
        )

        let petState = DesktopPetState(statusStore: store)

        XCTAssertEqual(petState.state, .idle)
        XCTAssertEqual(petState.svgName, "clawd-idle-follow.svg")
        XCTAssertTrue(petState.tracksEyes)
    }

    func testDesktopPetStateUsesIdleOverrideSvgAndDisablesEyeTracking() throws {
        let store = AgentStatusStore()
        store.apply(
            snapshot: BridgeStateSnapshot(
                sessions: [],
                helperStatus: .connected,
                pendingPermissionRequest: nil,
                generatedAt: Date(timeIntervalSince1970: 1_010)
            )
        )

        let petState = DesktopPetState(
            statusStore: store,
            idleSVGOverride: "clawd-idle-reading.svg"
        )

        XCTAssertEqual(petState.state, .idle)
        XCTAssertEqual(petState.svgName, "clawd-idle-reading.svg")
        XCTAssertFalse(petState.tracksEyes)
    }

    func testDesktopPetStateUsesIdleOverrideSvgWhenDominantSessionIsIdle() throws {
        let store = AgentStatusStore()
        store.apply(
            snapshot: BridgeStateSnapshot(
                sessions: [
                    BridgeSessionSnapshot(
                        source: .claude,
                        sessionID: "idle-session",
                        state: .idle,
                        updatedAt: Date(timeIntervalSince1970: 1_020),
                        cwd: "/tmp/idle-session",
                        sourcePID: 91,
                        agentPID: nil,
                        editor: "Cursor",
                        supportsFocus: true
                    )
                ],
                helperStatus: .connected,
                pendingPermissionRequest: nil,
                generatedAt: Date(timeIntervalSince1970: 1_021)
            )
        )

        let petState = DesktopPetState(
            statusStore: store,
            idleSVGOverride: "clawd-working-debugger.svg"
        )

        XCTAssertEqual(petState.state, .idle)
        XCTAssertEqual(petState.svgName, "clawd-working-debugger.svg")
        XCTAssertFalse(petState.tracksEyes)
    }

    func testDesktopPetStateUsesWorkingTypingSvgForSingleActiveSession() throws {
        let store = AgentStatusStore()
        store.apply(
            snapshot: BridgeStateSnapshot(
                sessions: [
                    BridgeSessionSnapshot(
                        source: .codex,
                        sessionID: "focus-session",
                        state: .working,
                        updatedAt: Date(timeIntervalSince1970: 1_200),
                        cwd: "/tmp/focused",
                        sourcePID: 88,
                        agentPID: nil,
                        editor: nil,
                        supportsFocus: true
                    )
                ],
                helperStatus: .connected,
                pendingPermissionRequest: nil,
                generatedAt: Date(timeIntervalSince1970: 1_201)
            )
        )

        let petState = DesktopPetState(statusStore: store)

        XCTAssertEqual(petState.state, .working)
        XCTAssertEqual(petState.svgName, "clawd-working-typing.svg")
        XCTAssertFalse(petState.tracksEyes)
    }

    func testDesktopPetStateUsesWorkingJugglingSvgWhenTwoSessionsAreActive() throws {
        let store = AgentStatusStore()
        store.apply(
            snapshot: BridgeStateSnapshot(
                sessions: [
                    BridgeSessionSnapshot(
                        source: .claude,
                        sessionID: "primary-working",
                        state: .working,
                        updatedAt: Date(timeIntervalSince1970: 1_300),
                        cwd: "/tmp/primary",
                        sourcePID: nil,
                        agentPID: nil,
                        editor: nil,
                        supportsFocus: false
                    ),
                    BridgeSessionSnapshot(
                        source: .codex,
                        sessionID: "secondary-thinking",
                        state: .thinking,
                        updatedAt: Date(timeIntervalSince1970: 1_200),
                        cwd: "/tmp/secondary",
                        sourcePID: nil,
                        agentPID: nil,
                        editor: nil,
                        supportsFocus: false
                    )
                ],
                helperStatus: .connected,
                pendingPermissionRequest: nil,
                generatedAt: Date(timeIntervalSince1970: 1_301)
            )
        )

        let petState = DesktopPetState(statusStore: store)

        XCTAssertEqual(petState.state, .working)
        XCTAssertEqual(petState.svgName, "clawd-working-juggling.svg")
    }

    func testDesktopPetStateUsesWorkingBuildingSvgWhenThreeSessionsAreActive() throws {
        let store = AgentStatusStore()
        store.apply(
            snapshot: BridgeStateSnapshot(
                sessions: [
                    BridgeSessionSnapshot(
                        source: .claude,
                        sessionID: "primary-working",
                        state: .working,
                        updatedAt: Date(timeIntervalSince1970: 1_400),
                        cwd: nil,
                        sourcePID: nil,
                        agentPID: nil,
                        editor: nil,
                        supportsFocus: false
                    ),
                    BridgeSessionSnapshot(
                        source: .codex,
                        sessionID: "secondary-thinking",
                        state: .thinking,
                        updatedAt: Date(timeIntervalSince1970: 1_399),
                        cwd: nil,
                        sourcePID: nil,
                        agentPID: nil,
                        editor: nil,
                        supportsFocus: false
                    ),
                    BridgeSessionSnapshot(
                        source: .codex,
                        sessionID: "tertiary-juggling",
                        state: .juggling,
                        updatedAt: Date(timeIntervalSince1970: 1_398),
                        cwd: nil,
                        sourcePID: nil,
                        agentPID: nil,
                        editor: nil,
                        supportsFocus: false
                    )
                ],
                helperStatus: .connected,
                pendingPermissionRequest: nil,
                generatedAt: Date(timeIntervalSince1970: 1_401)
            )
        )

        let petState = DesktopPetState(statusStore: store)

        XCTAssertEqual(petState.state, .working)
        XCTAssertEqual(petState.svgName, "clawd-working-building.svg")
    }

    func testDesktopPetStateUsesConductingSvgForMultipleJugglingSessions() throws {
        let store = AgentStatusStore()
        store.apply(
            snapshot: BridgeStateSnapshot(
                sessions: [
                    BridgeSessionSnapshot(
                        source: .claude,
                        sessionID: "juggling-1",
                        state: .juggling,
                        updatedAt: Date(timeIntervalSince1970: 1_500),
                        cwd: nil,
                        sourcePID: nil,
                        agentPID: nil,
                        editor: nil,
                        supportsFocus: false
                    ),
                    BridgeSessionSnapshot(
                        source: .codex,
                        sessionID: "juggling-2",
                        state: .juggling,
                        updatedAt: Date(timeIntervalSince1970: 1_499),
                        cwd: nil,
                        sourcePID: nil,
                        agentPID: nil,
                        editor: nil,
                        supportsFocus: false
                    )
                ],
                helperStatus: .connected,
                pendingPermissionRequest: nil,
                generatedAt: Date(timeIntervalSince1970: 1_501)
            )
        )

        let petState = DesktopPetState(statusStore: store)

        XCTAssertEqual(petState.state, .juggling)
        XCTAssertEqual(petState.svgName, "clawd-working-conducting.svg")
    }

    func testDesktopPetStateUsesNotificationSvgForPendingApproval() throws {
        let store = AgentStatusStore()
        store.apply(
            snapshot: BridgeStateSnapshot(
                sessions: [],
                helperStatus: .connected,
                pendingPermissionRequest: PendingPermissionRequest(
                    id: "perm-9",
                    toolName: "Bash",
                    commandPreview: "rm -rf build"
                ),
                generatedAt: Date(timeIntervalSince1970: 1_600)
            )
        )

        let petState = DesktopPetState(statusStore: store)

        XCTAssertEqual(petState.state, .notification)
        XCTAssertEqual(petState.svgName, "clawd-notification.svg")
    }

    func testDesktopPetStateUsesSweepingSvgForTransientSweepingDisplay() throws {
        let store = AgentStatusStore(nowProvider: { Date(timeIntervalSince1970: 2_000) })
        store.apply(
            snapshot: BridgeStateSnapshot(
                sessions: [
                    BridgeSessionSnapshot(
                        source: .claude,
                        sessionID: "session-sweeping",
                        state: .sweeping,
                        updatedAt: Date(timeIntervalSince1970: 2_000),
                        cwd: "/tmp/compact",
                        sourcePID: nil,
                        agentPID: nil,
                        editor: nil,
                        supportsFocus: false
                    )
                ],
                helperStatus: .connected,
                pendingPermissionRequest: nil,
                generatedAt: Date(timeIntervalSince1970: 2_000)
            )
        )

        let petState = DesktopPetState(statusStore: store)

        XCTAssertEqual(petState.state, .sweeping)
        XCTAssertEqual(petState.svgName, "clawd-working-sweeping.svg")
        XCTAssertEqual(store.sessions.first?.state, .idle)
    }

    func testDesktopPetStateUsesSleepingSvgWhenBridgeIsDisconnected() throws {
        let store = AgentStatusStore()
        store.apply(
            snapshot: BridgeStateSnapshot(
                sessions: [],
                helperStatus: .disconnected,
                pendingPermissionRequest: nil,
                generatedAt: Date(timeIntervalSince1970: 1_700)
            )
        )

        let petState = DesktopPetState(statusStore: store)

        XCTAssertEqual(petState.state, .sleeping)
        XCTAssertEqual(petState.svgName, "clawd-sleeping.svg")
    }

    @MainActor
    func testDesktopPetViewExposesNonZeroFittingSize() throws {
        let view = DesktopPetView(frame: .zero)

        XCTAssertGreaterThan(view.fittingSize.width, 0)
        XCTAssertGreaterThan(view.fittingSize.height, 0)
    }

    func testDesktopPetViewBuildsSVGRegistryScriptFromResourceDirectory() throws {
        let testFileURL = URL(fileURLWithPath: #filePath)
        let projectRoot = testFileURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let resourceRoot = projectRoot
            .appendingPathComponent("HiBar", isDirectory: true)
            .appendingPathComponent("Resources", isDirectory: true)
            .appendingPathComponent("DesktopPet", isDirectory: true)

        let registry = try XCTUnwrap(
            DesktopPetView.loadSVGRegistry(resourceRoot: resourceRoot)
        )
        let scripts = DesktopPetView.makeSVGRegistryInjectionScripts(registry: registry)
        let script = try XCTUnwrap(scripts.joined(separator: "\n"))

        XCTAssertEqual(registry["clawd-idle-follow.svg"]?.contains("<svg"), true)
        XCTAssertEqual(registry["clawd-idle-reading.svg"]?.contains("<svg"), true)
        XCTAssertTrue(script.contains("window.desktopPetBeginSVGRegistry();"))
        XCTAssertTrue(script.contains("window.desktopPetAppendSVG("))
        XCTAssertTrue(script.contains("clawd-idle-follow.svg"))
        XCTAssertTrue(script.contains("window.desktopPetCommitSVGRegistry();"))
    }

    func testRandomIdleAnimationControllerStartsRandomAnimationAfterTwentySeconds() {
        let controller = DesktopPetIdleAnimationController(
            randomIndexProvider: { _ in 2 }
        )
        let start = Date(timeIntervalSince1970: 10_000)
        let cursor = CGPoint(x: 300, y: 400)

        _ = controller.update(
            now: start,
            cursorLocation: cursor,
            isEligibleForIdleAnimation: true
        )

        let animation = controller.update(
            now: start.addingTimeInterval(20),
            cursorLocation: cursor,
            isEligibleForIdleAnimation: true
        )

        XCTAssertEqual(animation, "clawd-idle-reading.svg")
    }

    func testRandomIdleAnimationControllerReturnsToFollowAfterDurationEnds() {
        let controller = DesktopPetIdleAnimationController(
            randomIndexProvider: { _ in 0 }
        )
        let start = Date(timeIntervalSince1970: 20_000)
        let cursor = CGPoint(x: 320, y: 420)

        _ = controller.update(
            now: start,
            cursorLocation: cursor,
            isEligibleForIdleAnimation: true
        )
        _ = controller.update(
            now: start.addingTimeInterval(20),
            cursorLocation: cursor,
            isEligibleForIdleAnimation: true
        )

        let idleSvg = controller.update(
            now: start.addingTimeInterval(27),
            cursorLocation: cursor,
            isEligibleForIdleAnimation: true
        )

        XCTAssertEqual(idleSvg, "clawd-idle-follow.svg")
    }

    func testRandomIdleAnimationControllerDoesNotReplayWithoutMouseMovement() {
        let controller = DesktopPetIdleAnimationController(
            randomIndexProvider: { _ in 1 }
        )
        let start = Date(timeIntervalSince1970: 30_000)
        let cursor = CGPoint(x: 340, y: 440)

        _ = controller.update(
            now: start,
            cursorLocation: cursor,
            isEligibleForIdleAnimation: true
        )
        _ = controller.update(
            now: start.addingTimeInterval(20),
            cursorLocation: cursor,
            isEligibleForIdleAnimation: true
        )
        _ = controller.update(
            now: start.addingTimeInterval(35),
            cursorLocation: cursor,
            isEligibleForIdleAnimation: true
        )

        let idleSvg = controller.update(
            now: start.addingTimeInterval(60),
            cursorLocation: cursor,
            isEligibleForIdleAnimation: true
        )

        XCTAssertEqual(idleSvg, "clawd-idle-follow.svg")
    }

    func testRandomIdleAnimationControllerResetsWhenMouseMoves() {
        let controller = DesktopPetIdleAnimationController(
            randomIndexProvider: { _ in 1 }
        )
        let start = Date(timeIntervalSince1970: 40_000)
        let firstCursor = CGPoint(x: 360, y: 460)
        let movedCursor = CGPoint(x: 390, y: 480)

        _ = controller.update(
            now: start,
            cursorLocation: firstCursor,
            isEligibleForIdleAnimation: true
        )
        _ = controller.update(
            now: start.addingTimeInterval(20),
            cursorLocation: firstCursor,
            isEligibleForIdleAnimation: true
        )

        let restored = controller.update(
            now: start.addingTimeInterval(21),
            cursorLocation: movedCursor,
            isEligibleForIdleAnimation: true
        )
        let replayed = controller.update(
            now: start.addingTimeInterval(41),
            cursorLocation: movedCursor,
            isEligibleForIdleAnimation: true
        )

        XCTAssertEqual(restored, "clawd-idle-follow.svg")
        XCTAssertEqual(replayed, "clawd-working-debugger.svg")
    }

    func testRandomIdleAnimationCanRunWhileDominantSessionIsIdle() {
        let store = AgentStatusStore()
        store.apply(
            snapshot: BridgeStateSnapshot(
                sessions: [
                    BridgeSessionSnapshot(
                        source: .claude,
                        sessionID: "idle-session",
                        state: .idle,
                        updatedAt: Date(timeIntervalSince1970: 5_000),
                        cwd: "/tmp/idle-session",
                        sourcePID: 101,
                        agentPID: nil,
                        editor: "Cursor",
                        supportsFocus: true
                    )
                ],
                helperStatus: .connected,
                pendingPermissionRequest: nil,
                generatedAt: Date(timeIntervalSince1970: 5_001)
            )
        )

        XCTAssertEqual(store.dominantDisplayState, .idle)
        XCTAssertNotNil(store.dominantSession)
        XCTAssertTrue(
            DesktopPetWindowController.shouldEnableRandomIdleAnimation(
                for: store,
                panelIsVisible: true
            )
        )
    }

    func testDesktopPetEyeOffsetMovesUpWhenCursorIsAbovePet() {
        let panelFrame = CGRect(x: 100, y: 100, width: 188, height: 132)
        let cursor = CGPoint(x: panelFrame.midX, y: panelFrame.maxY + 80)

        let offset = DesktopPetWindowController.computeEyeOffset(
            cursor: cursor,
            panelFrame: panelFrame
        )

        XCTAssertLessThan(offset.y, 0)
    }

    func testDesktopPetContextMenuAnchorTracksMousePositionInsidePetView() {
        let panelFrame = CGRect(x: 1200, y: 300, width: 200, height: 200)
        let cursor = CGPoint(x: 1268, y: 452)

        let anchor = DesktopPetWindowController.computeContextMenuAnchor(
            cursor: cursor,
            panelFrame: panelFrame,
            viewSize: panelFrame.size
        )

        XCTAssertEqual(anchor.x, 68, accuracy: 0.5)
        XCTAssertEqual(anchor.y, 152, accuracy: 0.5)
    }

    func testDesktopPetRendererAllowsInlineSvgAnimationStyles() throws {
        let testFileURL = URL(fileURLWithPath: #filePath)
        let projectRoot = testFileURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let indexHTML = projectRoot
            .appendingPathComponent("HiBar", isDirectory: true)
            .appendingPathComponent("Resources", isDirectory: true)
            .appendingPathComponent("DesktopPet", isDirectory: true)
            .appendingPathComponent("index.html")

        let html = try String(contentsOf: indexHTML, encoding: .utf8)

        XCTAssertTrue(html.contains("style-src 'self' 'unsafe-inline'"))
    }

    func testDesktopPetRendererPreservesDragReactionUntilPointerRelease() throws {
        let testFileURL = URL(fileURLWithPath: #filePath)
        let projectRoot = testFileURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let rendererJS = projectRoot
            .appendingPathComponent("HiBar", isDirectory: true)
            .appendingPathComponent("Resources", isDirectory: true)
            .appendingPathComponent("DesktopPet", isDirectory: true)
            .appendingPathComponent("renderer.js")

        let script = try String(contentsOf: rendererJS, encoding: .utf8)

        XCTAssertTrue(script.contains("if (isDragging || isDragReacting) {\n    return;\n  }"))
        XCTAssertTrue(script.contains("applyCurrentState();"))
    }

    func testDesktopPetRendererStartsNativeDragWhenDragReactionBegins() throws {
        let testFileURL = URL(fileURLWithPath: #filePath)
        let projectRoot = testFileURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let rendererJS = projectRoot
            .appendingPathComponent("HiBar", isDirectory: true)
            .appendingPathComponent("Resources", isDirectory: true)
            .appendingPathComponent("DesktopPet", isDirectory: true)
            .appendingPathComponent("renderer.js")

        let script = try String(contentsOf: rendererJS, encoding: .utf8)

        XCTAssertTrue(script.contains("postMessage(\"beginNativeDrag\")"))
        XCTAssertTrue(script.contains("postMessage(\"endNativeDrag\")"))
    }

    func testDesktopPetRendererUsesInjectedSVGRegistryInsteadOfLocalFetch() throws {
        let testFileURL = URL(fileURLWithPath: #filePath)
        let projectRoot = testFileURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let rendererJS = projectRoot
            .appendingPathComponent("HiBar", isDirectory: true)
            .appendingPathComponent("Resources", isDirectory: true)
            .appendingPathComponent("DesktopPet", isDirectory: true)
            .appendingPathComponent("renderer.js")

        let script = try String(contentsOf: rendererJS, encoding: .utf8)

        XCTAssertTrue(script.contains("const svgMarkupCache = new Map();"))
        XCTAssertTrue(script.contains("window.desktopPetAppendSVG = (name, markup) =>"))
        XCTAssertTrue(script.contains("throw new Error(`Missing injected SVG: ${svgFile}`)"))
        XCTAssertTrue(script.contains("new DOMParser()"))
        XCTAssertFalse(script.contains("fetch(`svg/${svgFile}`)"))
    }

    @MainActor
    func testDesktopPetPanelDoesNotConstrainFrameRect() throws {
        let panel = DesktopPetPanel(
            contentRect: CGRect(x: 0, y: 0, width: 200, height: 200),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        let frame = CGRect(x: 100, y: 950, width: 200, height: 200)

        let resolved = panel.constrainFrameRect(frame, to: NSScreen.main)

        XCTAssertEqual(resolved.origin.x, frame.origin.x)
        XCTAssertEqual(resolved.origin.y, frame.origin.y)
        XCTAssertEqual(resolved.size.width, frame.size.width)
        XCTAssertEqual(resolved.size.height, frame.size.height)
    }

    @MainActor
    func testDesktopPetDragEndPreservesDraggedWindowPosition() throws {
        let defaults = UserDefaults(suiteName: #function)!
        defaults.removePersistentDomain(forName: #function)
        let controller = DesktopPetWindowController(appState: AppState(), userDefaults: defaults)
        controller.show()

        let panel = try XCTUnwrap(privateValue(named: "panel", in: controller) as? NSPanel)
        let petView = try XCTUnwrap(privateValue(named: "petView", in: controller) as? DesktopPetView)

        let draggedOrigin = NSPoint(x: 1600, y: 200)
        panel.setFrameOrigin(draggedOrigin)

        petView.onDragEnd?()

        XCTAssertEqual(panel.frame.origin.x, draggedOrigin.x)
        XCTAssertEqual(panel.frame.origin.y, draggedOrigin.y)
        XCTAssertEqual(defaults.double(forKey: "desktopPet.origin.x"), draggedOrigin.x)
        XCTAssertEqual(defaults.double(forKey: "desktopPet.origin.y"), draggedOrigin.y)

        controller.hide()
    }

    @MainActor
    func testDesktopPetRestoresPersistedPositionOnNextLaunch() throws {
        let defaults = UserDefaults(suiteName: #function)!
        defaults.removePersistentDomain(forName: #function)
        let visibleFrame = try XCTUnwrap(NSScreen.main?.visibleFrame)
        let expectedOrigin = NSPoint(
            x: visibleFrame.minX + 80,
            y: visibleFrame.minY + 120
        )
        defaults.set(expectedOrigin.x, forKey: "desktopPet.origin.x")
        defaults.set(expectedOrigin.y, forKey: "desktopPet.origin.y")

        let controller = DesktopPetWindowController(appState: AppState(), userDefaults: defaults)
        controller.show()

        let panel = try XCTUnwrap(privateValue(named: "panel", in: controller) as? NSPanel)

        XCTAssertEqual(panel.frame.origin.x, expectedOrigin.x)
        XCTAssertEqual(panel.frame.origin.y, expectedOrigin.y)

        controller.hide()
    }

    @MainActor
    func testDesktopPetDefaultsToSmallSize() throws {
        let defaults = UserDefaults(suiteName: #function)!
        defaults.removePersistentDomain(forName: #function)

        let controller = DesktopPetWindowController(appState: AppState(), userDefaults: defaults)
        controller.show()

        let panel = try XCTUnwrap(privateValue(named: "panel", in: controller) as? NSPanel)

        XCTAssertEqual(controller.selectedSize, .s)
        XCTAssertEqual(panel.frame.size.width, 200, accuracy: 0.5)
        XCTAssertEqual(panel.frame.size.height, 200, accuracy: 0.5)

        controller.hide()
    }

    @MainActor
    func testDesktopPetPersistsSelectedSizeWhenResized() throws {
        let defaults = UserDefaults(suiteName: #function)!
        defaults.removePersistentDomain(forName: #function)

        let controller = DesktopPetWindowController(appState: AppState(), userDefaults: defaults)
        controller.show()
        controller.setSize(.l)

        let panel = try XCTUnwrap(privateValue(named: "panel", in: controller) as? NSPanel)

        XCTAssertEqual(controller.selectedSize, .l)
        XCTAssertEqual(panel.frame.size.width, 360, accuracy: 0.5)
        XCTAssertEqual(panel.frame.size.height, 360, accuracy: 0.5)
        XCTAssertEqual(defaults.string(forKey: "desktopPet.size"), DesktopPetSize.l.rawValue)

        controller.hide()
    }

    @MainActor
    func testDesktopPetRestoresPersistedSizeOnNextLaunch() throws {
        let defaults = UserDefaults(suiteName: #function)!
        defaults.removePersistentDomain(forName: #function)
        defaults.set(DesktopPetSize.m.rawValue, forKey: "desktopPet.size")

        let controller = DesktopPetWindowController(appState: AppState(), userDefaults: defaults)
        controller.show()

        let panel = try XCTUnwrap(privateValue(named: "panel", in: controller) as? NSPanel)

        XCTAssertEqual(controller.selectedSize, .m)
        XCTAssertEqual(panel.frame.size.width, 280, accuracy: 0.5)
        XCTAssertEqual(panel.frame.size.height, 280, accuracy: 0.5)

        controller.hide()
    }

    @MainActor
    func testPermissionBubbleManagerSyncsVisibleRequestIDs() {
        let manager = PermissionBubbleManager(onDecision: { _, _ in })
        let requests = [
            PendingPermissionRequest(
                id: "perm-1",
                toolName: "Bash",
                commandPreview: "git status"
            ),
            PendingPermissionRequest(
                id: "perm-2",
                toolName: "Read",
                commandPreview: "/tmp/file.txt"
            )
        ]
        let visibleFrame = CGRect(x: 0, y: 0, width: 1440, height: 900)

        manager.sync(requests: requests, visibleFrame: visibleFrame)
        XCTAssertEqual(manager.activeRequestIDs, ["perm-1", "perm-2"])

        manager.sync(requests: [requests[1]], visibleFrame: visibleFrame)
        XCTAssertEqual(manager.activeRequestIDs, ["perm-2"])
    }

    func testBubbleVisibleFramePrefersPetScreenOverMouseScreen() {
        let petVisibleFrame = CGRect(x: 1440, y: 0, width: 1440, height: 900)
        let mouseLocation = CGPoint(x: 400, y: 400)
        let screens: [BubbleScreen] = [
            BubbleScreen(
                frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
                visibleFrame: CGRect(x: 0, y: 0, width: 1440, height: 860)
            ),
            BubbleScreen(
                frame: CGRect(x: 1440, y: 0, width: 1440, height: 900),
                visibleFrame: petVisibleFrame
            )
        ]

        let resolved = AppDelegate.bubbleVisibleFrame(
            petVisibleFrame: petVisibleFrame,
            mouseLocation: mouseLocation,
            screens: screens
        )

        XCTAssertEqual(resolved, petVisibleFrame)
    }

    func testDesktopPetTargetVisibleFramePrefersCursorScreenDuringCrossDisplayDrag() {
        let leftScreen = DesktopPetScreen(
            frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
            visibleFrame: CGRect(x: 0, y: 0, width: 1440, height: 860)
        )
        let rightScreen = DesktopPetScreen(
            frame: CGRect(x: 1440, y: 0, width: 1440, height: 900),
            visibleFrame: CGRect(x: 1440, y: 0, width: 1440, height: 860)
        )

        let resolved = DesktopPetWindowController.targetVisibleFrame(
            proposedOrigin: CGPoint(x: 1245, y: 80),
            size: CGSize(width: 200, height: 200),
            cursorLocation: CGPoint(x: 1600, y: 200),
            currentVisibleFrame: leftScreen.visibleFrame,
            screens: [leftScreen, rightScreen]
        )

        XCTAssertEqual(resolved, rightScreen.visibleFrame)
    }

    func testDesktopPetClampedOriginSnapsToTopWhenCursorReachesScreenEdge() {
        let visibleFrame = CGRect(x: 0, y: 0, width: 1440, height: 900)

        let resolved = DesktopPetWindowController.clampedOrigin(
            proposedOrigin: CGPoint(x: 300, y: 560),
            size: CGSize(width: 200, height: 200),
            visibleFrame: visibleFrame,
            currentOrigin: CGPoint(x: 300, y: 500),
            cursorLocation: CGPoint(x: 420, y: 892)
        )

        XCTAssertEqual(resolved.y, visibleFrame.maxY - 200)
    }

    func testDesktopPetDraggedOriginUsesAbsoluteCursorDeltaToReachTopEdge() {
        let visibleFrame = CGRect(x: 0, y: 0, width: 1440, height: 900)

        let resolved = DesktopPetWindowController.draggedOrigin(
            startOrigin: CGPoint(x: 300, y: 120),
            startCursorLocation: CGPoint(x: 410, y: 270),
            currentCursorLocation: CGPoint(x: 410, y: 900),
            size: CGSize(width: 200, height: 200),
            visibleFrame: visibleFrame
        )

        XCTAssertEqual(resolved.x, 300, accuracy: 0.5)
        XCTAssertEqual(resolved.y, visibleFrame.maxY - 200, accuracy: 0.5)
    }

    func testDesktopPetDefersRendererDragEndWhileLeftMouseButtonIsStillPressed() {
        XCTAssertFalse(
            DesktopPetWindowController.shouldFinishNativeDrag(
                requestedByRenderer: true,
                pressedMouseButtons: 1
            )
        )
        XCTAssertTrue(
            DesktopPetWindowController.shouldFinishNativeDrag(
                requestedByRenderer: true,
                pressedMouseButtons: 0
            )
        )
        XCTAssertTrue(
            DesktopPetWindowController.shouldFinishNativeDrag(
                requestedByRenderer: false,
                pressedMouseButtons: 1
            )
        )
    }

    func testDesktopPetMovementBoundsMirrorOriginalClampMargins() {
        let screen = DesktopPetScreen(
            frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            visibleFrame: CGRect(x: 0, y: 0, width: 1512, height: 894)
        )

        let size = CGSize(width: 200, height: 200)
        let movementBounds = DesktopPetWindowController.movementBounds(for: screen, size: size)

        XCTAssertEqual(movementBounds.minX, screen.visibleFrame.minX - 50, accuracy: 0.5)
        XCTAssertEqual(movementBounds.maxX, screen.visibleFrame.maxX + 50, accuracy: 0.5)
        XCTAssertEqual(movementBounds.minY, screen.visibleFrame.minY - 8, accuracy: 0.5)
        XCTAssertEqual(movementBounds.maxY, screen.visibleFrame.maxY + 120, accuracy: 0.5)
    }

    func testPermissionBubbleManagerStacksRequestsUpwardFromBottomRight() {
        let requests = [
            PendingPermissionRequest(
                id: "perm-1",
                toolName: "Bash",
                commandPreview: "git status"
            ),
            PendingPermissionRequest(
                id: "perm-2",
                toolName: "Read",
                commandPreview: "/tmp/file.txt"
            )
        ]
        let visibleFrame = CGRect(x: 100, y: 50, width: 1200, height: 800)

        let frames = PermissionBubbleManager.stackedFrames(
            for: requests,
            visibleFrame: visibleFrame
        )

        let topFrame = frames["perm-1"]
        let bottomFrame = frames["perm-2"]

        XCTAssertNotNil(topFrame)
        XCTAssertNotNil(bottomFrame)
        XCTAssertEqual(
            bottomFrame?.maxX,
            visibleFrame.maxX - PermissionBubbleManager.LayoutMetrics.default.margin
        )
        XCTAssertLessThan(topFrame?.minY ?? .zero, bottomFrame?.minY ?? .zero)
    }

    func testPermissionBubbleManagerAnchorsBubbleBelowPetWhenSpaceAllows() {
        let requests = [
            PendingPermissionRequest(
                id: "perm-1",
                toolName: "Edit",
                commandPreview: "/tmp/file.txt"
            )
        ]
        let visibleFrame = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let petFrame = CGRect(x: 900, y: 500, width: 200, height: 200)

        let frames = PermissionBubbleManager.stackedFrames(
            for: requests,
            visibleFrame: visibleFrame,
            petFrame: petFrame
        )

        let bubbleFrame = frames["perm-1"]
        XCTAssertNotNil(bubbleFrame)
        XCTAssertEqual(
            bubbleFrame?.maxY,
            petFrame.minY - PermissionBubbleManager.LayoutMetrics.default.petGap
        )
        XCTAssertEqual(
            bubbleFrame?.midX ?? .zero,
            petFrame.midX,
            accuracy: 0.5
        )
    }

    func testPermissionBubbleManagerFallsBackAbovePetWhenBelowWouldLeaveScreen() {
        let requests = [
            PendingPermissionRequest(
                id: "perm-1",
                toolName: "Edit",
                commandPreview: "/tmp/file.txt"
            )
        ]
        let visibleFrame = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let petFrame = CGRect(x: 1080, y: 20, width: 200, height: 200)

        let frames = PermissionBubbleManager.stackedFrames(
            for: requests,
            visibleFrame: visibleFrame,
            petFrame: petFrame
        )

        let bubbleFrame = frames["perm-1"]
        XCTAssertNotNil(bubbleFrame)
        XCTAssertEqual(
            bubbleFrame?.minY,
            petFrame.maxY + PermissionBubbleManager.LayoutMetrics.default.petGap
        )
    }

    @MainActor
    func testPermissionBubbleManagerUsesVisualEffectPanelContentView() {
        let manager = PermissionBubbleManager(onDecision: { _, _ in })
        let request = PendingPermissionRequest(
            id: "perm-1",
            toolName: "Bash",
            commandPreview: "git status"
        )

        manager.sync(
            requests: [request],
            visibleFrame: CGRect(x: 0, y: 0, width: 1440, height: 900)
        )

        let panels = try? XCTUnwrap(
            privateValue(named: "panelsByRequestID", in: manager) as? [String: NSPanel]
        )
        let panel = try? XCTUnwrap(panels?["perm-1"])
        XCTAssertTrue(panel?.contentView is NSView)
        XCTAssertEqual(panel?.backgroundColor, .clear)
        XCTAssertEqual(panel?.hasShadow, false)
        let contentView = try? XCTUnwrap(panel?.contentView)
        let materialView = contentView?.subviews.first as? NSVisualEffectView
        XCTAssertNotNil(materialView)
        XCTAssertEqual(materialView?.material, .popover)
        XCTAssertNotNil(materialView?.layer?.mask)

        manager.closeAll()
    }

    private func privateValue(named name: String, in target: Any) -> Any? {
        Mirror(reflecting: target).children.first { $0.label == name }?.value
    }
}
