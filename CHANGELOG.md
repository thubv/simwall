# Changelog

All notable changes to this project are documented here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project uses [Semantic Versioning](https://semver.org/).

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

[1.1.0]: https://github.com/thubv/simwall/releases/tag/v1.1.0
[1.0.0]: https://github.com/thubv/simwall/releases/tag/v1.0.0
