# SVG Desktop Pet Implementation Plan

> **For Claude:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task.

**Goal:** Replace HiBar's custom-drawn desktop pet with the root project's SVG-driven pet state mapping and interaction model for Codex and Claude activity.

**Architecture:** Keep pet state selection in Swift so it can read `AgentStatusStore`, resolve dominant session state, and apply the same SVG override rules as the root Electron app. Render the pet through a bundled local HTML/CSS/JS surface inside `WKWebView`, so SVG swapping, eye tracking, click reactions, and drag reactions can stay close to the original browser implementation.

**Tech Stack:** Swift, AppKit, WebKit, XCTest, bundled HTML/CSS/JS/SVG resources.

---

### Task 1: Lock SVG mapping behavior with tests

**Files:**
- Modify: `HiBarTests/HiBarTests.swift`

**Step 1: Write failing tests**

Add tests for:
- idle state resolves to `clawd-idle-follow.svg`
- multi-session working state resolves to `clawd-working-juggling.svg` and `clawd-working-building.svg`
- multi-session juggling state resolves to `clawd-working-conducting.svg`
- notification/error/sleeping map to root SVG assets

**Step 2: Run test to verify it fails**

Run: `xcodebuild -project HiBar/HiBar.xcodeproj -scheme HiBar -configuration Debug -derivedDataPath /tmp/HiBarDerived CODE_SIGNING_ALLOWED=NO test -only-testing:HiBarTests/HiBarTests`

**Step 3: Write minimal implementation**

Refactor `DesktopPetState.swift` to expose:
- normalized pet state
- resolved SVG filename
- eye-tracking flag
- focusable session id when available

Mirror the root app's `STATE_SVGS`, `getWorkingSvg()`, and `getJugglingSvg()` rules.

**Step 4: Run test to verify it passes**

Run the same `xcodebuild ... test -only-testing:HiBarTests/HiBarTests` command.

### Task 2: Replace custom pet drawing with bundled Web/SVG renderer

**Files:**
- Modify: `HiBar/Views/Agent/DesktopPetView.swift`
- Modify: `HiBar/Controllers/DesktopPetWindowController.swift`
- Modify: `HiBar/AppDelegate.swift`
- Modify: `HiBar.xcodeproj/project.pbxproj`
- Create: `HiBar/Resources/DesktopPet/index.html`
- Create: `HiBar/Resources/DesktopPet/styles.css`
- Create: `HiBar/Resources/DesktopPet/renderer.js`
- Create: `HiBar/Resources/DesktopPet/svg/*`

**Step 1: Write renderer shell**

Create bundled pet resources with the same `<object type="image/svg+xml">` swap model and CSS sizing as the root project.

**Step 2: Add native bridge**

Use `WKScriptMessageHandler` to bridge:
- `moveWindowBy`
- `focusSession`
- `showContextMenu`
- `pauseCursorPolling`
- `resumeCursorPolling`

**Step 3: Connect state updates**

Have the window controller observe `AgentStatusStore`, push `state/svg` updates into the renderer, and compute eye offsets from the global mouse position using the same object geometry constants as the root app.

**Step 4: Bundle resources**

Add a folder resource reference for `Resources/DesktopPet` so HTML/CSS/JS/SVG assets ship inside `HiBar.app`.

### Task 3: Verify build and packaging

**Files:**
- Modify: `scripts/package.sh` only if resource packaging exposes a gap

**Step 1: Run focused tests**

Run: `xcodebuild -project HiBar/HiBar.xcodeproj -scheme HiBar -configuration Debug -derivedDataPath /tmp/HiBarDerived CODE_SIGNING_ALLOWED=NO test -only-testing:HiBarTests/HiBarTests`

**Step 2: Run build-for-testing**

Run: `xcodebuild -project HiBar/HiBar.xcodeproj -scheme HiBar -configuration Debug -derivedDataPath /tmp/HiBarDerived CODE_SIGNING_ALLOWED=NO build-for-testing`

**Step 3: Run packaging**

Run: `bash scripts/package.sh`
