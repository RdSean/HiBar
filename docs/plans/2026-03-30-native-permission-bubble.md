# Native Permission Bubble Implementation Plan

> **For Claude:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task.

**Goal:** Build a native macOS permission bubble for Claude requests in HiBar, with a working end-to-end flow from Claude HTTP hook to HiBar `Allow / Deny` and automatic dismissal.

**Architecture:** Extend `AgentBridge` so Claude `PermissionRequest` arrives through a local HTTP hook endpoint, is stored as active bridge state, and is resolved through existing framed stdin commands from HiBar. On the app side, introduce a native `NSPanel` bubble manager that observes `pendingPermissionRequest`, shows a bottom-right card, and sends decisions back through the helper stdin pipe.

**Tech Stack:** Swift, Foundation networking, AppKit, SwiftUI, XCTest, local helper process pipes.

---

### Task 1: Lock hook installation behavior with tests

**Files:**
- Modify: `AgentBridge/Tests/AgentBridgeTests/ClaudeHookInstallerTests.swift`
- Modify: `AgentBridge/Sources/AgentBridge/Claude/ClaudeHookInstaller.swift`

**Step 1: Write the failing test**

Add tests for:
- `PermissionRequest` gets an HTTP hook entry
- stale `PermissionRequest` URL gets updated to the current helper endpoint
- non-HiBar third-party entries remain untouched

**Step 2: Run test to verify it fails**

Run: `swift test --package-path AgentBridge --filter ClaudeHookInstallerTests`

Expected: FAIL because the installer does not register or reconcile the HTTP hook yet.

**Step 3: Write minimal implementation**

- Add `PermissionRequest` HTTP hook support to `ClaudeHookInstaller`
- Reuse the existing safe merge/update logic pattern from command hooks
- Keep versioned command-hook cleanup behavior unchanged

**Step 4: Run test to verify it passes**

Run the same `swift test --package-path AgentBridge --filter ClaudeHookInstallerTests` command.

### Task 2: Lock permission request lifecycle with tests

**Files:**
- Modify: `AgentBridge/Tests/AgentBridgeTests/BridgeServerTests.swift`
- Modify: `AgentBridge/Tests/AgentBridgeTests/ClaudeHookReceiverTests.swift`
- Modify: `AgentBridge/Sources/AgentBridge/BridgeServer.swift`
- Modify: `AgentBridge/Sources/AgentBridge/Claude/ClaudeHookReceiver.swift`
- Modify: `AgentBridge/Sources/AgentBridge/main.swift`

**Step 1: Write the failing test**

Add tests for:
- bridge snapshot includes active `pendingPermissionRequest`
- resolving a permission decision clears the pending request
- Claude permission request can be auto-dismissed when the request ends externally

**Step 2: Run test to verify it fails**

Run: `swift test --package-path AgentBridge --filter BridgeServerTests`

Expected: FAIL because bridge snapshots always publish `pendingPermissionRequest: nil`.

**Step 3: Write minimal implementation**

- Add internal pending permission context storage to `AgentBridgeServer`
- Add a local HTTP permission listener for Claude hook requests
- Publish the current request through `BridgeStateSnapshot`
- Read framed bridge commands from stdin in the long-running helper process
- Resolve or deny pending requests safely on decision, disconnect, or shutdown

**Step 4: Run test to verify it passes**

Run: `swift test --package-path AgentBridge`

### Task 3: Lock native bubble behavior with tests

**Files:**
- Modify: `HiBarTests/HiBarTests.swift`
- Create: `HiBar/Controllers/PermissionBubbleManager.swift`
- Create: `HiBar/Views/Agent/PermissionBubblePanelView.swift`
- Modify: `HiBar/AppDelegate.swift`
- Modify: `HiBar.xcodeproj/project.pbxproj`

**Step 1: Write the failing test**

Add tests for:
- a shown permission request creates one visible bubble model
- removing the request closes the bubble
- bubble stacking frames place the newest request at the bottom-right

**Step 2: Run test to verify it fails**

Run: `xcodebuild -project HiBar/HiBar.xcodeproj -scheme HiBar -configuration Debug -derivedDataPath /tmp/HiBarPermissionBubbleDerived CODE_SIGNING_ALLOWED=NO test -only-testing:HiBarTests/HiBarTests`

Expected: FAIL because no permission bubble manager exists.

**Step 3: Write minimal implementation**

- Introduce `PermissionBubbleManager` with isolated layout logic
- Build a nonactivating `NSPanel` bubble view with `Allow` and `Deny`
- Observe `AgentStatusStore.$pendingPermissionRequest`
- Add helper stdin pipe support and a small `sendBridgeCommand(_:)` path in `AppDelegate`

**Step 4: Run test to verify it passes**

Run the same `xcodebuild ... -only-testing:HiBarTests/HiBarTests` command.

### Task 4: Verify end-to-end behavior

**Files:**
- Modify only if verification exposes issues

**Step 1: Run package tests**

Run: `swift test --package-path AgentBridge`

**Step 2: Run app tests**

Run: `xcodebuild -project HiBar/HiBar.xcodeproj -scheme HiBar -configuration Debug -derivedDataPath /tmp/HiBarPermissionBubbleDerived CODE_SIGNING_ALLOWED=NO test`

**Step 3: Run app build**

Run: `xcodebuild -project HiBar/HiBar.xcodeproj -scheme HiBar -configuration Debug -derivedDataPath /tmp/HiBarPermissionBubbleBuild CODE_SIGNING_ALLOWED=NO build`

**Step 4: Manual verification**

Verify:
- Claude permission request shows a native bubble in the app
- `Allow` and `Deny` both return promptly to Claude
- answering in the terminal first dismisses the bubble automatically
- pet and menu bar move to notification state while approval is pending
