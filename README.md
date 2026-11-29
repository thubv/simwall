<p align="center">
  <img src="Assets/AppIcon.png" width="128" alt="SimWall icon">
</p>

<h1 align="center">SimWall</h1>

<p align="center">
  <b>A live device-farm wall for iOS Simulators on macOS.</b><br>
  See every booted simulator at once, in one window, with almost no CPU.
</p>

<p align="center">
  <a href="https://github.com/thubv/simwall/actions/workflows/build.yml"><img src="https://github.com/thubv/simwall/actions/workflows/build.yml/badge.svg" alt="CI"></a>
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
| **Live and lightweight** | Reads each simulator's framebuffer directly and redraws only when the screen changes. No screenshot polling; we measured 0–2% CPU with four simulators on an M3 Max. |
| **Zero setup** | Simulators appear and disappear automatically as they boot and shut down. The grid re-flows to make every device as large as possible. |
| **Hands-on** | Click, drag, and scroll right on a tile to use the simulator. Swipe up from the bottom edge, or right-click → Home, to go home. |
| **Flexible layouts** | Fit everything to the window, a fixed number of columns (2–8), or fixed tile sizes (small, medium, large) with scrolling. iPhones and iPads can share the wall, each keeping its own shape. |
| **Real device bezels** | Uses Xcode's own device artwork, or switch to a clean screen-only grid. |
| **External-display aware** | Lives in the menu bar. Opens itself on an external display when you plug one in, hides when you unplug. On the built-in display it only shows when you ask. |
| **Menu bar controls** | Show/hide, full screen, display style, layout, interaction on/off, target display, frame rate (1–60 fps), language, auto-open, launch at login. |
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
| `swift test` | Run the test suite |
| `./build.sh --install` | Build, install to `~/Applications`, start at login |
| `./build.sh --uninstall` | Stop SimWall and remove the app and login item |

To update: `git pull && ./build.sh --install`.

## Usage

| Action | How |
|---|---|
| Open the wall | Menu bar icon → **Show SimWall**, or open the app from Finder/Spotlight |
| Tap, drag | Directly on a tile |
| Scroll inside a simulator | Scroll on its tile. When the wall itself scrolls (Columns or Size layouts), hold ⌥ Option to scroll the simulator instead |
| Go home | Swipe up from the bottom edge of a tile, or right-click → **Home** |
| Open Device Hub | Right-click a tile → **Open Device Hub** |
| Change layout | Menu bar → **Layout** → Fit to Window / 2–8 Columns / Small / Medium / Large |
| View only | Menu bar → uncheck **Allow Interaction** |
| Hide some simulators | `defaults write local.simwall excludePattern '^ci-pool-'` (regular expression on the device name) |

Keyboard input is not supported yet. Use the simulator's own window or `xcrun simctl` for typing.

## How it works

```
CoreSimulator ──> booted devices ──> display port ──> IOSurface ──> CALayer tile
                                          │                              │
                              damage callback (redraw only        mouse / trackpad
                              when pixels change)                        │
                                                    SimulatorKit HID <───┘ (touches)
```

SimWall talks to the private `CoreSimulator` framework, the same interface used by tools such as [idb](https://github.com/facebook/idb). Each tile shows the simulator's framebuffer `IOSurface` directly, so frames are composited by the GPU with no copying or encoding. Clicks and drags are sent back as touch events through SimulatorKit's HID client.

> [!NOTE]
> Private APIs can change between Xcode releases. If tiles stay blank after an Xcode update, please [open an issue](https://github.com/thubv/simwall/issues/new/choose).

## Project layout

```
Sources/SimWall/
  App.swift        menu bar, window, settings
  Wall.swift       tiles, input, frame scheduling
  CoreSim.swift    CoreSimulator display + SimulatorKit touch bridge, bezels
  Geometry.swift   layout, bezel, touch and throttle math (pure, unit-tested)
  Policy.swift     which display to use and when to show/hide (pure, unit-tested)
Tests/SimWallTests/  117 tests: layout, input mapping, display policy, Objective-C bridge, localization, bezels, CoreSimulator
Resources/         Localizable.strings for each language
Assets/            app icon (SVG source, PNG, ICNS)
build.sh           build, install, uninstall
```

## Contributing

Contributions are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md) for how to build, test, and add a language.

## License

[MIT](LICENSE). Free and open source.
