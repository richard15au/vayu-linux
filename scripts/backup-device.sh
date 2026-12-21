#!/usr/bin/env bash
# Dump critical vayu partitions and Qualcomm firmware blobs into a verifiable backup directory.
set -euo pipefail

# Stop Windows Git Bash from rewriting Android paths such as /vendor/firmware.
export MSYS_NO_PATHCONV=1

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
REPO_ROOT=$(cd "$SCRIPT_DIR/.." && pwd)
OUT_DIR="$REPO_ROOT/backups/$(date +%Y%m%d-%H%M%S)"

PARTITIONS=(boot dtbo vbmeta vbmeta_system recovery persist modemst1 modemst2 fsg fsc)

usage() {
  cat <<'USAGE'
Usage: scripts/backup-device.sh [--out-dir DIR]

Runs scripts/preflight.sh, dumps the critical partitions to <DIR>/partitions/,
extracts /vendor/firmware_mnt/image and /vendor/firmware into <DIR>/firmware/,
then writes and verifies <DIR>/SHA256SUMS.
(default DIR: backups/<YYYYMMDD-HHMMSS>)
USAGE
}

die() { echo "backup-device: $*" >&2; exit 1; }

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

ADB=(adb)
if [[ -n "${ADB_SERIAL:-}" ]]; then
  ADB+=(-s "$ADB_SERIAL")
fi

bash "$SCRIPT_DIR/preflight.sh" --out-dir "$OUT_DIR"

mkdir -p "$OUT_DIR/partitions"
for part in "${PARTITIONS[@]}"; do
  img="$OUT_DIR/partitions/$part.img"
  "${ADB[@]}" exec-out su -c "cat /dev/block/by-name/$part" > "$img"
  [[ -s "$img" ]] || die "partition dump failed: $img is missing or empty"
  printf 'backup-device: %s (%s bytes)\n' "$part" "$(wc -c < "$img")"
done

fetch_firmware() {
  local remote="$1" dest="$2"
  mkdir -p "$dest"
  "${ADB[@]}" exec-out su -c "tar -C $remote -cf - ." | tar -C "$dest" -xf -
  [[ -n "$(ls -A "$dest")" ]] || die "no firmware blobs extracted from $remote"
}

fetch_firmware /vendor/firmware_mnt/image "$OUT_DIR/firmware/firmware_mnt-image"
fetch_firmware /vendor/firmware "$OUT_DIR/firmware/vendor-firmware"

(
  cd "$OUT_DIR"
  sha256sum partitions/*.img > SHA256SUMS
  sha256sum -c --quiet SHA256SUMS
) || die "could not write or verify $OUT_DIR/SHA256SUMS"

echo "backup-device: backup complete in $OUT_DIR"
