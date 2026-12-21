#!/usr/bin/env bash
# Verify and flash a built Debian rootfs and panel-specific boot image to a vayu device.
set -euo pipefail

PANELS=(tianma huaxing)

usage() {
  cat <<'USAGE'
Usage: scripts/flash-linux.sh <image-dir> --panel tianma|huaxing [--dry-run] [--yes] [--reboot]

Verifies <image-dir>/SHA256SUMS and then flashes
<image-dir>/boot-<panel>.img to boot and <image-dir>/rootfs.simg to userdata.

  --panel NAME  display panel the boot image was built for (tianma or huaxing)
  --dry-run     print the fastboot commands without executing them
  --yes         skip the interactive confirmation prompt
  --reboot      run 'fastboot reboot' after flashing
USAGE
}

die() { echo "flash-linux: $*" >&2; exit 1; }

IMAGE_DIR=""
PANEL=""
DRY_RUN=0
ASSUME_YES=0
REBOOT=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --panel)
      [[ $# -ge 2 && -n "$2" ]] || die "--panel requires a value"
      PANEL="$2"
      shift 2
      ;;
    --dry-run) DRY_RUN=1; shift ;;
    --yes) ASSUME_YES=1; shift ;;
    --reboot) REBOOT=1; shift ;;
    -h|--help) usage; exit 0 ;;
    -*) die "unknown option: $1" ;;
    *)
      [[ -z "$IMAGE_DIR" ]] || die "unexpected argument: $1"
      IMAGE_DIR="$1"
      shift
      ;;
  esac
done

[[ -n "$IMAGE_DIR" ]] || { usage >&2; exit 1; }
[[ -n "$PANEL" ]] || die "--panel is required (tianma or huaxing)"

panel_ok=0
for p in "${PANELS[@]}"; do
  if [[ "$PANEL" == "$p" ]]; then
    panel_ok=1
  fi
done
[[ "$panel_ok" -eq 1 ]] || die "invalid --panel '$PANEL'; expected tianma or huaxing"

[[ -d "$IMAGE_DIR" ]] || die "image directory not found: $IMAGE_DIR"
IMAGE_DIR=$(cd "$IMAGE_DIR" && pwd)

for tool in fastboot sha256sum; do
  command -v "$tool" >/dev/null 2>&1 || die "required command not found: $tool"
done

[[ -f "$IMAGE_DIR/SHA256SUMS" ]] || die "missing $IMAGE_DIR/SHA256SUMS"
( cd "$IMAGE_DIR" && sha256sum -c --quiet SHA256SUMS ) || die "checksum verification failed for $IMAGE_DIR; aborting"

BOOT_IMG="$IMAGE_DIR/boot-$PANEL.img"
ROOTFS_IMG="$IMAGE_DIR/rootfs.simg"
[[ -s "$BOOT_IMG" ]] || die "missing or empty boot image: $BOOT_IMG"
[[ -s "$ROOTFS_IMG" ]] || die "missing or empty rootfs image: $ROOTFS_IMG"

if [[ "$DRY_RUN" -eq 1 ]]; then
  echo "flash-linux: dry run, nothing will be flashed"
elif [[ "$ASSUME_YES" -eq 0 ]]; then
  printf "Flashing userdata WIPES Android and all data on the device. Type 'yes' to continue: " >&2
  read -r answer || answer=""
  [[ "$answer" == "yes" ]] || die "aborted by user"
fi

run() {
  printf '%q ' "$@"
  printf '\n'
  if [[ "$DRY_RUN" -eq 0 ]]; then
    "$@"
  fi
}

run fastboot flash boot "$BOOT_IMG"
run fastboot flash userdata "$ROOTFS_IMG"
if [[ "$REBOOT" -eq 1 ]]; then
  run fastboot reboot
fi

if [[ "$DRY_RUN" -eq 1 ]]; then
  echo "flash-linux: dry run complete"
else
  echo "flash-linux: flashed $PANEL boot image and rootfs"
fi
