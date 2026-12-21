#!/usr/bin/env bash
# Limit battery charging and shut the server down on a critical UPS battery.
# Runs one check pass per invocation (started by vayu-power-guard.timer).
set -euo pipefail

# /etc/default/vayu-power-guard (written by scripts/configure-power.sh) may override
# the defaults below; POWER_GUARD_CONF points at a different file (used by the tests).
CONF="${POWER_GUARD_CONF:-/etc/default/vayu-power-guard}"
if [[ -r "$CONF" ]]; then
  # shellcheck source=/dev/null
  . "$CONF"
fi

CHARGE_STOP_PCT="${CHARGE_STOP_PCT:-80}"
CHARGE_START_PCT="${CHARGE_START_PCT:-60}"
UPS_SHUTDOWN_PCT="${UPS_SHUTDOWN_PCT:-10}"
POWER_SUPPLY_DIR="${POWER_SUPPLY_DIR:-/sys/class/power_supply}"
SHUTDOWN_CMD="${SHUTDOWN_CMD:-systemctl poweroff}"

log() { echo "vayu-power-guard: $*"; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    # A single check pass is the only mode, kept for explicit unit files.
    --once) shift ;;
    -h|--help) echo "Usage: vayu-power-guard.sh [--once]"; exit 0 ;;
    *) echo "vayu-power-guard: unknown argument: $1" >&2; exit 1 ;;
  esac
done

# battery/bms are the usual names; fall back to any supply exposing capacity+status.
BAT_DIR=""
for candidate in "$POWER_SUPPLY_DIR/battery" "$POWER_SUPPLY_DIR/bms" "$POWER_SUPPLY_DIR"/*; do
  if [[ -r "$candidate/capacity" && -r "$candidate/status" ]]; then
    BAT_DIR="$candidate"
    break
  fi
done
if [[ -z "$BAT_DIR" ]]; then
  log "no battery in $POWER_SUPPLY_DIR; nothing to do"
  exit 0
fi

capacity=$(cat "$BAT_DIR/capacity" 2>/dev/null || true)
status=$(cat "$BAT_DIR/status" 2>/dev/null || true)
if [[ ! "$capacity" =~ ^[0-9]+$ ]]; then
  log "unreadable capacity in $BAT_DIR/capacity; nothing to do"
  exit 0
fi

if [[ "$status" == "Discharging" && "$capacity" -le "$UPS_SHUTDOWN_PCT" ]]; then
  log "critical battery: ${capacity}% while discharging (limit ${UPS_SHUTDOWN_PCT}%), shutting down"
  sh -c "$SHUTDOWN_CMD"
  exit 0
fi

# input_suspend is inverted (1 = charging off); charging_enabled is not (0 = charging off).
CTRL_FILE=""
CHARGE_OFF=""
CHARGE_ON=""
for dir in "$BAT_DIR" "$POWER_SUPPLY_DIR/usb" "$POWER_SUPPLY_DIR/dc"; do
  if [[ -w "$dir/input_suspend" ]]; then
    CTRL_FILE="$dir/input_suspend"
    CHARGE_OFF=1
    CHARGE_ON=0
    break
  fi
  if [[ -w "$dir/charging_enabled" ]]; then
    CTRL_FILE="$dir/charging_enabled"
    CHARGE_OFF=0
    CHARGE_ON=1
    break
  fi
done
if [[ -z "$CTRL_FILE" ]]; then
  log "no writable charge control file; battery at ${capacity}% (${status})"
  exit 0
fi

if [[ "$capacity" -ge "$CHARGE_STOP_PCT" ]]; then
  echo "$CHARGE_OFF" > "$CTRL_FILE"
  log "battery ${capacity}% >= ${CHARGE_STOP_PCT}%, charging disabled ($CTRL_FILE)"
elif [[ "$capacity" -le "$CHARGE_START_PCT" ]]; then
  echo "$CHARGE_ON" > "$CTRL_FILE"
  log "battery ${capacity}% <= ${CHARGE_START_PCT}%, charging enabled ($CTRL_FILE)"
fi
