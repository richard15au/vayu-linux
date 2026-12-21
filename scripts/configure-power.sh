#!/usr/bin/env bash
# Install the power guard overlay (battery charge limit + UPS shutdown) into a rootfs.
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
REPO_ROOT=$(cd "$SCRIPT_DIR/.." && pwd)
OVERLAY_DIR="$REPO_ROOT/overlay/power"

ROOTFS=""
CHARGE_STOP_PCT=80
CHARGE_START_PCT=60
UPS_SHUTDOWN_PCT=10
DRY_RUN=0

usage() {
  cat <<'USAGE'
Usage: scripts/configure-power.sh --rootfs DIR [--charge-stop 80] [--charge-start 60]
                                  [--ups-shutdown 10] [--dry-run]

Installs the battery charge limiter and UPS shutdown guard (script, /etc/default
drop-in, systemd service and timer) into DIR (/ for a live system).

  --rootfs DIR         target rootfs directory
  --charge-stop PCT    stop charging at or above PCT percent (default: 80)
  --charge-start PCT   resume charging at or below PCT percent (default: 60)
  --ups-shutdown PCT   power off at or below PCT while discharging (default: 10)
  --dry-run            print the resolved settings and planned actions, then exit
  -h, --help           show this help
USAGE
}

die() { echo "configure-power: $*" >&2; exit 1; }

pct() {
  [[ "$2" =~ ^([1-9][0-9]?|100)$ ]] \
    || die "$1 must be an integer between 1 and 100, got: $2"
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --rootfs)
      [[ $# -ge 2 && -n "$2" ]] || die "--rootfs requires a directory"
      ROOTFS="$2"
      shift 2
      ;;
    --charge-stop)
      [[ $# -ge 2 && -n "$2" ]] || die "--charge-stop requires a percentage"
      CHARGE_STOP_PCT="$2"
      shift 2
      ;;
    --charge-start)
      [[ $# -ge 2 && -n "$2" ]] || die "--charge-start requires a percentage"
      CHARGE_START_PCT="$2"
      shift 2
      ;;
    --ups-shutdown)
      [[ $# -ge 2 && -n "$2" ]] || die "--ups-shutdown requires a percentage"
      UPS_SHUTDOWN_PCT="$2"
      shift 2
      ;;
    --dry-run) DRY_RUN=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) die "unknown argument: $1" ;;
  esac
done

[[ -n "$ROOTFS" ]] || die "--rootfs is required"
pct --charge-stop "$CHARGE_STOP_PCT"
pct --charge-start "$CHARGE_START_PCT"
pct --ups-shutdown "$UPS_SHUTDOWN_PCT"
((UPS_SHUTDOWN_PCT < CHARGE_START_PCT)) \
  || die "--ups-shutdown ($UPS_SHUTDOWN_PCT) must be lower than --charge-start ($CHARGE_START_PCT)"
((CHARGE_START_PCT < CHARGE_STOP_PCT)) \
  || die "--charge-start ($CHARGE_START_PCT) must be lower than --charge-stop ($CHARGE_STOP_PCT)"

ROOTFS="${ROOTFS%/}"

if [[ "$DRY_RUN" -eq 1 ]]; then
  echo "configure-power: dry run, nothing will be written"
  printf '  rootfs:       %s\n' "${ROOTFS:-/}"
  printf '  charge-stop:  %s\n' "$CHARGE_STOP_PCT"
  printf '  charge-start: %s\n' "$CHARGE_START_PCT"
  printf '  ups-shutdown: %s\n' "$UPS_SHUTDOWN_PCT"
  echo "planned actions:"
  printf '  install -m 0755 vayu-power-guard.sh -> %s/usr/local/sbin/vayu-power-guard.sh\n' "$ROOTFS"
  printf '  write %s/etc/default/vayu-power-guard (CHARGE_STOP_PCT=%s CHARGE_START_PCT=%s UPS_SHUTDOWN_PCT=%s)\n' \
    "$ROOTFS" "$CHARGE_STOP_PCT" "$CHARGE_START_PCT" "$UPS_SHUTDOWN_PCT"
  printf '  install -m 0644 vayu-power-guard.service and vayu-power-guard.timer\n'
  printf '  enable vayu-power-guard.timer in %s/etc/systemd/system/timers.target.wants\n' "$ROOTFS"
  exit 0
fi

ROOTFS="${ROOTFS:-/}"
[[ -d "$ROOTFS" ]] || die "rootfs directory not found: $ROOTFS"

install -D -m 0755 "$OVERLAY_DIR/usr/local/sbin/vayu-power-guard.sh" \
  "$ROOTFS/usr/local/sbin/vayu-power-guard.sh"

install -d "$ROOTFS/etc/default"
cat > "$ROOTFS/etc/default/vayu-power-guard" <<EOF
CHARGE_STOP_PCT=$CHARGE_STOP_PCT
CHARGE_START_PCT=$CHARGE_START_PCT
UPS_SHUTDOWN_PCT=$UPS_SHUTDOWN_PCT
EOF
chmod 0644 "$ROOTFS/etc/default/vayu-power-guard"

install -d "$ROOTFS/etc/systemd/system/timers.target.wants"
install -D -m 0644 "$OVERLAY_DIR/etc/systemd/system/vayu-power-guard.service" \
  "$ROOTFS/etc/systemd/system/vayu-power-guard.service"
install -D -m 0644 "$OVERLAY_DIR/etc/systemd/system/vayu-power-guard.timer" \
  "$ROOTFS/etc/systemd/system/vayu-power-guard.timer"
ln -sfn /etc/systemd/system/vayu-power-guard.timer \
  "$ROOTFS/etc/systemd/system/timers.target.wants/vayu-power-guard.timer"

echo "configure-power: power overlay installed into ${ROOTFS} (stop $CHARGE_STOP_PCT%, start $CHARGE_START_PCT%, ups $UPS_SHUTDOWN_PCT%)"
