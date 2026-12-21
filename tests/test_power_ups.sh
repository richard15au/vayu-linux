#!/usr/bin/env bash
# Tests for the power/UPS overlay (charge limit + UPS shutdown) and scripts/configure-power.sh.
set -euo pipefail

REPO_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
SCRIPTS="$REPO_ROOT/scripts"
OVERLAY="$REPO_ROOT/overlay/power"
GUARD="$OVERLAY/usr/local/sbin/vayu-power-guard.sh"
CONFIGURE=(bash "$SCRIPTS/configure-power.sh")

TMP_DIR=$(mktemp -d)
trap 'rm -rf "$TMP_DIR"' EXIT

passed=0
fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
ok() { passed=$((passed + 1)); printf 'ok - %s\n' "$1"; }

no_conf="$TMP_DIR/no-such-conf"
SHUTDOWN_LOG="$TMP_DIR/shutdown-called"
FAKE_SHUTDOWN="$TMP_DIR/fake-shutdown"
printf '#!/usr/bin/env bash\necho called >> %s\n' "$SHUTDOWN_LOG" > "$FAKE_SHUTDOWN"
chmod +x "$FAKE_SHUTDOWN"

# make_battery DIR CAPACITY STATUS SUSPEND
make_battery() {
  mkdir -p "$1/battery"
  printf '%s\n' "$2" > "$1/battery/capacity"
  printf '%s\n' "$3" > "$1/battery/status"
  printf '%s\n' "$4" > "$1/battery/input_suspend"
}

# run_guard DIR [CONF]
run_guard() {
  POWER_SUPPLY_DIR="$1" POWER_GUARD_CONF="${2:-$no_conf}" \
    SHUTDOWN_CMD="$FAKE_SHUTDOWN" bash "$GUARD" --once
}

# a) At or above the stop threshold charging is disabled, no shutdown.
make_battery "$TMP_DIR/supply-a" 85 Charging 0
run_guard "$TMP_DIR/supply-a" > "$TMP_DIR/a.log"
[[ "$(cat "$TMP_DIR/supply-a/battery/input_suspend")" == 1 ]] \
  || fail "85% Charging should write 1 to input_suspend"
[[ ! -e "$SHUTDOWN_LOG" ]] || fail "85% Charging must not trigger a shutdown"
ok "capacity >= charge-stop disables charging and does not shut down"

# b) At or below the start threshold charging is re-enabled, no shutdown.
make_battery "$TMP_DIR/supply-b" 55 "Not charging" 1
run_guard "$TMP_DIR/supply-b" > "$TMP_DIR/b.log"
[[ "$(cat "$TMP_DIR/supply-b/battery/input_suspend")" == 0 ]] \
  || fail "55% Not charging should write 0 to input_suspend"
[[ ! -e "$SHUTDOWN_LOG" ]] || fail "55% Not charging must not trigger a shutdown"
ok "capacity <= charge-start re-enables charging without shutting down"

# c) A discharging battery at or below the UPS threshold powers off.
make_battery "$TMP_DIR/supply-c" 8 Discharging 0
run_guard "$TMP_DIR/supply-c" > "$TMP_DIR/c.log"
[[ -s "$SHUTDOWN_LOG" ]] || fail "8% Discharging should have called SHUTDOWN_CMD"
grep -q 'critical battery' "$TMP_DIR/c.log" \
  || fail "the shutdown must log a critical battery message"
ok "critical discharging battery calls SHUTDOWN_CMD"

# d) The same capacity while charging keeps running and re-enables charging.
rm -f "$SHUTDOWN_LOG"
make_battery "$TMP_DIR/supply-d" 8 Charging 1
run_guard "$TMP_DIR/supply-d" > "$TMP_DIR/d.log"
[[ ! -e "$SHUTDOWN_LOG" ]] || fail "8% Charging must not trigger a shutdown"
[[ "$(cat "$TMP_DIR/supply-d/battery/input_suspend")" == 0 ]] \
  || fail "8% Charging should write 0 to input_suspend"
ok "critical capacity while charging does not shut down"

# e) --dry-run plans without writing, a real run installs the overlay.
DRY_LOG="$TMP_DIR/dry.log"
if ! "${CONFIGURE[@]}" --rootfs "$TMP_DIR/not-created" --charge-stop 75 \
     --charge-start 55 --ups-shutdown 15 --dry-run > "$DRY_LOG" 2>&1; then
  cat "$DRY_LOG" >&2
  fail "configure-power.sh --dry-run failed"
fi
grep -qE '^  charge-stop: +75$' "$DRY_LOG" || fail "the dry run did not print charge-stop"
grep -qE '^  charge-start: +55$' "$DRY_LOG" || fail "the dry run did not print charge-start"
grep -qE '^  ups-shutdown: +15$' "$DRY_LOG" || fail "the dry run did not print ups-shutdown"
[[ ! -e "$TMP_DIR/not-created" ]] || fail "configure-power.sh --dry-run must not write anything"

ROOTFS="$TMP_DIR/rootfs"
mkdir -p "$ROOTFS"
if ! "${CONFIGURE[@]}" --rootfs "$ROOTFS" --charge-stop 75 --charge-start 55 \
     --ups-shutdown 15 > "$TMP_DIR/install.log" 2>&1; then
  cat "$TMP_DIR/install.log" >&2
  fail "configure-power.sh failed on a temp rootfs"
fi
INSTALLED="$ROOTFS/usr/local/sbin/vayu-power-guard.sh"
[[ -f "$INSTALLED" && -x "$INSTALLED" ]] \
  || fail "vayu-power-guard.sh was not installed as an executable"
[[ "$(stat -c %a "$INSTALLED")" == "755" ]] || fail "vayu-power-guard.sh mode is not 0755"
DEFAULTS="$ROOTFS/etc/default/vayu-power-guard"
[[ "$(stat -c %a "$DEFAULTS")" == "644" ]] || fail "etc/default/vayu-power-guard mode is not 0644"
grep -q '^CHARGE_STOP_PCT=75$' "$DEFAULTS" || fail "the drop-in is missing CHARGE_STOP_PCT=75"
grep -q '^CHARGE_START_PCT=55$' "$DEFAULTS" || fail "the drop-in is missing CHARGE_START_PCT=55"
grep -q '^UPS_SHUTDOWN_PCT=15$' "$DEFAULTS" || fail "the drop-in is missing UPS_SHUTDOWN_PCT=15"
UNIT="$ROOTFS/etc/systemd/system/vayu-power-guard.service"
TIMER="$ROOTFS/etc/systemd/system/vayu-power-guard.timer"
for f in "$UNIT" "$TIMER"; do
  [[ -f "$f" ]] || fail "missing unit file: $f"
  [[ "$(stat -c %a "$f")" == "644" ]] || fail "$(basename "$f") mode is not 0644"
done
grep -q '^Type=oneshot$' "$UNIT" || fail "the service is not Type=oneshot"
grep -q '^ExecStart=/usr/local/sbin/vayu-power-guard\.sh --once$' "$UNIT" \
  || fail "the service does not run vayu-power-guard.sh --once"
grep -q '^OnBootSec=30s$' "$TIMER" || fail "the timer is missing OnBootSec=30s"
grep -q '^OnUnitActiveSec=60s$' "$TIMER" || fail "the timer is missing OnUnitActiveSec=60s"
grep -q '^Unit=vayu-power-guard\.service$' "$TIMER" || fail "the timer is missing Unit="
grep -q '^WantedBy=timers\.target$' "$TIMER" || fail "the timer is not wanted by timers.target"
TIMER_LINK="$ROOTFS/etc/systemd/system/timers.target.wants/vayu-power-guard.timer"
[[ -L "$TIMER_LINK" ]] || fail "the power guard timer is not enabled"
[[ "$(readlink "$TIMER_LINK")" == "/etc/systemd/system/vayu-power-guard.timer" ]] \
  || fail "the timer symlink points at $(readlink "$TIMER_LINK")"

# The installed drop-in is what the guard enforces: 76% disables charging at stop 75.
make_battery "$TMP_DIR/supply-e" 76 Charging 0
run_guard "$TMP_DIR/supply-e" "$DEFAULTS" > "$TMP_DIR/e.log"
[[ "$(cat "$TMP_DIR/supply-e/battery/input_suspend")" == 1 ]] \
  || fail "the installed drop-in thresholds are not honoured"
ok "configure-power.sh plans in dry-run mode and installs the overlay"

# f) Threshold ranges and ordering are validated.
if "${CONFIGURE[@]}" --rootfs "$TMP_DIR/absent" --charge-start 85 --charge-stop 80 \
     --dry-run > "$TMP_DIR/bad-order.log" 2>&1; then
  fail "configure-power.sh should reject --charge-start >= --charge-stop"
fi
if "${CONFIGURE[@]}" --rootfs "$TMP_DIR/absent" --ups-shutdown 60 --charge-start 60 \
     --dry-run > "$TMP_DIR/bad-ups.log" 2>&1; then
  fail "configure-power.sh should reject --ups-shutdown >= --charge-start"
fi
for bad in 0 101 abc ""; do
  if "${CONFIGURE[@]}" --rootfs "$TMP_DIR/absent" --charge-stop "$bad" \
       --dry-run > "$TMP_DIR/bad-pct.log" 2>&1; then
    fail "configure-power.sh should reject --charge-stop '$bad'"
  fi
done
if "${CONFIGURE[@]}" --dry-run > "$TMP_DIR/no-rootfs.log" 2>&1; then
  fail "configure-power.sh should require --rootfs"
fi
ok "configure-power.sh rejects invalid thresholds"

printf '\nall %d test cases passed\n' "$passed"
