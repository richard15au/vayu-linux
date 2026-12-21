#!/usr/bin/env bash
# Build the mainline SM8150 kernel, vayu DTBs and modules, and stage them with checksums.
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
REPO_ROOT=$(cd "$SCRIPT_DIR/.." && pwd)

KERNEL_REPO="${KERNEL_REPO:-https://gitlab.postmarketos.org/soc/qualcomm-sm8150/linux.git}"
KERNEL_BRANCH="${KERNEL_BRANCH:-v7.0.0-sm8150}"
BASE_CONFIG="$REPO_ROOT/config/kernel/sm8150-base.config"
FRAGMENT="$REPO_ROOT/config/kernel/vayu-server.fragment"
SOURCE_DIR="$REPO_ROOT/.cache/linux"
OUT_ROOT="$REPO_ROOT/build/kernel"
BUILD_DIR="$REPO_ROOT/build/linux"
JOBS="$(nproc 2>/dev/null || echo 2)"
DRY_RUN=0

usage() {
  cat <<'USAGE'
Usage: scripts/build-kernel.sh [--repo URL] [--branch NAME] [--source-dir DIR]
                               [--out-dir DIR] [--jobs N] [--dry-run]

Shallow-clones the SM8150 mainline kernel, merges arm64 defconfig with
config/kernel/vayu-server.fragment, builds Image.gz, sm8150-xiaomi-vayu*.dtb and
modules, then stages them in <out-dir>/<kernelrelease>/ with modules.tar.gz,
config, build-info.txt and verified SHA256SUMS.

  --repo URL        kernel git remote (default: $KERNEL_REPO)
  --branch NAME     kernel branch or tag to build (default: v7.0.0-sm8150)
  --source-dir DIR  kernel checkout (default: .cache/linux)
  --out-dir DIR     staged output root (default: build/kernel)
  --jobs N          parallel make jobs (default: nproc)
  --dry-run         print the resolved settings and planned commands, then exit
  -h, --help        show this help

Builds natively on aarch64; on any other host CROSS_COMPILE is required
(default: aarch64-linux-gnu-).
USAGE
}

die() { echo "build-kernel: $*" >&2; exit 1; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    --repo)
      [[ $# -ge 2 && -n "$2" ]] || die "--repo requires a URL"
      KERNEL_REPO="$2"
      shift 2
      ;;
    --branch)
      [[ $# -ge 2 && -n "$2" ]] || die "--branch requires a name"
      KERNEL_BRANCH="$2"
      shift 2
      ;;
    --source-dir)
      [[ $# -ge 2 && -n "$2" ]] || die "--source-dir requires a directory"
      SOURCE_DIR="$2"
      shift 2
      ;;
    --out-dir)
      [[ $# -ge 2 && -n "$2" ]] || die "--out-dir requires a directory"
      OUT_ROOT="$2"
      shift 2
      ;;
    --jobs)
      [[ $# -ge 2 && -n "$2" ]] || die "--jobs requires a number"
      JOBS="$2"
      shift 2
      ;;
    --dry-run) DRY_RUN=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) die "unknown argument: $1" ;;
  esac
done

[[ "$JOBS" =~ ^[1-9][0-9]*$ ]] || die "--jobs must be a positive integer, got: $JOBS"
[[ -f "$FRAGMENT" ]] || die "kernel config fragment not found: $FRAGMENT"

HOST_ARCH=$(uname -m)
CROSS_PREFIX=""
if [[ "$HOST_ARCH" == "aarch64" ]]; then
  BUILD_MODE="native"
else
  CROSS_PREFIX="${CROSS_COMPILE:-aarch64-linux-gnu-}"
  BUILD_MODE="cross"
fi

# merge_config.sh reads ARCH/CROSS_COMPILE from the environment; make gets them explicitly.
export ARCH=arm64
if [[ -n "$CROSS_PREFIX" ]]; then
  export CROSS_COMPILE="$CROSS_PREFIX"
else
  unset CROSS_COMPILE
fi

MAKE_ARGS=(ARCH=arm64 "O=$BUILD_DIR")
if [[ -n "$CROSS_PREFIX" ]]; then
  MAKE_ARGS+=(CROSS_COMPILE="$CROSS_PREFIX")
fi

if [[ "$DRY_RUN" -eq 1 ]]; then
  echo "build-kernel: dry run, nothing will be cloned or compiled"
  printf '  repo:   %s\n' "$KERNEL_REPO"
  printf '  branch: %s\n' "$KERNEL_BRANCH"
  printf '  source: %s\n' "$SOURCE_DIR"
  printf '  out:    %s\n' "$OUT_ROOT"
  printf '  jobs:   %s\n' "$JOBS"
  printf '  arch:   arm64 (%s build on %s)\n' "$BUILD_MODE" "$HOST_ARCH"
  printf '  frag:   %s\n' "$FRAGMENT"
  echo "planned commands:"
  printf '  git clone --depth 1 --branch %s %s %s\n' "$KERNEL_BRANCH" "$KERNEL_REPO" "$SOURCE_DIR"
  printf '  make %s defconfig\n' "${MAKE_ARGS[*]}"
  printf '  %s/scripts/kconfig/merge_config.sh -m -O %s %s/.config %s\n' \
    "$SOURCE_DIR" "$BUILD_DIR" "$BUILD_DIR" "$FRAGMENT"
  printf '  make %s olddefconfig\n' "${MAKE_ARGS[*]}"
  printf '  make %s -j%s Image.gz qcom/sm8150-xiaomi-vayu-tianma.dtb qcom/sm8150-xiaomi-vayu-huaxing.dtb modules\n' "${MAKE_ARGS[*]}" "$JOBS"
  printf '  make %s -s kernelrelease\n' "${MAKE_ARGS[*]}"
  printf '  make %s INSTALL_MOD_PATH=<tempdir> modules_install\n' "${MAKE_ARGS[*]}"
  printf '  stage Image.gz, dtbs/sm8150-xiaomi-vayu*.dtb, modules.tar.gz, config,\n'
  printf '        build-info.txt and SHA256SUMS into %s/<kernelrelease>/\n' "$OUT_ROOT"
  exit 0
fi

for tool in git make tar sha256sum; do
  command -v "$tool" >/dev/null 2>&1 || die "required command not found: $tool"
done

if [[ -d "$SOURCE_DIR/.git" ]]; then
  echo "build-kernel: updating $SOURCE_DIR from $KERNEL_REPO ($KERNEL_BRANCH)"
  git -C "$SOURCE_DIR" fetch --depth 1 "$KERNEL_REPO" "$KERNEL_BRANCH"
  git -C "$SOURCE_DIR" checkout --force FETCH_HEAD
else
  echo "build-kernel: cloning $KERNEL_REPO ($KERNEL_BRANCH) into $SOURCE_DIR"
  mkdir -p "$(dirname "$SOURCE_DIR")"
  git clone --depth 1 --branch "$KERNEL_BRANCH" "$KERNEL_REPO" "$SOURCE_DIR"
fi

MERGE_CONFIG="$SOURCE_DIR/scripts/kconfig/merge_config.sh"
[[ -f "$MERGE_CONFIG" ]] || die "missing $MERGE_CONFIG in the kernel checkout"

kernel_make() {
  make -C "$SOURCE_DIR" "${MAKE_ARGS[@]}" "$@"
}

mkdir -p "$BUILD_DIR"
if [[ -f "$BASE_CONFIG" ]]; then
  cp "$BASE_CONFIG" "$BUILD_DIR/.config"
  kernel_make olddefconfig
else
  kernel_make defconfig
fi
( cd "$SOURCE_DIR" && "$MERGE_CONFIG" -m -O "$BUILD_DIR" "$BUILD_DIR/.config" "$FRAGMENT" )
kernel_make olddefconfig
kernel_make -j"$JOBS" Image.gz qcom/sm8150-xiaomi-vayu-tianma.dtb qcom/sm8150-xiaomi-vayu-huaxing.dtb modules

KREL=$(make -C "$SOURCE_DIR" -s "${MAKE_ARGS[@]}" kernelrelease)
[[ "$KREL" =~ ^[A-Za-z0-9._+-]+$ ]] || die "unexpected kernelrelease value: '${KREL}'"

DEST="$OUT_ROOT/$KREL"
rm -rf "$DEST"
mkdir -p "$DEST/dtbs"

cp "$BUILD_DIR/arch/arm64/boot/Image.gz" "$DEST/Image.gz"

shopt -s nullglob
dtbs=("$BUILD_DIR"/arch/arm64/boot/dts/qcom/sm8150-xiaomi-vayu*.dtb)
shopt -u nullglob
[[ ${#dtbs[@]} -gt 0 ]] || die "no sm8150-xiaomi-vayu*.dtb found in $BUILD_DIR/arch/arm64/boot/dts/qcom"
cp "${dtbs[@]}" "$DEST/dtbs/"

MOD_STAGE=$(mktemp -d)
trap 'rm -rf "$MOD_STAGE"' EXIT
kernel_make INSTALL_MOD_PATH="$MOD_STAGE" modules_install
tar -C "$MOD_STAGE" -czf "$DEST/modules.tar.gz" .
rm -rf "$MOD_STAGE"

cp "$BUILD_DIR/.config" "$DEST/config"

{
  printf 'repo: %s\n' "$KERNEL_REPO"
  printf 'branch: %s\n' "$KERNEL_BRANCH"
  printf 'commit: %s\n' "$(git -C "$SOURCE_DIR" rev-parse HEAD)"
  printf 'kernelrelease: %s\n' "$KREL"
  printf 'timestamp: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  printf 'host_arch: %s\n' "$HOST_ARCH"
} > "$DEST/build-info.txt"

(
  cd "$DEST"
  sha256sum Image.gz modules.tar.gz config dtbs/*.dtb > SHA256SUMS
  sha256sum -c --quiet SHA256SUMS
) || die "could not write or verify $DEST/SHA256SUMS"

echo "build-kernel: staged kernel $KREL in $DEST"
