#!/usr/bin/env bash
# Install the Ubuntu packages required to build the SM8150 mainline kernel natively on arm64.
set -euo pipefail

PACKAGES=(
  build-essential bc bison flex libssl-dev libelf-dev device-tree-compiler
  lz4 kmod cpio git python3 zstd
)

usage() {
  cat <<'USAGE'
Usage: scripts/setup-build-deps.sh [--dry-run]

Installs the Ubuntu packages needed to build the SM8150 mainline kernel, its
device trees and modules on ARM64:
  build-essential bc bison flex libssl-dev libelf-dev device-tree-compiler
  lz4 kmod cpio git python3 zstd

  --dry-run  print the apt-get commands without running them
USAGE
}

die() { echo "setup-build-deps: $*" >&2; exit 1; }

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

run sudo apt-get update || echo "setup-build-deps: warning: apt-get update reported errors; continuing with install" >&2
run sudo apt-get install -y --no-install-recommends "${PACKAGES[@]}"

if [[ "$DRY_RUN" -eq 1 ]]; then
  echo "setup-build-deps: dry run, nothing was installed"
else
  echo "setup-build-deps: build dependencies installed"
fi
