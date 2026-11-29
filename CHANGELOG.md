# Changelog

All notable changes to this project are documented here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project uses [Semantic Versioning](https://semver.org/).

## [1.2.0] - 2026-11-30

### Fixed

- Touch client leaked one object per tile; Objective-C calls now use typed `objc_msgSend` with correct ownership and error pointers.
- Framebuffer surface was replaced on a background thread while the main thread drew it.
- iPhones and iPads on the same wall now each keep their own shape, and touches map to the visible screen.
- Covering the window (another Space, screen lock) no longer tears down every tile; drawing just pauses.
- Scrolling the wall works in Columns and Size layouts; hold ⌥ to scroll inside a simulator.
- Full-screen changes wait for the transition to finish before moving or hiding the window.
- No crash when no display is attached during reconfiguration.
- Launch at Login reports errors, creates `~/Library/LaunchAgents` if needed, and is throttled after crashes. `build.sh` uses the same plist writer as the app.
- Device Hub and SimulatorKit are found from the selected Xcode instead of a fixed path.
- Missing device artwork is no longer re-read from disk on every layout.
- `build.sh` rejects unknown options and rebuilds the app bundle from scratch.

### Added

- 43 new tests (117 total), including the Objective-C bridge, mixed-device layout, window layout, display tracking, and SimulatorKit message checks. Verified with Address and Thread Sanitizer.

## [1.1.0] - 2026-11-29

### Added

- Interact with simulators directly on the wall: tap, drag, scroll, swipe home.
- Right-click menu on each tile: Home, Open in Device Hub.
- Layout menu: fit to window, 2–8 fixed columns, or small/medium/large tiles with scrolling.
- "Allow Interaction" toggle for view-only walls.
- Swift package layout with 74 unit and integration tests, run in CI.

### Fixed

- Device bezel inset for @2x devices.
- Crash when device bezels were loaded from several threads at once.

## [1.0.0] - 2026-11-29

### Added

- Live grid of every booted iOS simulator, rendered straight from the framebuffer `IOSurface`.
- Device bezel and screen-only display styles.
- Menu bar app with show/hide, full screen, target display, frame rate, language, auto-open, and launch at login.
- Opens automatically on an external display and hides when it is unplugged.
- `excludePattern` setting to hide simulators by name.
- 22 languages.
- `build.sh` with `--install` and `--uninstall`.

[1.2.0]: https://github.com/thubv/simwall/releases/tag/v1.2.0
[1.1.0]: https://github.com/thubv/simwall/releases/tag/v1.1.0
[1.0.0]: https://github.com/thubv/simwall/releases/tag/v1.0.0
