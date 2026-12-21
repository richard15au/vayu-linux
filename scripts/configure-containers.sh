#!/usr/bin/env bash
# Install the containers overlay (Docker daemon config, health script, first-boot
# docker init unit) into a rootfs.
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
REPO_ROOT=$(cd "$SCRIPT_DIR/.." && pwd)
OVERLAY_DIR="$REPO_ROOT/overlay/containers"

ROOTFS=""
ADMIN_USER="vayu"
DRY_RUN=0

usage() {
  cat <<'USAGE'
Usage: scripts/configure-containers.sh --rootfs DIR [--user vayu] [--dry-run]

Installs the Docker daemon config, the vayu health script and the first-boot docker
init unit into DIR (/ for a live system).

  --rootfs DIR   target rootfs directory
  --user USER    user added to the docker group (default: vayu)
  --dry-run      print the resolved settings and planned actions, then exit
  -h, --help     show this help
USAGE
}

die() { echo "configure-containers: $*" >&2; exit 1; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    --rootfs)
      [[ $# -ge 2 && -n "$2" ]] || die "--rootfs requires a directory"
      ROOTFS="$2"
      shift 2
      ;;
    --user)
      [[ $# -ge 2 && -n "$2" ]] || die "--user requires a login name"
      ADMIN_USER="$2"
      shift 2
      ;;
    --dry-run) DRY_RUN=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) die "unknown argument: $1" ;;
  esac
done

[[ -n "$ROOTFS" ]] || die "--rootfs is required"
[[ "$ADMIN_USER" =~ ^[a-z_][a-z0-9_-]*$ ]] \
  || die "--user must be a valid login name (^[a-z_][a-z0-9_-]*\$), got: $ADMIN_USER"

ROOTFS="${ROOTFS%/}"
if [[ "$DRY_RUN" -eq 1 ]]; then
  echo "configure-containers: dry run, nothing will be written"
  printf '  rootfs:     %s\n' "${ROOTFS:-/}"
  printf '  user:       %s\n' "$ADMIN_USER"
  echo "planned actions:"
  printf '  install -m 0644 daemon.json -> %s/etc/docker/daemon.json\n' "$ROOTFS"
  printf '  install -m 0755 vayu-health.sh -> %s/usr/local/bin/vayu-health.sh\n' "$ROOTFS"
  printf '  render %s/etc/systemd/system/vayu-docker-init.service (ADMIN_USER=%s)\n' \
    "$ROOTFS" "$ADMIN_USER"
  printf '  enable vayu-docker-init.service in %s/etc/systemd/system/multi-user.target.wants\n' \
    "$ROOTFS"
  exit 0
fi

ROOTFS="${ROOTFS:-/}"
[[ -d "$ROOTFS" ]] || die "rootfs directory not found: $ROOTFS"

install -D -m 0644 "$OVERLAY_DIR/etc/docker/daemon.json" \
  "$ROOTFS/etc/docker/daemon.json"
install -D -m 0755 "$OVERLAY_DIR/usr/local/bin/vayu-health.sh" \
  "$ROOTFS/usr/local/bin/vayu-health.sh"

install -d "$ROOTFS/etc/systemd/system/multi-user.target.wants"
# --user is already restricted to [a-z0-9_-], so the replacement is sed-safe.
sed "s/@ADMIN_USER@/$ADMIN_USER/g" \
  "$OVERLAY_DIR/etc/systemd/system/vayu-docker-init.service" \
  > "$ROOTFS/etc/systemd/system/vayu-docker-init.service"
chmod 0644 "$ROOTFS/etc/systemd/system/vayu-docker-init.service"
ln -sfn /etc/systemd/system/vayu-docker-init.service \
  "$ROOTFS/etc/systemd/system/multi-user.target.wants/vayu-docker-init.service"

echo "configure-containers: containers overlay installed into ${ROOTFS} (user ${ADMIN_USER})"
