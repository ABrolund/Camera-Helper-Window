#!/bin/bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SOURCE_APP="$ROOT_DIR/dist/Camera Helper Window.app"
TARGET_APP="$HOME/Applications/Camera Helper Window.app"
LAUNCH_AGENT_DIR="$HOME/Library/LaunchAgents"
LAUNCH_AGENT="$LAUNCH_AGENT_DIR/com.andreasbrolund.CameraHelperWindow.plist"
LOG_DIR="$HOME/Library/Logs"
LOG_FILE="$LOG_DIR/CameraHelperWindow.log"
ERROR_LOG_FILE="$LOG_DIR/CameraHelperWindow.error.log"
DOMAIN="gui/$(id -u)"

"$ROOT_DIR/scripts/build-app.sh"

mkdir -p "$HOME/Applications" "$LAUNCH_AGENT_DIR" "$LOG_DIR"

# Einen eventuell laufenden alten Stand beenden und ersetzen.
launchctl bootout "$DOMAIN" "$LAUNCH_AGENT" 2>/dev/null || true
pkill -x CameraHelperWindow 2>/dev/null || true
rm -rf "$TARGET_APP"
cp -R "$SOURCE_APP" "$TARGET_APP"

cat > "$LAUNCH_AGENT" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>com.andreasbrolund.CameraHelperWindow</string>
    <key>ProgramArguments</key>
    <array>
        <string>$TARGET_APP/Contents/MacOS/CameraHelperWindow</string>
    </array>
    <key>RunAtLoad</key>
    <true/>
    <key>LimitLoadToSessionType</key>
    <string>Aqua</string>
    <key>ProcessType</key>
    <string>Interactive</string>
    <key>StandardOutPath</key>
    <string>$LOG_FILE</string>
    <key>StandardErrorPath</key>
    <string>$ERROR_LOG_FILE</string>
</dict>
</plist>
PLIST

plutil -lint "$LAUNCH_AGENT"
launchctl bootstrap "$DOMAIN" "$LAUNCH_AGENT"
launchctl kickstart -k "$DOMAIN/com.andreasbrolund.CameraHelperWindow"

echo
echo "Camera Helper Window wurde installiert und gestartet."
echo "App:  $TARGET_APP"
echo "Log:  $LOG_FILE"
echo "Fehler-Log: $ERROR_LOG_FILE"
echo
echo "Falls macOS fragt, erlaube bitte den Kamerazugriff."
