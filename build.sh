#!/bin/zsh
set -euo pipefail
cd "${0:A:h}"

app="build/SimWall.app"
label="local.simwall"
installed="$HOME/Applications/SimWall.app"

usage() {
  echo "usage: ./build.sh [--install | --uninstall]" >&2
  exit 2
}

stop_running() {
  launchctl bootout "gui/$UID/$label" 2>/dev/null || true
  pkill -x SimWall 2>/dev/null || true
}

build() {
  swift build -c release --product SimWall
  rm -rf "$app"
  mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
  cp Info.plist "$app/Contents/Info.plist"
  cp -R Resources/ "$app/Contents/Resources/"
  cp Assets/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
  cp "$(swift build -c release --show-bin-path)/SimWall" "$app/Contents/MacOS/SimWall"
  codesign -s - --force "$app"
}

case "${1:-}" in
  "")
    build
    ;;
  --install)
    build
    stop_running
    mkdir -p "$HOME/Applications"
    rm -rf "$installed"
    ditto "$app" "$installed"
    plist="$("$installed/Contents/MacOS/SimWall" --write-login-agent)"
    launchctl bootstrap "gui/$UID" "$plist"
    echo "Installed $installed (runs in the menu bar at login)"
    ;;
  --uninstall)
    stop_running
    rm -rf "$installed" "$HOME/Library/LaunchAgents/$label.plist"
    echo "Uninstalled SimWall"
    ;;
  *)
    usage
    ;;
esac
