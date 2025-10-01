#!/bin/bash

# WiFi Auto-login Setup Script
# This script sets up the WiFi auto-login to run on system login

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PLIST_NAME="com.wifi.autologin.plist"
LAUNCH_AGENTS_DIR="$HOME/Library/LaunchAgents"
PLIST_PATH="$LAUNCH_AGENTS_DIR/$PLIST_NAME"

echo "Setting up WiFi auto-login..."

# Check if .env file exists, if not create it from template
if [[ ! -f "$SCRIPT_DIR/.env" ]]; then
    echo "📝 Creating .env file from template..."
    cp "$SCRIPT_DIR/env.template" "$SCRIPT_DIR/.env"
    echo "✅ Created .env file - please edit it with your actual values:"
    echo "   nano $SCRIPT_DIR/.env"
    echo ""
    echo "Required variables:"
    echo "  - SSID: Your target WiFi network name"
    echo "  - WIFI_KEY: WiFi password (if required)"
    echo "  - PORTAL_USER: Your portal username"
    echo "  - PORTAL_PASSWORD: Your portal password"
    echo ""
    read -p "Press Enter after you've configured the .env file..."
else
    echo "✅ .env file already exists"
fi

# Create LaunchAgents directory if it doesn't exist
mkdir -p "$LAUNCH_AGENTS_DIR"

# Copy the plist file to LaunchAgents
cp "$SCRIPT_DIR/$PLIST_NAME" "$PLIST_PATH"

# Validate .env file has required variables
echo "🔍 Validating configuration..."
source "$SCRIPT_DIR/.env" 2>/dev/null || true

missing_vars=()
[[ -z "${SSID:-}" ]] && missing_vars+=("SSID")
[[ -z "${PORTAL_USER:-}" ]] && missing_vars+=("PORTAL_USER")
[[ -z "${PORTAL_PASSWORD:-}" ]] && missing_vars+=("PORTAL_PASSWORD")

if [[ ${#missing_vars[@]} -gt 0 ]]; then
    echo "❌ Missing required variables in .env file:"
    printf "   - %s\n" "${missing_vars[@]}"
    echo ""
    echo "Please edit $SCRIPT_DIR/.env and add the missing variables."
    exit 1
fi

echo "✅ Configuration validated"

# Copy the plist file to LaunchAgents
cp "$SCRIPT_DIR/$PLIST_NAME" "$PLIST_PATH"

# Load the launch agent
launchctl load "$PLIST_PATH"

echo "✅ WiFi auto-login setup complete!"
echo ""
echo "The script will now:"
echo "- Run automatically when you log in"
echo "- Check every 5 minutes for WiFi connectivity"
echo "- Log output to: $SCRIPT_DIR/wifi-autologin.log"
echo "- Log errors to: $SCRIPT_DIR/wifi-autologin-error.log"
echo ""
echo "To uninstall, run:"
echo "  launchctl unload $PLIST_PATH"
echo "  rm $PLIST_PATH"
echo ""
echo "To check status:"
echo "  launchctl list | grep com.wifi.autologin"
