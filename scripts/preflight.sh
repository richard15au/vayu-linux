#!/usr/bin/env bash
# Verify a rooted Xiaomi Poco X3 Pro (vayu) is reachable over adb and write a device report.
set -euo pipefail

# Stop Windows Git Bash from rewriting Android paths such as /dev/block/by-name.
export MSYS_NO_PATHCONV=1

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
REPO_ROOT=$(cd "$SCRIPT_DIR/.." && pwd)
OUT_DIR="$REPO_ROOT/backups/$(date +%Y%m%d-%H%M%S)"

usage() {
  cat <<'USAGE'
Usage: scripts/preflight.sh [--out-dir DIR]

Verifies host tools (adb, fastboot, sha256sum), that the connected device is a
rooted Xiaomi Poco X3 Pro (vayu), and writes a hardware/partition report to
<DIR>/device-info.txt (default: backups/<YYYYMMDD-HHMMSS>).

Set ADB_SERIAL to target one device over USB or TCP/IP
(e.g. ADB_SERIAL=192.168.1.50:5555).
USAGE
}

die() { echo "preflight: $*" >&2; exit 1; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    --out-dir)
      [[ $# -ge 2 && -n "$2" ]] || die "--out-dir requires a directory"
      OUT_DIR="$2"
      shift 2
      ;;
    -h|--help) usage; exit 0 ;;
    *) die "unknown argument: $1" ;;
  esac
done

for tool in adb fastboot sha256sum; do
  command -v "$tool" >/dev/null 2>&1 || die "required command not found: $tool"
done

ADB=(adb)
if [[ -n "${ADB_SERIAL:-}" ]]; then
  ADB+=(-s "$ADB_SERIAL")
fi

read_prop() {
  "${ADB[@]}" shell getprop "$1" 2>/dev/null | tr -d '\r\n' || true
}

codename=$(read_prop ro.product.device)
[[ -n "$codename" ]] || codename=$(read_prop ro.build.product)
[[ -n "$codename" ]] || die "no adb device detected (set ADB_SERIAL if several devices are attached)"
[[ "$codename" == "vayu" ]] || die "connected device is '$codename', expected 'vayu'; aborting"

root_id=$("${ADB[@]}" shell su -c id 2>/dev/null | tr -d '\r' || true)
[[ "$root_id" == *uid=0* ]] || die "root required: 'adb shell su -c id' returned '${root_id:-<empty>}', expected uid=0"

flash_locked=$(read_prop ro.boot.flash.locked)
verified_state=$(read_prop ro.boot.verifiedbootstate)
slot_suffix=$(read_prop ro.boot.slot_suffix)

mem_total=$("${ADB[@]}" shell cat /proc/meminfo | tr -d '\r' | awk '/^MemTotal:/ { print $2, $3; exit }')
[[ -n "$mem_total" ]] || die "could not read MemTotal from /proc/meminfo"

partitions=$("${ADB[@]}" shell ls /dev/block/by-name | tr -d '\r' | tr -s ' ' '\n' | sed '/^$/d' | sort)
[[ -n "$partitions" ]] || die "could not list /dev/block/by-name"

mkdir -p "$OUT_DIR"
REPORT="$OUT_DIR/device-info.txt"
{
  printf 'timestamp: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  printf 'codename: %s\n' "$codename"
  printf 'adb_serial: %s\n' "${ADB_SERIAL:-default}"
  printf 'bootloader.flash_locked: %s\n' "${flash_locked:-unknown}"
  printf 'bootloader.verified_boot_state: %s\n' "${verified_state:-unknown}"
  printf 'slot_suffix: %s\n' "${slot_suffix:-unknown}"
  printf 'mem_total: %s\n' "$mem_total"
  printf 'partitions:\n'
  printf '%s\n' "$partitions" | sed 's/^/  - /'
} > "$REPORT"

if [[ "$flash_locked" == "1" ]]; then
  echo "preflight: WARNING: bootloader is locked (ro.boot.flash.locked=1); fastboot flashing will fail" >&2
fi

echo "preflight: $codename ok, report written to $REPORT"
