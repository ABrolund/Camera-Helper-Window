#!/bin/bash
set -euo pipefail

TARGET_APP="$HOME/Applications/Camera Helper Window.app"
LAUNCH_AGENT="$HOME/Library/LaunchAgents/com.andreasbrolund.CameraHelperWindow.plist"
DOMAIN="gui/$(id -u)"

launchctl bootout "$DOMAIN" "$LAUNCH_AGENT" 2>/dev/null || true
pkill -x CameraHelperWindow 2>/dev/null || true

rm -f "$LAUNCH_AGENT"
rm -rf "$TARGET_APP"

echo "Camera Helper Window has been uninstalled."
echo "Existing logs in ~/Library/Logs were not deleted."
