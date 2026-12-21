#!/usr/bin/env bash
# Package the SM8150 mainline kernel and panel device trees into vayu boot images.
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
REPO_ROOT=$(cd "$SCRIPT_DIR/.." && pwd)

PANELS=(tianma huaxing)
DTBO_LABELS="$REPO_ROOT/config/dtb/dtbo-labels.txt"
CMDLINE="root=LABEL=vayu-root rw rootwait console=tty0 clk_ignore_unused pd_ignore_unused"
# Fastboot offsets verified for the Xiaomi Poco X3 Pro (vayu).
PAGESIZE=4096
BASE=0x00000000
KERNEL_OFFSET=0x00008000
RAMDISK_OFFSET=0x01000000
SECOND_OFFSET=0x00f00000
TAGS_OFFSET=0x00000100

KERNEL_DIR=""
INITRD=""
OUT_DIR=""
DRY_RUN=0

usage() {
  cat <<'USAGE'
Usage: scripts/build-bootimg.sh --kernel-dir DIR --initrd FILE [--out-dir DIR]
                                [--cmdline STR] [--dry-run]

Appends dtbs/sm8150-xiaomi-vayu-<panel>.dtb to Image.gz and packages
boot-tianma.img and boot-huaxing.img with mkbootimg using the vayu fastboot
offsets, then writes and verifies <out-dir>/SHA256SUMS.

  --kernel-dir DIR  staged kernel directory from scripts/build-kernel.sh
  --initrd FILE     initramfs built by scripts/build-rootfs.sh
  --out-dir DIR     image output directory (default: build/images/<kernelrelease>)
  --cmdline STR     kernel command line (default: root=LABEL=vayu-root rw rootwait console=tty0)
  --dry-run         print the resolved paths, offsets and planned commands, then exit
  -h, --help        show this help
USAGE
}

die() { echo "build-bootimg: $*" >&2; exit 1; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    --kernel-dir)
      [[ $# -ge 2 && -n "$2" ]] || die "--kernel-dir requires a directory"
      KERNEL_DIR="$2"
      shift 2
      ;;
    --initrd)
      [[ $# -ge 2 && -n "$2" ]] || die "--initrd requires a file"
      INITRD="$2"
      shift 2
      ;;
    --out-dir)
      [[ $# -ge 2 && -n "$2" ]] || die "--out-dir requires a directory"
      OUT_DIR="$2"
      shift 2
      ;;
    --cmdline)
      [[ $# -ge 2 && -n "$2" ]] || die "--cmdline requires a string"
      CMDLINE="$2"
      shift 2
      ;;
    --dry-run) DRY_RUN=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) die "unknown argument: $1" ;;
  esac
done

[[ -n "$KERNEL_DIR" ]] || die "--kernel-dir is required"
[[ -n "$INITRD" ]] || die "--initrd is required"
[[ -d "$KERNEL_DIR" ]] || die "kernel directory not found: $KERNEL_DIR"

KREL=$(sed -n 's/^kernelrelease:[[:space:]]*//p' "$KERNEL_DIR/build-info.txt" 2>/dev/null | head -n 1 || true)
[[ -n "$KREL" ]] || KREL=$(basename "$KERNEL_DIR")
[[ "$KREL" =~ ^[A-Za-z0-9._+-]+$ ]] || die "unexpected kernelrelease value: '$KREL'"

OUT_DIR="${OUT_DIR:-$REPO_ROOT/build/images/$KREL}"

[[ -s "$KERNEL_DIR/Image.gz" ]] || die "missing or empty kernel image: $KERNEL_DIR/Image.gz"
for panel in "${PANELS[@]}"; do
  dtb="$KERNEL_DIR/dtbs/sm8150-xiaomi-vayu-$panel.dtb"
  [[ -s "$dtb" ]] || die "missing or empty device tree: $dtb"
done
[[ -s "$INITRD" ]] || die "missing or empty initramfs: $INITRD"

if [[ "$DRY_RUN" -eq 1 ]]; then
  echo "build-bootimg: dry run, nothing will be packaged"
  printf '  kernel:   %s\n' "$KERNEL_DIR/Image.gz"
  printf '  dtbs:\n'
  for panel in "${PANELS[@]}"; do
    printf '    %s/dtbs/sm8150-xiaomi-vayu-%s.dtb\n' "$KERNEL_DIR" "$panel"
  done
  printf '  initrd:   %s\n' "$INITRD"
  printf '  out:      %s\n' "$OUT_DIR"
  printf '  release:  %s\n' "$KREL"
  printf '  cmdline:  %s\n' "$CMDLINE"
  printf '  fastboot offsets:\n'
  printf '    pagesize:       %s\n' "$PAGESIZE"
  printf '    base:           %s\n' "$BASE"
  printf '    kernel_offset:  %s\n' "$KERNEL_OFFSET"
  printf '    ramdisk_offset: %s\n' "$RAMDISK_OFFSET"
  printf '    second_offset:  %s\n' "$SECOND_OFFSET"
  printf '    tags_offset:    %s\n' "$TAGS_OFFSET"
  echo "planned commands:"
  for panel in "${PANELS[@]}"; do
    printf '  cat %s %s > <tmp>/Image.gz-dtb\n' \
      "$KERNEL_DIR/Image.gz" "$KERNEL_DIR/dtbs/sm8150-xiaomi-vayu-$panel.dtb"
    printf '  mkbootimg --kernel <tmp>/Image.gz-dtb --ramdisk %s --cmdline %q' "$INITRD" "$CMDLINE"
    printf ' --pagesize %s --base %s --kernel_offset %s --ramdisk_offset %s --second_offset %s --tags_offset %s' \
      "$PAGESIZE" "$BASE" "$KERNEL_OFFSET" "$RAMDISK_OFFSET" "$SECOND_OFFSET" "$TAGS_OFFSET"
    printf ' --output %s/boot-%s.img\n' "$OUT_DIR" "$panel"
  done
  exit 0
fi

for tool in mkbootimg sha256sum; do
  command -v "$tool" >/dev/null 2>&1 || die "required command not found: $tool"
done

mkdir -p "$OUT_DIR"
OUT_DIR=$(cd "$OUT_DIR" && pwd)

TMP_DIR=$(mktemp -d)
trap 'rm -rf "$TMP_DIR"' EXIT

# Ubuntu 24.04's mkbootimg package omits the optional gki module used only for v4 GKI headers.
MKBOOTIMG_ENV=()
if command -v python3 >/dev/null 2>&1 && ! python3 -c 'import gki' 2>/dev/null; then
  mkdir -p "$TMP_DIR/py/gki"
  printf 'def generate_gki_certificate(*args, **kwargs):\n    raise RuntimeError("gki not supported")\n' \
    > "$TMP_DIR/py/gki/generate_gki_certificate.py"
  MKBOOTIMG_ENV=(env "PYTHONPATH=$TMP_DIR/py${PYTHONPATH:+:$PYTHONPATH}")
fi

# The initramfs is checksummed next to the boot images, so keep a copy in the output directory.
INITRD_SRC="$(cd "$(dirname "$INITRD")" && pwd)/$(basename "$INITRD")"
if [[ "$INITRD_SRC" != "$OUT_DIR/initrd.img" ]]; then
  cp "$INITRD_SRC" "$OUT_DIR/initrd.img"
fi
INITRD="$OUT_DIR/initrd.img"

patch_vayu_dtb() {
  local dtb="$1"
  # Only patch real compiled FDT binaries (skip dummy fixture files in unit tests).
  command -v fdtput >/dev/null 2>&1 && command -v fdtget >/dev/null 2>&1 && command -v dtc >/dev/null 2>&1 || return 0
  fdtget "$dtb" / compatible >/dev/null 2>&1 || return 0

  # PON reboot modes so 'reboot bootloader' / 'reboot recovery' work from Linux.
  local pon="/soc@0/spmi@c440000/pmic@0/pon@800"
  if fdtget "$dtb" "$pon" compatible >/dev/null 2>&1; then
    fdtput -t u "$dtb" "$pon" mode-bootloader 2
    fdtput -t u "$dtb" "$pon" mode-recovery 1
  fi

  # /__symbols__ sinks so Qualcomm ABL's Android dtbo overlay applies without Load Error.
  if [[ -f "$DTBO_LABELS" ]]; then
    local max ph label
    max=$(dtc -I dtb -O dts "$dtb" 2>/dev/null | grep -oE 'phandle = <0x[0-9a-f]+>' | grep -oE '0x[0-9a-f]+' | sort -u | while read -r p; do echo $((p)); done | sort -n | tail -1 || echo 0)
    ph=$(( ${max:-0} + 1 ))
    fdtput -c "$dtb" /vayu-dtbo-sink
    fdtput -c "$dtb" /__symbols__ 2>/dev/null || true
    while IFS= read -r label || [[ -n "$label" ]]; do
      [[ -n "$label" ]] || continue
      fdtput -c "$dtb" "/vayu-dtbo-sink/sink-$label"
      fdtput -t u "$dtb" "/vayu-dtbo-sink/sink-$label" phandle "$ph"
      fdtput -t s "$dtb" /__symbols__ "$label" "/vayu-dtbo-sink/sink-$label"
      ph=$((ph + 1))
    done < "$DTBO_LABELS"
  fi

  # UFS interconnect votes and HS-G4 Rate A to prevent UFS I/O hangs on sm8150 vayu.
  local ufshc="/soc@0/ufshc@1d84000"
  if fdtget "$dtb" "$ufshc" compatible >/dev/null 2>&1; then
    if ! fdtget "$dtb" "$ufshc" interconnects >/dev/null 2>&1; then
      local a1 mc gem cn
      a1=$(fdtget -t x "$dtb" /soc@0/interconnect@16e0000 phandle 2>/dev/null || true)
      mc=$(fdtget -t x "$dtb" /soc@0/interconnect@163a000 phandle 2>/dev/null || true)
      gem=$(fdtget -t x "$dtb" /soc@0/interconnect@9680000 phandle 2>/dev/null || true)
      cn=$(fdtget -t x "$dtb" /soc@0/interconnect@1500000 phandle 2>/dev/null || true)
      if [[ -n "$a1" && -n "$mc" && -n "$gem" && -n "$cn" ]]; then
        fdtput -t x "$dtb" "$ufshc" interconnects "$a1" 3 0 "$mc" 1 0 "$gem" 0 0 "$cn" 2f 0
        fdtput -t s "$dtb" "$ufshc" interconnect-names ufs-ddr cpu-ufs
      fi
    fi
    fdtput -t s "$dtb" "$ufshc" limit-gear-rate rate-a
  fi
}

for panel in "${PANELS[@]}"; do
  cp "$KERNEL_DIR/dtbs/sm8150-xiaomi-vayu-$panel.dtb" "$TMP_DIR/vayu-$panel.dtb"
  patch_vayu_dtb "$TMP_DIR/vayu-$panel.dtb"
  cat "$KERNEL_DIR/Image.gz" "$TMP_DIR/vayu-$panel.dtb" > "$TMP_DIR/Image.gz-dtb"
  "${MKBOOTIMG_ENV[@]}" mkbootimg --kernel "$TMP_DIR/Image.gz-dtb" --ramdisk "$INITRD" --cmdline "$CMDLINE" \
    --pagesize "$PAGESIZE" --base "$BASE" --kernel_offset "$KERNEL_OFFSET" \
    --ramdisk_offset "$RAMDISK_OFFSET" --second_offset "$SECOND_OFFSET" \
    --tags_offset "$TAGS_OFFSET" --header_version 0 --output "$OUT_DIR/boot-$panel.img"
  [[ -s "$OUT_DIR/boot-$panel.img" ]] || die "mkbootimg produced no output: $OUT_DIR/boot-$panel.img"
done

ARTIFACTS=(initrd.img)
for panel in "${PANELS[@]}"; do
  ARTIFACTS+=("boot-$panel.img")
done
if [[ -s "$OUT_DIR/rootfs.simg" ]]; then
  ARTIFACTS+=(rootfs.simg)
fi

(
  cd "$OUT_DIR"
  sha256sum "${ARTIFACTS[@]}" > SHA256SUMS
  sha256sum -c --quiet SHA256SUMS
) || die "could not write or verify $OUT_DIR/SHA256SUMS"

echo "build-bootimg: wrote boot images and verified SHA256SUMS in $OUT_DIR"
