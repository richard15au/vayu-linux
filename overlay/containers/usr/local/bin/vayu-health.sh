#!/usr/bin/env bash
# Print a concise health summary for the Poco X3 Pro (vayu) server.
set -euo pipefail

POWER_SUPPLY_DIR="${POWER_SUPPLY_DIR:-/sys/class/power_supply}"

# BAT0/capacity and BAT0/status on vayu; "n/a" on hosts without a battery.
battery() {
  local dir="" capacity status
  for dir in "$POWER_SUPPLY_DIR"/BAT*; do
    if [[ -d "$dir" ]]; then
      break
    fi
    dir=""
  done
  if [[ -z "$dir" ]]; then
    echo 'n/a'
    return 0
  fi
  capacity=$(cat "$dir/capacity" 2>/dev/null || echo '?')
  status=$(cat "$dir/status" 2>/dev/null || echo 'unknown')
  echo "${capacity}% (${status})"
}

echo "host: $(hostname) ($(uptime -p 2>/dev/null || uptime))"
echo "memory: $(free -h | awk '/^Mem:/ {print $3 "/" $2}')"
echo "disk: $(df -h / | awk 'NR==2 {print $3 "/" $2 " (" $5 ")"}')"
echo "battery: $(battery)"
echo 'network:'
ip -4 -brief addr show 2>/dev/null || echo '  n/a'
echo "docker: $(systemctl is-active docker 2>/dev/null || echo inactive)"
