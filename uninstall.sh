#!/bin/bash

# WiFi Auto-login Uninstall Script
# Usage: ./uninstall.sh [--purge]
#  --purge   Also remove logs and wrapper app (if present)

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PLIST_NAME="com.wifi.autologin.plist"
LAUNCH_AGENTS_DIR="$HOME/Library/LaunchAgents"
PLIST_PATH="$LAUNCH_AGENTS_DIR/$PLIST_NAME"

APP_NAME="WiFi AutoLogin"
APP_PATH="$SCRIPT_DIR/${APP_NAME}.app"

LOG_OUT="$SCRIPT_DIR/wifi-autologin.log"
LOG_ERR="$SCRIPT_DIR/wifi-autologin-error.log"

PURGE=false
if [[ "${1:-}" == "--purge" ]]; then
  PURGE=true
fi

echo "Uninstalling WiFi auto-login..."

# Unload launch agent if present
if [[ -f "$PLIST_PATH" ]]; then
  launchctl unload "$PLIST_PATH" 2>/dev/null || true
  rm -f "$PLIST_PATH" 2>/dev/null || true
  echo "- Removed launch agent: $PLIST_PATH"
else
  echo "- Launch agent not found (skipping): $PLIST_PATH"
fi

# Remove Login Item if it exists (cleanup from previous versions)
osascript <<OSA 2>/dev/null || true
tell application "System Events"
  if exists login item "${APP_NAME}" then
    delete login item "${APP_NAME}"
  end if
end tell
OSA
echo "- Removed Login Item if it existed: ${APP_NAME}"

# Remove wrapper app if present (cleanup)
if [[ -d "$APP_PATH" ]]; then
  rm -rf "$APP_PATH" 2>/dev/null || true
  echo "- Removed wrapper app: $APP_PATH"
fi

if [[ "$PURGE" == true ]]; then
  rm -f "$LOG_OUT" "$LOG_ERR" 2>/dev/null || true
  echo "- Purged logs"
fi

echo "✅ Uninstall complete"
if [[ "$PURGE" == false ]]; then
  echo "(Use --purge to also remove logs)"
fi


