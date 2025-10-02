#!/bin/bash
set -euo pipefail

# Load environment variables from .env file if it exists
if [[ -f ".env" ]]; then
  source .env
fi

# Function to log with timestamp
log_with_timestamp() {
  echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*"
}

# Configuration variables with defaults
SSID="${WIFI_NETWORK_NAME:-UpperHamlet_5Ghz}"                   # Target SSID
WIFI_KEY="${WIFI_NETWORK_PASSWORD:-}"                           # WiFi password (optional)
PORTAL_USER="${PORTAL_USER:-ducpho}"               # Portal username
PORTAL_URL="${PORTAL_URL:-https://lan.internet-access.center/tportal/valid.php?lang=en}"
PORTAL_IP="${PORTAL_IP:-}"                         # Captive portal IP (fallback), e.g. 192.168.50.254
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
  if [[ -n "$WIFI_NETWORK_PASSWORD" ]]; then
    /usr/sbin/networksetup -setairportnetwork "$WIFI_DEV" "$WIFI_NETWORK_NAME" "$WIFI_NETWORK_PASSWORD"
  else
    /usr/sbin/networksetup -setairportnetwork "$WIFI_DEV" "$WIFI_NETWORK_NAME"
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
  curl -fsS --max-time 5 https://www.google.com >/dev/null 2>&1 && return 0
  curl -fsS --max-time 5 https://www.cloudflare.com >/dev/null 2>&1 && return 0
  return 1
}

# Check if macOS captive portal detection is active
is_captive_portal_detected() {
  # Check if the captive portal popup is likely active by testing Apple's captive portal detection
  # This is a heuristic - if we can't reach Apple's captive portal test but can reach other IPs,
  # it suggests the captive portal popup is active
  if curl -fsS --max-time 2 http://captive.apple.com/hotspot-detect.html >/dev/null 2>&1; then
    return 1  # Not in captive portal
  fi
  
  # If we can reach other IPs but not Apple's captive portal test, we're likely in a captive portal
  if curl -fsS --max-time 2 http://1.1.1.1 >/dev/null 2>&1; then
    return 0  # In captive portal
  fi
  
  return 1  # No internet at all
}

# Wait for captive portal to be ready for login
wait_for_captive_portal_ready() {
  log_with_timestamp "Waiting for captive portal to be ready for login..."
  local max_attempts=30
  local attempt=0
  
  while [[ $attempt -lt $max_attempts ]]; do
    # Check if we can reach the portal host
    local portal_host
    portal_host="$(printf "%s" "$PORTAL_URL" | sed -E 's#https?://([^/]+)/.*#\1#')"
    
    if curl -fsS --max-time 3 "http://${portal_host}" >/dev/null 2>&1 || \
       curl -fsS --max-time 3 "https://${portal_host}" >/dev/null 2>&1; then
      log_with_timestamp "Captive portal is ready for login"
      return 0
    fi
    
    log_with_timestamp "Portal not ready yet, waiting... (attempt $((attempt + 1))/$max_attempts)"
    sleep 2
    ((attempt++))
  done
  
  log_with_timestamp "Captive portal did not become ready within expected time"
  return 1
}

# Provide helpful instructions for manual captive portal handling
show_captive_portal_instructions() {
  echo ""
  echo "🔧 Captive Portal Troubleshooting:"
  echo "If the login is failing, try these steps:"
  echo "1. Look for a captive portal popup window and close it"
  echo "2. Open a web browser and try to visit any website"
  echo "3. Run this script again or login manually"
  echo ""
}

is_captive() {
  # Check if we're in a captive portal by testing if we can reach external IPs
  # If we can reach external IPs, we're not in a captive portal
  curl -fsS --max-time 3 http://1.1.1.1 >/dev/null 2>&1 && return 1
  curl -fsS --max-time 3 http://8.8.8.8 >/dev/null 2>&1 && return 1
  
  # If we can't reach external IPs, we're likely in a captive portal
  return 0
}

login_portal() {
  # Use PORTAL_URL if provided
  local post_url="${PORTAL_URL}"
  local portal_host
  portal_host="$(printf "%s" "$post_url" | sed -E 's#https?://([^/]+)/.*#\1#')"
  
  # Known field names from the saved HTML
  local login_field="authent_telmatweb_loginazerty"
  local pass_field="authent_telmatweb_passwdqwerty"
  local next_url_field="next_url"
  local next_url_value="about:blank"

  log_with_timestamp "Attempting login to portal (hostname: ${portal_host})..."
  
  # Try with more aggressive curl options for captive portals
  local curl_opts=(-s -L -X POST "${post_url}" \
    -H 'Content-Type: application/x-www-form-urlencoded' \
    -H 'User-Agent: Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36' \
    --max-time 10 \
    --connect-timeout 5)
  
  curl "${curl_opts[@]}" \
    --data-urlencode "${login_field}=${PORTAL_USER}" \
    --data-urlencode "${pass_field}=${PORTAL_PASS}" \
    --data-urlencode "submit=Connect" \
    --data-urlencode "${next_url_field}=${next_url_value}" >/dev/null 2>&1 || true

  # Re-check connectivity
  if is_captive; then
    log_with_timestamp "Still captive after hostname login. If there is a macOS captive portal popup open, click cancel." >&2
    # Fallback: try posting to portal IP (if provided), ignoring SSL errors, preserving Host header
    if [[ -n "${PORTAL_IP}" ]]; then
      local ip_post_url
      # Replace host in URL with IP, keep path and query
      ip_post_url="$(printf "%s" "$post_url" | sed -E "s#https?://[^/]+#https://${PORTAL_IP}#")"
      log_with_timestamp "Attempting login to portal via IP ${PORTAL_IP} (SSL verify disabled, Host: ${portal_host})..."
      
      local ip_curl_opts=(-k -s -L -X POST "${ip_post_url}" \
        -H 'Content-Type: application/x-www-form-urlencoded' \
        -H "Host: ${portal_host}" \
        -H 'User-Agent: Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36' \
        --max-time 10 \
        --connect-timeout 5)
      
      curl "${ip_curl_opts[@]}" \
        --data-urlencode "${login_field}=${PORTAL_USER}" \
        --data-urlencode "${pass_field}=${PORTAL_PASS}" \
        --data-urlencode "submit=Connect" \
        --data-urlencode "${next_url_field}=${next_url_value}" >/dev/null 2>&1 || true

      sleep 2

      if is_captive; then
        log_with_timestamp "Still captive after IP fallback login. If there is a macOS captive portal popup open, click cancel." >&2
        return 1
      fi
    else
      return 1
    fi
  fi
  log_with_timestamp "Portal login successful!"
  return 0
}

main() {
  turn_on_wifi
  
  # Check if we already have internet access
  if has_internet; then
    log_with_timestamp "Internet access already available."
    return 0
  fi
  
  # Check if already connected to target SSID
  if [[ "$(current_ssid)" == "$WIFI_NETWORK_NAME" ]]; then
    log_with_timestamp "Already connected to $WIFI_NETWORK_NAME, checking portal status..."
    if is_captive; then
      login_portal || exit 1
    else
      log_with_timestamp "Already connected and authenticated to $WIFI_NETWORK_NAME"
    fi
    return 0
  else 
    # Switch to target SSID if not already connected
    log_with_timestamp "Switching to $WIFI_NETWORK_NAME for internet access. If the macOS captive portal popup comes up, click cancel."
    connect_ssid
  fi
  
 
  # wait for association
  for i in {1..10}; do
    [[ "$(current_ssid)" == "$WIFI_NETWORK_NAME" ]] && break
    sleep 1
  done

  # Wait for captive portal to become available after WiFi connection
  log_with_timestamp "If the macOS captive portal popup comes up, click cancel"


  # Check if we're in a captive portal
  if is_captive; then
    # Check if macOS captive portal popup is active
    if is_captive_portal_detected; then
      log_with_timestamp "macOS captive portal popup detected. Please close it."
      wait_for_captive_portal_ready || {
        log_with_timestamp "Captive portal did not become ready. You may need to close the popup window manually."
        log_with_timestamp "The script will continue trying to login..."
      }
    fi
    
    # Retry portal login up to 5 times with 2-second delays
    for attempt in {1..5}; do
      log_with_timestamp "Portal login attempt $attempt/5..."
      if login_portal; then
        log_with_timestamp "Portal login successful!"
        break
      else
        if [[ $attempt -lt 5 ]]; then
          log_with_timestamp "Login failed, retrying..."
          log_with_timestamp " If there is a macOS captive portal popup open, click cancel."
          sleep 1
        else
          log_with_timestamp "Portal login failed after 5 attempts"
          show_captive_portal_instructions
          exit 1
        fi
      fi
    done
  fi
}

main