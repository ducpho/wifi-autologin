#!/bin/bash

# WiFi Auto-login Setup Script
# This script sets up the WiFi auto-login to run on system login

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PLIST_NAME="com.wifi.autologin.plist"
LAUNCH_AGENTS_DIR="$HOME/Library/LaunchAgents"
PLIST_PATH="$LAUNCH_AGENTS_DIR/$PLIST_NAME"

echo "Setting up WiFi auto-login..."

# Ensure .env exists (create from template if missing)
if [[ ! -f "$SCRIPT_DIR/.env" ]]; then
    echo "📝 Creating .env file from template..."
    cp "$SCRIPT_DIR/env.template" "$SCRIPT_DIR/.env"
fi

# Source .env to read current values
source "$SCRIPT_DIR/.env" 2>/dev/null || true

# Prompt for missing or empty required variables
prompt_var() {
    local var_name="$1"
    local var_desc="$2"
    local var_value="${!var_name:-}"
    local new_value

    if [[ -z "$var_value" ]]; then
        echo ""
        echo "🔧 $var_desc"
        read -p "Enter $var_name: " new_value
        if [[ -n "$new_value" ]]; then
            # Update the variable in .env
            if grep -q "^${var_name}=" "$SCRIPT_DIR/.env"; then
                sed -i.bak "s/^${var_name}=.*/${var_name}=${new_value}/" "$SCRIPT_DIR/.env"
            else
                echo "${var_name}=${new_value}" >> "$SCRIPT_DIR/.env"
            fi
            # Update current session
            eval "${var_name}='${new_value}'"
        fi
    fi
}

prompt_var "SSID" "Target WiFi network name (SSID)"
prompt_var "PORTAL_USER" "Portal login username"
prompt_var "PORTAL_PASSWORD" "Portal login password"

# Optional variables
echo ""
echo "🔧 Optional: WiFi network password (leave empty if open network)"
read -p "Enter WIFI_KEY (current: '${WIFI_KEY:-}') or press Enter to keep: " wifi_key_input
if [[ -n "$wifi_key_input" ]]; then
    if grep -q "^WIFI_KEY=" "$SCRIPT_DIR/.env"; then
        sed -i.bak "s/^WIFI_KEY=.*/WIFI_KEY=${wifi_key_input}/" "$SCRIPT_DIR/.env"
    else
        echo "WIFI_KEY=${wifi_key_input}" >> "$SCRIPT_DIR/.env"
    fi
fi

echo ""
echo "🔧 Optional: Portal IP fallback (leave empty to disable)"
read -p "Enter PORTAL_IP (current: '${PORTAL_IP:-}') or press Enter to keep: " portal_ip_input
if [[ -n "$portal_ip_input" ]]; then
    if grep -q "^PORTAL_IP=" "$SCRIPT_DIR/.env"; then
        sed -i.bak "s/^PORTAL_IP=.*/PORTAL_IP=${portal_ip_input}/" "$SCRIPT_DIR/.env"
    else
        echo "PORTAL_IP=${portal_ip_input}" >> "$SCRIPT_DIR/.env"
    fi
fi

# Clean up backup files
rm -f "$SCRIPT_DIR/.env.bak"

echo ""
echo "✅ Configuration updated"

# Create LaunchAgents directory if it doesn't exist
mkdir -p "$LAUNCH_AGENTS_DIR"

# Final validation
echo "🔍 Final validation..."
source "$SCRIPT_DIR/.env" 2>/dev/null || true

if [[ -z "${SSID:-}" || -z "${PORTAL_USER:-}" || -z "${PORTAL_PASSWORD:-}" ]]; then
    echo "❌ Required variables are still missing. Please run setup again."
    exit 1
fi

echo "✅ All required variables are set"

# If an old agent is loaded, unload it first (ignore errors)
launchctl unload "$PLIST_PATH" 2>/dev/null || true

# Generate the plist dynamically with absolute paths
cat > "$PLIST_PATH" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>com.wifi.autologin</string>

    <key>ProgramArguments</key>
    <array>
        <string>${SCRIPT_DIR}/wifi-autologin.sh</string>
    </array>

    <key>RunAtLoad</key>
    <true/>

    <key>StartInterval</key>
    <integer>900</integer>

    <key>StandardOutPath</key>
    <string>${SCRIPT_DIR}/wifi-autologin.log</string>

    <key>StandardErrorPath</key>
    <string>${SCRIPT_DIR}/wifi-autologin-error.log</string>

    <key>EnvironmentVariables</key>
    <dict>
        <key>PATH</key>
        <string>/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin</string>
    </dict>
</dict>
</plist>
PLIST

# Load the launch agent
launchctl load "$PLIST_PATH"

echo "✅ WiFi auto-login setup complete!"
echo ""
echo "The script will now:"
echo "- Run automatically when you log in"
echo "- Check every 15 minutes for WiFi connectivity"
echo "- Log output to: $SCRIPT_DIR/wifi-autologin.log"
echo "- Log errors to: $SCRIPT_DIR/wifi-autologin-error.log"
echo ""
echo "To uninstall, run:"
echo "  launchctl unload $PLIST_PATH"
echo "  rm $PLIST_PATH"
echo ""
echo "To check status:"
echo "  launchctl list | grep com.wifi.autologin"
