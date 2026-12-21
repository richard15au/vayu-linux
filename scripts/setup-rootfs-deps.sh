#!/usr/bin/env bash
# Install the Ubuntu packages required to build the Debian ARM64 rootfs and boot images.
set -euo pipefail

PACKAGES=(
  debootstrap mkbootimg android-sdk-libsparse-utils e2fsprogs cpio gzip
)

usage() {
  cat <<'USAGE'
Usage: scripts/setup-rootfs-deps.sh [--dry-run]

Installs the Ubuntu packages needed to bootstrap the Debian ARM64 rootfs and to
package the vayu boot images:
  debootstrap mkbootimg android-sdk-libsparse-utils e2fsprogs cpio gzip

  --dry-run  print the apt-get commands without running them
USAGE
}

die() { echo "setup-rootfs-deps: $*" >&2; exit 1; }

DRY_RUN=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --dry-run) DRY_RUN=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) die "unknown argument: $1" ;;
  esac
done

run() {
  printf '%q ' "$@"
  printf '\n'
  if [[ "$DRY_RUN" -eq 0 ]]; then
    "$@"
  fi
}

run sudo apt-get update || echo "setup-rootfs-deps: warning: apt-get update reported errors; continuing with install" >&2
run sudo apt-get install -y --no-install-recommends "${PACKAGES[@]}"

if [[ "$DRY_RUN" -eq 1 ]]; then
  echo "setup-rootfs-deps: dry run, nothing was installed"
else
  echo "setup-rootfs-deps: rootfs build dependencies installed"
fi
