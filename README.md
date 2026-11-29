<p align="center"><img src="Assets/AppIcon.png" width="160" alt="SimWall icon"></p>

# SimWall

A live "device farm" wall for iOS Simulators on macOS. One window shows every booted simulator in an auto-sized grid, optionally wrapped in its real device bezel.

- **Live, low overhead**: reads each simulator's framebuffer `IOSurface` directly through CoreSimulator and redraws only when the screen changes (no `simctl screenshot` polling). Typical usage: ~1% CPU.
- **Auto-discovery**: simulators appear and disappear as they boot and shut down.
- **Bezel or screen-only** grid, using Xcode's own DeviceKit chrome.
- **External-display aware**: runs in the menu bar; opens itself on an external display when one is plugged in, hides when it is unplugged. On the built-in display it only shows when you open it.
- **22 languages**: English, Tiếng Việt, 日本語, 简体中文, 繁體中文, 한국어, Français, Deutsch, Español, Italiano, Português (BR/PT), Русский, Українська, Polski, Nederlands, Svenska, Türkçe, العربية, हिन्दी, Bahasa Indonesia, ไทย.
- **Menu bar controls**: show/hide, full screen, display style, target display, frame rate (1–60 fps), auto-open, launch at login, open Device Hub.

## Requirements

- macOS 15+ with Xcode installed (tested with Xcode 27.2)
- Swift toolchain (comes with Xcode)

## Build & run

```sh
./build.sh            # builds build/SimWall.app
open build/SimWall.app
./build.sh --install  # also installs a LaunchAgent so it runs in the background at login
```

Uninstall the background agent:

```sh
launchctl bootout gui/$UID/local.simwall
rm ~/Library/LaunchAgents/local.simwall.plist
```

## Notes

- Uses private CoreSimulator APIs (the same surface used by tools like idb). A future Xcode release may change them; tiles then stay blank.
- The view is read-only. Double-click a tile to open Device Hub for interaction.

## Contributing

Issues and pull requests are welcome. To add a language, copy `Resources/en.lproj/Localizable.strings` to `Resources/<code>.lproj/` and add the code to `CFBundleLocalizations` in `Info.plist`.

## License

[MIT](LICENSE) — free and open source.
