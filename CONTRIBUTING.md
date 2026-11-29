# Contributing to SimWall

Thanks for helping. Bug reports, ideas, translations, and pull requests are all welcome.

## Build and run

```sh
./build.sh                 # build to build/SimWall.app
open build/SimWall.app     # run it
./build.sh --install       # or install it and run at login
```

There is no Xcode project. `build.sh` calls `swiftc` directly, so any editor works.

## Before opening a pull request

1. `./build.sh` builds without errors.
2. You tried the change with at least one booted simulator.
3. User-facing text goes through `L("English text")` and has an entry in every `Resources/*.lproj/Localizable.strings`.
4. Keep the code self-explanatory: clear names and small functions instead of comments.

## Adding a language

1. Copy `Resources/en.lproj` to `Resources/<code>.lproj` (for example `fi.lproj`).
2. Translate the right-hand side of each line.
3. Add `<code>` to `CFBundleLocalizations` in `Info.plist`.
4. Run `plutil -lint Resources/<code>.lproj/Localizable.strings`.

The new language shows up automatically in the **Language** menu.

## Reporting a bug

Use the bug report form and include your macOS and Xcode versions. SimWall relies on private CoreSimulator APIs, so the Xcode version matters most.
