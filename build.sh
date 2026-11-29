#!/bin/zsh
set -euo pipefail
cd "${0:A:h}"
app=build/SimWall.app
mkdir -p $app/Contents/MacOS
mkdir -p $app/Contents/Resources
cp Info.plist $app/Contents/Info.plist
cp -R Resources/ $app/Contents/Resources/
cp Assets/AppIcon.icns $app/Contents/Resources/AppIcon.icns
swift build -c release --product SimWall
cp "$(swift build -c release --show-bin-path)/SimWall" $app/Contents/MacOS/SimWall
codesign -s - --force $app

label=local.simwall
plist=~/Library/LaunchAgents/$label.plist
installed=~/Applications/SimWall.app

stop_running() {
  launchctl bootout gui/$UID/$label 2>/dev/null || true
  pkill -x SimWall 2>/dev/null || true
}

case "${1:-}" in
  --install)
    stop_running
    mkdir -p ~/Applications ~/Library/LaunchAgents
    rm -rf $installed
    ditto $app $installed
    cat > $plist <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>Label</key><string>$label</string>
<key>ProgramArguments</key><array><string>$installed/Contents/MacOS/SimWall</string><string>--agent</string></array>
<key>RunAtLoad</key><true/>
<key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict>
<key>ProcessType</key><string>Interactive</string>
</dict></plist>
PLIST
    launchctl bootstrap gui/$UID $plist
    echo "Installed $installed (runs in the menu bar at login)"
    ;;
  --uninstall)
    stop_running
    rm -rf $installed $plist
    echo "Uninstalled SimWall"
    ;;
esac
