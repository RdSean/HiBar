# Desktop Pet Development Progress

## Background

This branch continues the `HiBar` integration work for the Clawd-style desktop pet. The implementation goal is no longer a custom-drawn pet. Instead, HiBar now reuses the root project's SVG-driven asset mapping, interaction model, and state feedback style for Codex and Claude.

The current implementation keeps native window management and agent state resolution in Swift, while rendering the pet through bundled HTML/CSS/JS/SVG resources inside `WKWebView`.

## Completed Work

### 1. Agent bridge integration

- Added `AgentBridge` helper integration so HiBar can observe Codex and Claude session state.
- Wired bridge snapshots into `AgentStatusStore` and desktop pet rendering.
- Added completion notification support so Codex or Claude completion can trigger a system sound.

### 2. SVG desktop pet renderer

- Replaced the previous custom pet rendering path with a bundled `DesktopPet` web renderer.
- Bundled the root SVG assets under `HiBar/Resources/DesktopPet/svg/`.
- Added local `index.html`, `styles.css`, and `renderer.js` to drive SVG swapping and interactions.
- Avoided a large single-payload injection failure by switching SVG registry injection to chunked JavaScript calls.

### 3. State mapping aligned with `clawd-on-desk`

- Implemented Swift-side state resolution for:
  - `idle`
  - `thinking`
  - `working`
  - `sweeping`
  - `juggling`
  - `carrying`
  - `attention`
  - `notification`
  - `error`
  - `sleeping`
- Restored missing state-to-SVG mappings such as:
  - `clawd-working-sweeping.svg`
  - `clawd-working-conducting.svg`
  - multi-session working variants
- Reworked fallback and transient display handling so the pet can return from active states back to idle.

### 4. Desktop interactions

- Enabled drag behavior for the pet window.
- Fixed drag reaction persistence so `clawd-react-drag` remains active until mouse release.
- Persisted dragged window position and restored it on next launch.
- Added right-click context menu support from the pet surface.
- Fixed context menu anchoring so the menu now follows the current mouse location instead of opening from a fixed offset.

### 5. Eye tracking and animation fidelity

- Added eye tracking behavior for `clawd-idle-follow.svg`.
- Fixed Y-axis inversion so the pet looks upward when the cursor is above it.
- Restored SVG animation playback by updating the page CSP to allow inline styles used by the bundled SVG assets.
- Added logging to diagnose eye-target attachment and asset loading issues.

### 6. Pet sizing

- Added three pet sizes:
  - `S`: `200 x 200`
  - `M`: `280 x 280`
  - `L`: `360 x 360`
- Default size is `S`.
- Added a `Pet Size` submenu in the right-click menu.
- Persisted the selected size and restored it on next launch.
- Kept the pet frame clamped to the visible screen after resize.

## Key Files

- `HiBar/HiBar/AppDelegate.swift`
  - Desktop pet bootstrapping
  - context menu wiring
  - pet size submenu
- `HiBar/HiBar/Controllers/DesktopPetWindowController.swift`
  - pet window lifecycle
  - drag persistence
  - eye tracking
  - context menu anchor calculation
  - runtime size switching
- `HiBar/HiBar/Views/Agent/DesktopPetView.swift`
  - `WKWebView` renderer host
  - SVG registry injection
  - script bridge handling
- `HiBar/HiBar/Models/Agent/DesktopPetState.swift`
  - normalized pet state
  - SVG selection rules
  - pet size model
- `HiBar/HiBar/Resources/DesktopPet/renderer.js`
  - SVG swapping
  - eye tracking attachment
  - drag reaction handling
  - click and context menu interaction
- `HiBar/AgentBridge/Sources/AgentBridge/*`
  - agent bridge transport
  - completion notifier
- `HiBar/HiBarTests/HiBarTests.swift`
  - desktop pet mapping and behavior tests

## Verification Completed

The following areas were covered by automated tests:

- Agent status text and dominant session behavior
- pet SVG mapping across idle, working, juggling, sweeping, notification, and sleeping states
- SVG registry injection script generation
- inline SVG animation CSP compatibility
- eye tracking Y-direction behavior
- drag-end position persistence
- restored pet position on relaunch
- pet size default, resize persistence, and restore behavior
- context menu anchor tracking for mouse position

Recent verification commands used during development:

```bash
xcodebuild -project HiBar/HiBar.xcodeproj -scheme HiBar -configuration Debug -derivedDataPath /tmp/HiBarDerivedMenuRegression CODE_SIGNING_ALLOWED=NO test -only-testing:HiBarTests/HiBarTests
```

```bash
xcodebuild -project HiBar/HiBar.xcodeproj -scheme HiBar -configuration Debug -derivedDataPath /tmp/HiBarDerivedDragReactBuild CODE_SIGNING_ALLOWED=NO build
```

## Known Constraints

- `Launch at Login` still logs as skipped in local debug builds because it requires a signed release build.
- Some macOS console warnings remain unrelated to the pet renderer itself, including App Intents metadata warnings and Metal cache warnings.
- The current implementation intentionally keeps the renderer in WebKit rather than migrating to native `NSView` drawing.

## Suggested Next Work

1. Continue comparing `renderer.js` behavior against the latest upstream `clawd-on-desk` changes and pull over any missing interaction refinements.
2. Validate packaged app behavior with the updated `scripts/package.sh` path once the desktop pet work is considered feature-complete.
3. Add a compact debug surface or log toggle for bridge events if future state drift becomes harder to diagnose.
4. Consider adding a small manual QA checklist for:
   - Codex state transitions
   - Claude state transitions
   - hover/detail behavior
   - size switching
   - multi-monitor drag and restore
