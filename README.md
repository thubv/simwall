<p align="center">
  <img src="Assets/AppIcon.png" width="128" alt="SimWall icon">
</p>

<h1 align="center">SimWall</h1>

<p align="center">
  <b>A live device-farm wall for iOS Simulators on macOS.</b><br>
  See every booted simulator at once, in one window, at ~1% CPU.
</p>

<p align="center">
  <a href="https://github.com/thubv/simwall/actions/workflows/build.yml"><img src="https://github.com/thubv/simwall/actions/workflows/build.yml/badge.svg" alt="Build"></a>
  <img src="https://img.shields.io/badge/macOS-15%2B-black?logo=apple" alt="macOS 15+">
  <img src="https://img.shields.io/badge/made%20with-Swift-F05138?logo=swift&logoColor=white" alt="Swift">
  <img src="https://img.shields.io/badge/languages-22-blue" alt="22 languages">
  <a href="LICENSE"><img src="https://img.shields.io/github/license/thubv/simwall" alt="MIT License"></a>
</p>

<p align="center">
  <img src="docs/screenshot.png" alt="SimWall showing six iPhone simulators side by side">
</p>

## Why

Running UI tests or a pool of simulators in parallel means a pile of overlapping windows. SimWall replaces them with one tidy, auto-arranged wall you can leave open on a second display.

## Features

| | |
|---|---|
| **Live and lightweight** | Reads each simulator's framebuffer directly and redraws only when the screen changes. No screenshot polling. |
| **Zero setup** | Simulators appear and disappear automatically as they boot and shut down. The grid re-flows to make every device as large as possible. |
| **Real device bezels** | Uses Xcode's own device artwork, or switch to a clean screen-only grid. |
| **External-display aware** | Lives in the menu bar. Opens itself on an external display when you plug one in, hides when you unplug. On the built-in display it only shows when you ask. |
| **Menu bar controls** | Show/hide, full screen, display style, target display, frame rate (1–60 fps), language, auto-open, launch at login. |
| **22 languages** | English, Tiếng Việt, 日本語, 简体中文, 繁體中文, 한국어, Français, Deutsch, Español, Italiano, Português (BR/PT), Русский, Українська, Polski, Nederlands, Svenska, Türkçe, العربية, हिन्दी, Bahasa Indonesia, ไทย. Switch any time from the menu. |

## Install

You need macOS 15 or later and Xcode (tested with Xcode 27.2). Build from source with one command:

```sh
git clone https://github.com/thubv/simwall.git
cd simwall
./build.sh --install
```

This builds the app, copies it to `~/Applications/SimWall.app`, and starts it in the menu bar at every login. Look for the iPhone icon in the menu bar.

| Command | What it does |
|---|---|
| `./build.sh` | Build only, to `build/SimWall.app` |
| `./build.sh --install` | Build, install to `~/Applications`, start at login |
| `./build.sh --uninstall` | Stop SimWall and remove the app and login item |

To update: `git pull && ./build.sh --install`.

## Usage

- **Open the wall:** click the menu bar icon, then **Show SimWall**. Opening the app from Finder or Spotlight does the same.
- **Interact with a device:** double-click its tile to open Device Hub. The wall itself is view-only.
- **Hide some simulators** (for example a CI pool) by name with a regular expression:

  ```sh
  defaults write local.simwall excludePattern '^ci-pool-'
  ```

## How it works

```
CoreSimulator ──> booted devices ──> display port ──> IOSurface ──> CALayer tile
                                          │
                              damage callback (only when pixels change)
```

SimWall talks to the private `CoreSimulator` framework, the same interface used by tools such as [idb](https://github.com/facebook/idb). Each tile shows the simulator's framebuffer `IOSurface` directly, so frames are composited by the GPU with no copying or encoding.

> [!NOTE]
> Private APIs can change between Xcode releases. If tiles stay blank after an Xcode update, please [open an issue](https://github.com/thubv/simwall/issues/new/choose).

## Project layout

```
Sources/
  App.swift        menu bar, window placement, display handling, settings
  Wall.swift       grid layout, tiles, frame scheduling
  CoreSim.swift    CoreSimulator bridge and device bezels
Resources/         Localizable.strings for each language
Assets/            app icon (SVG source, PNG, ICNS)
build.sh           build, install, uninstall
```

## Contributing

Contributions are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md) for how to build, test, and add a language.

## License

[MIT](LICENSE). Free and open source.
