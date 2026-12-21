#!/usr/bin/env bash
# Tests for the containers overlay and scripts/configure-containers.sh.
set -euo pipefail

REPO_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
SCRIPTS="$REPO_ROOT/scripts"
OVERLAY="$REPO_ROOT/overlay/containers"
CONFIGURE=(bash "$SCRIPTS/configure-containers.sh")
HEALTH="$OVERLAY/usr/local/bin/vayu-health.sh"
DAEMON_JSON="$OVERLAY/etc/docker/daemon.json"
INIT_UNIT="$OVERLAY/etc/systemd/system/vayu-docker-init.service"

TMP_DIR=$(mktemp -d)
trap 'rm -rf "$TMP_DIR"' EXIT

passed=0
fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
ok() { passed=$((passed + 1)); printf 'ok - %s\n' "$1"; }

# a) daemon.json is valid JSON with the expected Docker settings.
for f in "$DAEMON_JSON" "$HEALTH" "$INIT_UNIT"; do
  [[ -f "$f" ]] || fail "missing overlay file: $f"
done
python3 -m json.tool "$DAEMON_JSON" > /dev/null || fail "daemon.json is not valid JSON"
python3 - "$DAEMON_JSON" <<'PY' || fail "daemon.json does not carry the expected settings"
import json, sys

with open(sys.argv[1]) as handle:
    cfg = json.load(handle)
assert cfg["storage-driver"] == "overlay2", cfg
assert cfg["log-driver"] == "json-file", cfg
assert cfg["log-opts"]["max-size"] == "10m", cfg
assert cfg["live-restore"] is True, cfg
PY
ok "daemon.json is valid JSON with overlay2, json-file 10m and live-restore"

# b) vayu-health.sh parses and runs with a mocked battery, and without one.
bash -n "$HEALTH" || fail "vayu-health.sh failed bash -n"
POWER_SUPPLY_DIR="$TMP_DIR/power_supply"
mkdir -p "$POWER_SUPPLY_DIR/BAT0"
printf '42\n' > "$POWER_SUPPLY_DIR/BAT0/capacity"
printf 'Charging\n' > "$POWER_SUPPLY_DIR/BAT0/status"
HEALTH_LOG="$TMP_DIR/health.log"
if ! POWER_SUPPLY_DIR="$POWER_SUPPLY_DIR" bash "$HEALTH" > "$HEALTH_LOG" 2>&1; then
  cat "$HEALTH_LOG" >&2
  fail "vayu-health.sh failed with a mocked power supply"
fi
for label in battery memory disk docker; do
  grep -q "^$label:" "$HEALTH_LOG" || fail "vayu-health.sh printed no '$label:' line"
done
grep -q '^battery: 42% (Charging)$' "$HEALTH_LOG" \
  || fail "vayu-health.sh did not read the mocked battery"
NO_BAT_LOG="$TMP_DIR/health-no-battery.log"
if ! POWER_SUPPLY_DIR="$TMP_DIR/no-such-power-supply" bash "$HEALTH" \
     > "$NO_BAT_LOG" 2>&1; then
  cat "$NO_BAT_LOG" >&2
  fail "vayu-health.sh failed without a battery"
fi
grep -q '^battery: n/a$' "$NO_BAT_LOG" \
  || fail "vayu-health.sh should print 'battery: n/a' when there is no battery"
ok "vayu-health.sh runs with and without a battery"

# c) --dry-run prints the resolved settings and planned actions, and writes nothing.
DRY_LOG="$TMP_DIR/dry-run.log"
if ! "${CONFIGURE[@]}" --rootfs "$TMP_DIR/not-created" --user vayutest --dry-run \
     > "$DRY_LOG" 2>&1; then
  cat "$DRY_LOG" >&2
  fail "configure-containers.sh --dry-run failed"
fi
grep -qE '^  user: +vayutest$' "$DRY_LOG" \
  || fail "the dry run did not print the resolved user"
grep -qF 'daemon.json' "$DRY_LOG" || fail "the dry run did not plan daemon.json"
grep -qF 'vayu-health.sh ->' "$DRY_LOG" \
  || fail "the dry run did not plan vayu-health.sh"
grep -qF 'vayu-docker-init.service' "$DRY_LOG" \
  || fail "the dry run did not plan the docker init unit"
[[ ! -e "$TMP_DIR/not-created" ]] \
  || fail "configure-containers.sh --dry-run must not write anything"
ok "configure-containers.sh --dry-run prints planned actions"

# d) A real run populates a temp rootfs.
ROOTFS="$TMP_DIR/rootfs"
mkdir -p "$ROOTFS"
if ! "${CONFIGURE[@]}" --rootfs "$ROOTFS" --user vayutest \
     > "$TMP_DIR/install.log" 2>&1; then
  cat "$TMP_DIR/install.log" >&2
  fail "configure-containers.sh failed on a temp rootfs"
fi
[[ -f "$ROOTFS/etc/docker/daemon.json" ]] || fail "daemon.json was not installed"
[[ "$(stat -c %a "$ROOTFS/etc/docker/daemon.json")" == "644" ]] \
  || fail "daemon.json mode is not 0644"
INSTALLED_HEALTH="$ROOTFS/usr/local/bin/vayu-health.sh"
[[ -f "$INSTALLED_HEALTH" && -x "$INSTALLED_HEALTH" ]] \
  || fail "vayu-health.sh was not installed as an executable"
[[ "$(stat -c %a "$INSTALLED_HEALTH")" == "755" ]] \
  || fail "vayu-health.sh mode is not 0755"
UNIT="$ROOTFS/etc/systemd/system/vayu-docker-init.service"
[[ -f "$UNIT" ]] || fail "vayu-docker-init.service was not rendered"
[[ "$(stat -c %a "$UNIT")" == "644" ]] || fail "the docker init unit mode is not 0644"
grep -q 'usermod -aG docker vayutest' "$UNIT" \
  || fail "the rendered unit does not add --user to the docker group"
if grep -q '@ADMIN_USER@' "$UNIT"; then
  fail "the rendered unit still contains the @ADMIN_USER@ placeholder"
fi
grep -q '^ConditionPathExists=!/etc/vayu-docker-ready$' "$UNIT" \
  || fail "the docker init unit is not guarded by /etc/vayu-docker-ready"
LINK="$ROOTFS/etc/systemd/system/multi-user.target.wants/vayu-docker-init.service"
[[ -L "$LINK" ]] || fail "vayu-docker-init.service is not enabled"
[[ "$(readlink "$LINK")" == "/etc/systemd/system/vayu-docker-init.service" ]] \
  || fail "vayu-docker-init.service symlink points at $(readlink "$LINK")"
ok "configure-containers.sh populates a temp rootfs"

# e) Invalid --user values and unknown arguments are rejected.
for bad in "Vayu" "bad user" "-root" "1user" "va.yu"; do
  if "${CONFIGURE[@]}" --rootfs "$TMP_DIR/absent" --user "$bad" --dry-run \
       > "$TMP_DIR/bad-user.log" 2>&1; then
    fail "configure-containers.sh should reject --user '$bad'"
  fi
  grep -q -- '--user' "$TMP_DIR/bad-user.log" \
    || fail "the rejection of --user '$bad' should name the flag"
done
if "${CONFIGURE[@]}" --rootfs "$TMP_DIR/absent" --bogus > "$TMP_DIR/bad-arg.log" 2>&1; then
  fail "configure-containers.sh should reject an unknown argument"
fi
grep -q 'unknown argument' "$TMP_DIR/bad-arg.log" \
  || fail "the unknown-argument error should say so"
if "${CONFIGURE[@]}" --dry-run > "$TMP_DIR/no-rootfs.log" 2>&1; then
  fail "configure-containers.sh should require --rootfs"
fi
ok "configure-containers.sh rejects invalid input"

printf '\nall %d test cases passed\n' "$passed"
