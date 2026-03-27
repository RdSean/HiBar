# HiBar

HiBar is a macOS menu bar productivity companion focused on activity tracking, focus analysis, and agent-aware desktop feedback.

It combines three parts into one app:

- a menu bar utility for tracking app, browser, keyboard, mouse, and screen activity
- a focus analytics layer for understanding interruptions, fragmentation, and work rhythm
- a desktop pet that reacts to Codex and Claude states in real time

## What HiBar Does

HiBar is designed for people who spend long hours on a Mac and want a lightweight but always-on view of how work is actually happening.

It helps answer questions like:

- How much time did I really spend in active work?
- Which apps and websites dominated my day?
- Was today a deep-work day or a fragmented day?
- Is my coding agent working, thinking, waiting for approval, or finished?

## Core Features

### Activity tracking

- Tracks app usage duration across the day
- Records active time, idle time, and hourly activity distribution
- Supports app and website categorization rules
- Provides historical summary views and contribution-style daily graphs
- Tracks top apps and browsing context for work pattern analysis

### Focus and interruption analysis

- Builds daily focus summaries from real usage data
- Estimates work fragmentation and attention shifts
- Supports work-mode interpretation such as deep-work, fragmented, or communication-heavy days
- Provides the basis for future interruption-cost and recovery analysis

### Agent-aware desktop pet

- Integrates with Codex and Claude through `AgentBridge`
- Renders a Clawd-style SVG desktop pet with bundled animation assets
- Maps agent states to different pet actions and visual moods
- Supports idle, thinking, working, juggling, sweeping, carrying, attention, notification, error, and sleeping states
- Keeps eye tracking on idle follow state
- Reacts to drag, click, and completion events
- Plays a system sound when Codex or Claude finishes

### Desktop pet interactions

- Draggable floating pet window
- Drag position persistence across relaunch
- Right-click context menu on the pet
- Pet size switching with `S / M / L`
- Mouse-following eye movement in supported SVG states

### Menu bar workflow

- Lives in the macOS menu bar
- Shows detail hover panel and quick status
- Opens settings for rules, permissions, and monitoring options
- Designed to stay lightweight during daily usage

## Desktop Pet Highlights

The current desktop pet implementation follows the SVG-driven behavior from the `clawd-on-desk` project rather than using a custom drawn pet.

That means:

- state-to-SVG behavior is deterministic and easy to extend
- interactions live close to the original web renderer logic
- animation assets can be updated independently of native drawing code
- Codex and Claude activity can be represented with richer visual feedback

## macOS Permissions

Depending on which features you use, HiBar may require:

- Accessibility permission
- Screen Recording permission
- Automation permission for some richer app/window inspection paths

HiBar is designed to degrade gracefully when some permissions are unavailable, but some monitoring fidelity will be reduced.

## Project Structure

- `HiBar/`
  - Main macOS app target
- `AgentBridge/`
  - Helper bridge used to monitor Codex and Claude session state
- `scripts/package.sh`
  - Packaging script for release builds
- `docs/plans/`
  - Design notes and development progress

## Development

Open the Xcode project:

```bash
open HiBar.xcodeproj
```

Run tests:

```bash
xcodebuild -project HiBar.xcodeproj -scheme HiBar -configuration Debug -derivedDataPath /tmp/HiBarDerived CODE_SIGNING_ALLOWED=NO test -only-testing:HiBarTests/HiBarTests
```

Package the app:

```bash
bash scripts/package.sh
```

## Current Status

Recent work in this branch includes:

- Codex and Claude bridge integration
- SVG-based desktop pet renderer
- full pet state mapping and animation restoration
- drag persistence and menu positioning fixes
- eye tracking support
- pet size selection and persistence
- completion notification sound hook

For an implementation-oriented summary, see:

- [docs/plans/2026-03-27-desktop-pet-progress.md](docs/plans/2026-03-27-desktop-pet-progress.md)

## Roadmap

- richer focus analysis UI
- more precise interruption and recovery modeling
- continued parity improvements with upstream Clawd pet behaviors
- stronger packaging and release polish

## License

No license file is currently included in this repository yet.
