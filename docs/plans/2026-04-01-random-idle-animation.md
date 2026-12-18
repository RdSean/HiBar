# Random Idle Animation Implementation Plan

> **For Claude:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task.

**Goal:** Add a one-shot random idle animation after 20 seconds of mouse stillness without changing existing sleep timing.

**Architecture:** Keep the random-idle timing in Swift inside a small testable state machine owned by `DesktopPetWindowController`. Feed the selected idle SVG into `DesktopPetState` as an override so the renderer path stays unchanged apart from loading the new SVG asset.

**Tech Stack:** Swift, AppKit, WebKit, XCTest, bundled SVG resources.

---

### Task 1: Lock idle animation state transitions with tests

**Files:**
- Modify: `HiBar/HiBarTests/HiBarTests.swift`
- Modify: `HiBar/HiBar/Controllers/DesktopPetWindowController.swift`

**Step 1: Write the failing test**

Add tests for:
- 20 seconds of still mouse selects a deterministic random idle SVG
- random idle returns to follow after its duration
- no second random idle triggers before mouse movement
- mouse movement cancels active random idle and resets eligibility

**Step 2: Run test to verify it fails**

Run: `xcodebuild -project HiBar/HiBar.xcodeproj -scheme HiBar -configuration Debug -derivedDataPath /tmp/HiBarRandomIdleDerived CODE_SIGNING_ALLOWED=NO test -only-testing:HiBarTests/HiBarTests`

Expected: FAIL because no idle animation state machine exists yet.

**Step 3: Write minimal implementation**

Add a small pure idle animation controller to `DesktopPetWindowController.swift` with:
- fixed 20s idle threshold
- deterministic animation list and durations
- state reset on movement or idle exit
- current idle SVG override output

**Step 4: Run test to verify it passes**

Run the same `xcodebuild ... -only-testing:HiBarTests/HiBarTests` command.

### Task 2: Feed override SVG into desktop pet rendering

**Files:**
- Modify: `HiBar/HiBar/Models/Agent/DesktopPetState.swift`
- Modify: `HiBar/HiBar/Controllers/DesktopPetWindowController.swift`

**Step 1: Write the failing test**

Add a test for:
- idle SVG override replaces `clawd-idle-follow.svg` and disables eye tracking

**Step 2: Run test to verify it fails**

Run: `xcodebuild -project HiBar/HiBar.xcodeproj -scheme HiBar -configuration Debug -derivedDataPath /tmp/HiBarRandomIdleDerived CODE_SIGNING_ALLOWED=NO test -only-testing:HiBarTests/HiBarTests`

Expected: FAIL because `DesktopPetState` does not accept an idle override yet.

**Step 3: Write minimal implementation**

Update `DesktopPetState` initializer to accept an optional idle SVG override used only for plain idle.

**Step 4: Run test to verify it passes**

Run the same `xcodebuild ... -only-testing:HiBarTests/HiBarTests` command.

### Task 3: Sync new SVG asset and verify renderer loading

**Files:**
- Create: `HiBar/HiBar/Resources/DesktopPet/svg/clawd-idle-reading.svg`
- Modify: `HiBar/HiBarTests/HiBarTests.swift`

**Step 1: Write the failing test**

Add a test asserting the SVG registry can load `clawd-idle-reading.svg`.

**Step 2: Run test to verify it fails**

Run: `xcodebuild -project HiBar/HiBar.xcodeproj -scheme HiBar -configuration Debug -derivedDataPath /tmp/HiBarRandomIdleDerived CODE_SIGNING_ALLOWED=NO test -only-testing:HiBarTests/HiBarTests`

Expected: FAIL because the asset is not yet bundled in HiBar resources.

**Step 3: Write minimal implementation**

Copy the upstream SVG into `HiBar/HiBar/Resources/DesktopPet/svg/`.

**Step 4: Run test to verify it passes**

Run the same `xcodebuild ... -only-testing:HiBarTests/HiBarTests` command.

### Task 4: Verify end-to-end behavior

**Files:**
- Modify only if verification exposes issues

**Step 1: Run focused tests**

Run: `xcodebuild -project HiBar/HiBar.xcodeproj -scheme HiBar -configuration Debug -derivedDataPath /tmp/HiBarRandomIdleDerived CODE_SIGNING_ALLOWED=NO test -only-testing:HiBarTests/HiBarTests`

**Step 2: Run AgentBridge tests to catch unrelated regressions**

Run: `swift test --package-path AgentBridge`

**Step 3: Run app build**

Run: `xcodebuild -project HiBar/HiBar.xcodeproj -scheme HiBar -configuration Debug -derivedDataPath /tmp/HiBarRandomIdleBuild CODE_SIGNING_ALLOWED=NO build`

**Step 4: Manual verification**

Verify:
- mouse moving keeps idle-follow eye tracking active
- 20 seconds of still mouse plays one random idle animation
- animation returns to follow automatically
- moving the mouse during the animation restores follow immediately
- sleeping behavior still matches prior timing
