#!/usr/bin/env bash
# Restore backed-up boot, dtbo and vbmeta images to a vayu device over fastboot.
set -euo pipefail

REQUIRED=(boot dtbo vbmeta)

usage() {
  cat <<'USAGE'
Usage: scripts/restore-boot.sh <backup-dir> [--dry-run] [--yes]

Verifies <backup-dir>/SHA256SUMS and then flashes
<backup-dir>/partitions/{boot,dtbo,vbmeta}.img with fastboot.

  --dry-run  print the fastboot commands without executing them
  --yes      skip the interactive confirmation prompt
USAGE
}

die() { echo "restore-boot: $*" >&2; exit 1; }

BACKUP_DIR=""
DRY_RUN=0
ASSUME_YES=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --dry-run) DRY_RUN=1; shift ;;
    --yes) ASSUME_YES=1; shift ;;
    -h|--help) usage; exit 0 ;;
    -*) die "unknown option: $1" ;;
    *)
      [[ -z "$BACKUP_DIR" ]] || die "unexpected argument: $1"
      BACKUP_DIR="$1"
      shift
      ;;
  esac
done

[[ -n "$BACKUP_DIR" ]] || { usage >&2; exit 1; }
[[ -d "$BACKUP_DIR" ]] || die "backup directory not found: $BACKUP_DIR"
BACKUP_DIR=$(cd "$BACKUP_DIR" && pwd)

for tool in fastboot sha256sum; do
  command -v "$tool" >/dev/null 2>&1 || die "required command not found: $tool"
done

[[ -f "$BACKUP_DIR/SHA256SUMS" ]] || die "missing $BACKUP_DIR/SHA256SUMS"
( cd "$BACKUP_DIR" && sha256sum -c --quiet SHA256SUMS ) || die "checksum verification failed for $BACKUP_DIR; aborting"

for part in "${REQUIRED[@]}"; do
  [[ -s "$BACKUP_DIR/partitions/$part.img" ]] || die "missing or empty backup image: $BACKUP_DIR/partitions/$part.img"
done

if [[ "$DRY_RUN" -eq 1 ]]; then
  echo "restore-boot: dry run, nothing will be flashed"
elif [[ "$ASSUME_YES" -eq 0 ]]; then
  read -r -p "Flash boot, dtbo and vbmeta to the connected fastboot device? Type 'yes' to continue: " answer || answer=""
  [[ "$answer" == "yes" ]] || die "aborted by user"
fi

run() {
  printf '%q ' "$@"
  printf '\n'
  if [[ "$DRY_RUN" -eq 0 ]]; then
    "$@"
  fi
}

for part in "${REQUIRED[@]}"; do
  run fastboot flash "$part" "$BACKUP_DIR/partitions/$part.img"
done
