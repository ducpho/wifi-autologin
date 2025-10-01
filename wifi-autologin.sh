#!/bin/bash
set -euo pipefail

# Load environment variables from .env file if it exists
if [[ -f ".env" ]]; then
  source .env
fi

WIFI_DEV="$(/usr/sbin/networksetup -listallhardwareports | awk '/Wi-Fi/{getline; print $2}')"



# Read password from .env file (PORTAL_PASSWORD) or fallback to Keychain
if [[ -n "${PORTAL_PASSWORD:-}" ]]; then
  PORTAL_PASS="$PORTAL_PASSWORD"
else
  # Fallback to Keychain: security add-generic-password -a "$PORTAL_USER" -s "CafeWiFi-portal" -w
  PORTAL_PASS="$(security find-generic-password -s 'UH wifi' -w 2>/dev/null || true)"
fi

turn_on_wifi() {
  /usr/sbin/networksetup -setairportpower "$WIFI_DEV" on
}

connect_ssid() {
  if [[ -n "$WIFI_KEY" ]]; then
    /usr/sbin/networksetup -setairportnetwork "$WIFI_DEV" "$SSID" "$WIFI_KEY"
  else
    /usr/sbin/networksetup -setairportnetwork "$WIFI_DEV" "$SSID"
  fi
}

current_ssid() {
  # Use system_profiler to get current SSID (wdutil redacts it)
  local ssid
  ssid=$(system_profiler SPAirPortDataType | awk '/Current Network Information:/{flag=1; next} flag && /^[[:space:]]*[^[:space:]]+:$/{print $1; exit}' | sed 's/:$//')
  
  # Fallback to networksetup if system_profiler fails
  if [[ -z "$ssid" ]]; then
    ssid=$(networksetup -getairportnetwork en0 2>/dev/null | sed 's/Current Wi-Fi Network: //')
  fi
  
  echo "$ssid"
}

has_internet() {
  # Prefer DNS-less probes first (captive portals often block DNS)
  curl -fsS --max-time 3 http://1.1.1.1 >/dev/null 2>&1 && return 0
  curl -fsS --max-time 3 http://8.8.8.8 >/dev/null 2>&1 && return 0

  # Fallback to DNS-based probes
  curl -fsS --max-time 5 http://captive.apple.com/hotspot-detect.html | grep -qi 'Success' && return 0
  curl -fsS --max-time 5 https://www.google.com >/dev/null 2>&1 && return 0
  curl -fsS --max-time 5 https://www.cloudflare.com >/dev/null 2>&1 && return 0
  return 1
}

is_captive() {
  # Check if we're in a captive portal by testing if we can reach external IPs
  # If we can't reach external IPs, we're likely in a captive portal
  curl -fsS --max-time 3 http://1.1.1.1 >/dev/null 2>&1 && return 1
  curl -fsS --max-time 3 http://8.8.8.8 >/dev/null 2>&1 && return 1
  
  # If we can reach IPs but not DNS-based URLs, we might be in a captive portal
  curl -fsS --max-time 5 http://captive.apple.com/hotspot-detect.html | grep -qi 'Success' && return 1
  curl -fsS --max-time 5 https://www.google.com >/dev/null 2>&1 && return 1
  
  # If none of the above work, we're in a captive portal
  return 0
}

login_portal() {
  # Use the specific portal URL you provided
  local post_url="https://lan.internet-access.center/tportal/valid.php?lang=en"
  
  # Known field names from the saved HTML
  local login_field="authent_telmatweb_loginazerty"
  local pass_field="authent_telmatweb_passwdqwerty"
  local next_url_field="next_url"
  local next_url_value="about:blank"

  echo "Attempting login to portal..."
  curl -s -L -X POST "${post_url}" \
    -H 'Content-Type: application/x-www-form-urlencoded' \
    --data-urlencode "${login_field}=${PORTAL_USER}" \
    --data-urlencode "${pass_field}=${PORTAL_PASS}" \
    --data-urlencode "submit=Connect" \
    --data-urlencode "${next_url_field}=${next_url_value}" >/dev/null || true

  # Re-check connectivity
  if is_captive; then
    echo "Still captive; portal login may have failed." >&2
    return 1
  fi
  echo "Portal login successful!"
  return 0
}

main() {
  turn_on_wifi
  
  # Check if we already have internet access
  if has_internet; then
    echo "Internet access already available, no need to switch SSID"
    return 0
  fi
  
  # Check if already connected to target SSID
  if [[ "$(current_ssid)" == "$SSID" ]]; then
    echo "Already connected to $SSID, checking portal status..."
    if is_captive; then
      login_portal || exit 1
    else
      echo "Already connected and authenticated to $SSID"
    fi
    return 0
  else 
    # Switch to target SSID if not already connected
    echo "Switching to $SSID for internet access"
    connect_ssid
  fi
  
 
  # wait for association
  for i in {1..10}; do
    [[ "$(current_ssid)" == "$SSID" ]] && break
    sleep 5
  done

  if is_captive; then
    login_portal || exit 1
  fi
}

main