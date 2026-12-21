#!/usr/bin/env bash
# Mocked unit tests for scripts/setup-rootfs-deps.sh, scripts/build-rootfs.sh,
# scripts/build-bootimg.sh and scripts/flash-linux.sh.
set -euo pipefail

REPO_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
SCRIPTS="$REPO_ROOT/scripts"

ROOTFS_DEPS=(bash "$SCRIPTS/setup-rootfs-deps.sh")
BUILD_ROOTFS=(bash "$SCRIPTS/build-rootfs.sh")
BUILD_BOOTIMG=(bash "$SCRIPTS/build-bootimg.sh")
FLASH=(bash "$SCRIPTS/flash-linux.sh")

TMP_DIR=$(mktemp -d)
trap 'rm -rf "$TMP_DIR"' EXIT

MOCK_BIN="$TMP_DIR/bin"
mkdir -p "$MOCK_BIN"

cat > "$MOCK_BIN/sudo" <<'MOCK_SUDO'
#!/usr/bin/env bash
if [[ -n "${MOCK_SUDO_LOG:-}" ]]; then printf 'sudo %s\n' "$*" >> "$MOCK_SUDO_LOG"; fi
echo "mock sudo: must not run during a dry run" >&2
exit 1
MOCK_SUDO

cat > "$MOCK_BIN/fastboot" <<'MOCK_FASTBOOT'
#!/usr/bin/env bash
if [[ -n "${MOCK_FASTBOOT_LOG:-}" ]]; then printf '%s\n' "$*" >> "$MOCK_FASTBOOT_LOG"; fi
MOCK_FASTBOOT

cat > "$MOCK_BIN/mkbootimg" <<'MOCK_MKBOOTIMG'
#!/usr/bin/env bash
set -euo pipefail
if [[ -n "${MOCK_MKBOOTIMG_LOG:-}" ]]; then printf '%s\n' "$*" >> "$MOCK_MKBOOTIMG_LOG"; fi
kernel="" ramdisk="" output=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --kernel) kernel="${2:-}"; shift 2 ;;
    --ramdisk) ramdisk="${2:-}"; shift 2 ;;
    --output) output="${2:-}"; shift 2 ;;
    *) shift ;;
  esac
done
[[ -n "$kernel" && -n "$ramdisk" && -n "$output" ]] \
  || { echo "mock mkbootimg: --kernel, --ramdisk and --output are required" >&2; exit 1; }
cat "$kernel" "$ramdisk" > "$output"
MOCK_MKBOOTIMG

chmod +x "$MOCK_BIN/sudo" "$MOCK_BIN/fastboot" "$MOCK_BIN/mkbootimg"

# A staged kernel directory shaped like the output of scripts/build-kernel.sh.
KREL="7.0.0-g8e126dbc4044"
KERNEL_DIR="$TMP_DIR/kernel/$KREL"
mkdir -p "$KERNEL_DIR/dtbs" "$TMP_DIR/module-stage/lib/modules/$KREL"
printf 'mock-kernel-image\n' > "$KERNEL_DIR/Image.gz"
printf 'mock-tianma-dtb\n' > "$KERNEL_DIR/dtbs/sm8150-xiaomi-vayu-tianma.dtb"
printf 'mock-huaxing-dtb\n' > "$KERNEL_DIR/dtbs/sm8150-xiaomi-vayu-huaxing.dtb"
printf 'mock-module\n' > "$TMP_DIR/module-stage/lib/modules/$KREL/vayu_mock.ko"
tar -C "$TMP_DIR/module-stage" -czf "$KERNEL_DIR/modules.tar.gz" .
printf 'kernelrelease: %s\n' "$KREL" > "$KERNEL_DIR/build-info.txt"

INITRD="$TMP_DIR/fixtures/initrd.img"
mkdir -p "$(dirname "$INITRD")"
printf 'mock-initrd\n' > "$INITRD"

passed=0
fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
ok() { passed=$((passed + 1)); printf 'ok - %s\n' "$1"; }

# a) setup-rootfs-deps.sh --dry-run prints the apt-get commands without running sudo.
DEPS_LOG="$TMP_DIR/deps-dry-run.log"
if ! PATH="$MOCK_BIN:$PATH" MOCK_SUDO_LOG="$TMP_DIR/deps-sudo.log" \
     "${ROOTFS_DEPS[@]}" --dry-run >"$DEPS_LOG" 2>&1; then
  cat "$DEPS_LOG" >&2
  fail "setup-rootfs-deps.sh --dry-run failed"
fi
grep -q 'apt-get update' "$DEPS_LOG" || fail "dry run did not print the apt-get update command"
grep -q 'apt-get install -y --no-install-recommends' "$DEPS_LOG" \
  || fail "dry run did not print the apt-get install command"
for pkg in debootstrap mkbootimg android-sdk-libsparse-utils e2fsprogs cpio gzip; do
  grep -qw "$pkg" "$DEPS_LOG" || fail "dry run does not install $pkg"
done
[[ ! -e "$TMP_DIR/deps-sudo.log" ]] || fail "setup-rootfs-deps.sh --dry-run must not run sudo"
ok "setup-rootfs-deps.sh --dry-run prints the apt-get commands"

# b) build-rootfs.sh --dry-run resolves the defaults without debootstrap or sudo.
ROOTFS_LOG="$TMP_DIR/rootfs-dry-run.log"
if ! PATH="$MOCK_BIN:$PATH" MOCK_SUDO_LOG="$TMP_DIR/rootfs-sudo.log" \
     "${BUILD_ROOTFS[@]}" --kernel-dir "$KERNEL_DIR" --dry-run >"$ROOTFS_LOG" 2>&1; then
  cat "$ROOTFS_LOG" >&2
  fail "build-rootfs.sh --dry-run failed"
fi
grep -qE '^  suite: +bookworm$' "$ROOTFS_LOG" || fail "dry run did not resolve the default suite bookworm"
grep -qE '^  hostname: +vayu-server$' "$ROOTFS_LOG" || fail "dry run did not resolve the default hostname"
grep -qE '^  user: +vayu$' "$ROOTFS_LOG" || fail "dry run did not resolve the default user"
grep -qE '^  kernelrelease: +'"$KREL"'$' "$ROOTFS_LOG" || fail "dry run did not read kernelrelease from build-info.txt"
grep -qF "out-dir:       $REPO_ROOT/build/images/$KREL" "$ROOTFS_LOG" \
  || fail "dry run did not resolve the default out dir"
grep -qF 'debootstrap --arch=arm64 --include=' "$ROOTFS_LOG" || fail "dry run did not plan debootstrap"
grep -q 'depmod -a' "$ROOTFS_LOG" || fail "dry run did not plan depmod"
grep -q 'vayu-resize-root.service' "$ROOTFS_LOG" || fail "dry run did not plan the first-boot resize unit"
grep -q 'img2simg' "$ROOTFS_LOG" || fail "dry run did not plan the sparse image conversion"
[[ ! -e "$TMP_DIR/rootfs-sudo.log" ]] || fail "build-rootfs.sh --dry-run must not run sudo"
ok "build-rootfs.sh --dry-run resolves the defaults"

# b2) build-rootfs.sh --dry-run honours --suite, --hostname, --user and --out-dir.
CUSTOM_OUT="$TMP_DIR/custom-image-out"
CUSTOM_LOG="$TMP_DIR/rootfs-custom.log"
if ! PATH="$MOCK_BIN:$PATH" MOCK_SUDO_LOG="$TMP_DIR/rootfs-custom-sudo.log" \
     "${BUILD_ROOTFS[@]}" --kernel-dir "$KERNEL_DIR" --dry-run --suite trixie \
     --hostname vayu-test --user admin --out-dir "$CUSTOM_OUT" \
     --image-size-mb 4096 >"$CUSTOM_LOG" 2>&1; then
  cat "$CUSTOM_LOG" >&2
  fail "build-rootfs.sh --dry-run failed with custom options"
fi
grep -qE '^  suite: +trixie$' "$CUSTOM_LOG" || fail "dry run ignored --suite"
grep -qE '^  hostname: +vayu-test$' "$CUSTOM_LOG" || fail "dry run ignored --hostname"
grep -qE '^  user: +admin$' "$CUSTOM_LOG" || fail "dry run ignored --user"
grep -qF "out-dir:       $CUSTOM_OUT" "$CUSTOM_LOG" || fail "dry run ignored --out-dir"
grep -qE '^  image-size-mb: +4096$' "$CUSTOM_LOG" || fail "dry run ignored --image-size-mb"
[[ ! -e "$CUSTOM_OUT" ]] || fail "build-rootfs.sh --dry-run must not create the output directory"
[[ ! -e "$TMP_DIR/rootfs-custom-sudo.log" ]] || fail "build-rootfs.sh --dry-run must not run sudo"
ok "build-rootfs.sh --dry-run honours --suite, --hostname, --user and --out-dir"

# b3) build-rootfs.sh rejects a kernel directory without staged modules.
if "${BUILD_ROOTFS[@]}" --kernel-dir "$TMP_DIR/kernel" --dry-run >"$TMP_DIR/rootfs-bad.log" 2>&1; then
  fail "build-rootfs.sh should reject a kernel directory without modules.tar.gz"
fi
grep -q 'modules.tar.gz' "$TMP_DIR/rootfs-bad.log" || fail "the missing modules.tar.gz should be named"
ok "build-rootfs.sh rejects an incomplete kernel directory"

# c) build-bootimg.sh --dry-run prints the verified vayu fastboot offsets.
BOOT_DRY_LOG="$TMP_DIR/bootimg-dry-run.log"
if ! PATH="$MOCK_BIN:$PATH" MOCK_MKBOOTIMG_LOG="$TMP_DIR/bootimg-dry-mkbootimg.log" \
     "${BUILD_BOOTIMG[@]}" --dry-run --kernel-dir "$KERNEL_DIR" --initrd "$INITRD" \
     >"$BOOT_DRY_LOG" 2>&1; then
  cat "$BOOT_DRY_LOG" >&2
  fail "build-bootimg.sh --dry-run failed"
fi
grep -qF -- '--pagesize 4096' "$BOOT_DRY_LOG" || fail "dry run did not print --pagesize 4096"
grep -qF -- '--kernel_offset 0x00008000' "$BOOT_DRY_LOG" || fail "dry run did not print --kernel_offset 0x00008000"
grep -qF -- '--ramdisk_offset 0x01000000' "$BOOT_DRY_LOG" || fail "dry run did not print --ramdisk_offset 0x01000000"
grep -qF -- '--second_offset 0x00f00000' "$BOOT_DRY_LOG" || fail "dry run did not print --second_offset 0x00f00000"
grep -qF -- '--tags_offset 0x00000100' "$BOOT_DRY_LOG" || fail "dry run did not print --tags_offset 0x00000100"
grep -qF -- '--base 0x00000000' "$BOOT_DRY_LOG" || fail "dry run did not print --base 0x00000000"
grep -qF 'root=LABEL=vayu-root' "$BOOT_DRY_LOG" || fail "dry run did not print the default cmdline"
grep -qF "sm8150-xiaomi-vayu-tianma.dtb" "$BOOT_DRY_LOG" || fail "dry run did not list the tianma dtb"
grep -qF "sm8150-xiaomi-vayu-huaxing.dtb" "$BOOT_DRY_LOG" || fail "dry run did not list the huaxing dtb"
grep -qF "out:      $REPO_ROOT/build/images/$KREL" "$BOOT_DRY_LOG" \
  || fail "dry run did not resolve the default out dir"
[[ ! -e "$TMP_DIR/bootimg-dry-mkbootimg.log" ]] || fail "build-bootimg.sh --dry-run must not run mkbootimg"
ok "build-bootimg.sh --dry-run prints the verified vayu offsets"

# c2) build-bootimg.sh rejects an unknown argument and a missing initrd.
if "${BUILD_BOOTIMG[@]}" --kernel-dir "$KERNEL_DIR" --initrd "$INITRD" --bogus \
     >"$TMP_DIR/bootimg-bad.log" 2>&1; then
  fail "build-bootimg.sh should reject an unknown argument"
fi
grep -q 'unknown argument: --bogus' "$TMP_DIR/bootimg-bad.log" \
  || fail "build-bootimg.sh should name the unknown argument"
if PATH="$MOCK_BIN:$PATH" "${BUILD_BOOTIMG[@]}" --kernel-dir "$KERNEL_DIR" \
     --initrd "$TMP_DIR/no-such-initrd" --dry-run >"$TMP_DIR/bootimg-noinitrd.log" 2>&1; then
  fail "build-bootimg.sh should reject a missing initrd"
fi
ok "build-bootimg.sh rejects an unknown argument and a missing initrd"

# d) build-bootimg.sh packages both panels and writes a verifiable SHA256SUMS.
IMG_OUT="$TMP_DIR/images"
mkdir -p "$IMG_OUT"
printf 'mock-rootfs-simg\n' > "$IMG_OUT/rootfs.simg"
if ! PATH="$MOCK_BIN:$PATH" MOCK_MKBOOTIMG_LOG="$TMP_DIR/mkbootimg.log" \
     "${BUILD_BOOTIMG[@]}" --kernel-dir "$KERNEL_DIR" --initrd "$INITRD" \
     --out-dir "$IMG_OUT" >"$TMP_DIR/bootimg.log" 2>&1; then
  cat "$TMP_DIR/bootimg.log" >&2
  fail "build-bootimg.sh failed with a mocked mkbootimg"
fi
[[ -s "$IMG_OUT/boot-tianma.img" ]] || fail "build-bootimg.sh did not produce boot-tianma.img"
[[ -s "$IMG_OUT/boot-huaxing.img" ]] || fail "build-bootimg.sh did not produce boot-huaxing.img"
[[ -s "$IMG_OUT/initrd.img" ]] || fail "build-bootimg.sh did not copy initrd.img into the output directory"
[[ "$(wc -l < "$TMP_DIR/mkbootimg.log")" -eq 2 ]] || fail "mkbootimg should run once per panel"
grep -q -- '--kernel_offset 0x00008000' "$TMP_DIR/mkbootimg.log" \
  || fail "mkbootimg was not called with the vayu kernel_offset"
[[ -f "$IMG_OUT/SHA256SUMS" ]] || fail "build-bootimg.sh did not write SHA256SUMS"
[[ "$(wc -l < "$IMG_OUT/SHA256SUMS")" -eq 4 ]] \
  || fail "SHA256SUMS must list both boot images, initrd.img and rootfs.simg"
for artifact in boot-tianma.img boot-huaxing.img initrd.img rootfs.simg; do
  grep -q " $artifact\$" "$IMG_OUT/SHA256SUMS" || fail "SHA256SUMS is missing $artifact"
done
( cd "$IMG_OUT" && sha256sum -c --quiet SHA256SUMS ) || fail "generated SHA256SUMS does not verify"
ok "build-bootimg.sh packages both panels and a verifiable SHA256SUMS"

# e) flash-linux.sh --dry-run prints the fastboot commands without running them.
FLASH_DRY_LOG="$TMP_DIR/flash-dry-run.log"
if ! PATH="$MOCK_BIN:$PATH" MOCK_FASTBOOT_LOG="$TMP_DIR/flash-dry-fastboot.log" \
     "${FLASH[@]}" "$IMG_OUT" --panel tianma --dry-run >"$FLASH_DRY_LOG" 2>&1; then
  cat "$FLASH_DRY_LOG" >&2
  fail "flash-linux.sh --dry-run failed"
fi
grep -qF "fastboot flash boot $IMG_OUT/boot-tianma.img" "$FLASH_DRY_LOG" \
  || fail "dry run did not print the boot flash command"
grep -qF "fastboot flash userdata $IMG_OUT/rootfs.simg" "$FLASH_DRY_LOG" \
  || fail "dry run did not print the userdata flash command"
if grep -q 'fastboot reboot' "$FLASH_DRY_LOG"; then
  fail "dry run must not reboot without --reboot"
fi
[[ ! -e "$TMP_DIR/flash-dry-fastboot.log" ]] || fail "dry run must not invoke fastboot"
ok "flash-linux.sh --dry-run prints the fastboot commands only"

# f) flash-linux.sh rejects an invalid panel, a missing or tampered checksum file,
#    and a declined confirmation.
for bad in "--panel bogus" "--panel" ""; do
  # shellcheck disable=SC2086 # bad is intentionally word-split into arguments.
  if PATH="$MOCK_BIN:$PATH" "${FLASH[@]}" "$IMG_OUT" $bad --dry-run \
       >"$TMP_DIR/flash-bad.log" 2>&1; then
    fail "flash-linux.sh should reject: '${bad:-no --panel}'"
  fi
done
ok "flash-linux.sh rejects a missing or invalid --panel"

TAMPERED="$TMP_DIR/tampered"
cp -r "$IMG_OUT" "$TAMPERED"
printf 'tampered\n' >> "$TAMPERED/boot-tianma.img"
if PATH="$MOCK_BIN:$PATH" MOCK_FASTBOOT_LOG="$TMP_DIR/tamper-fastboot.log" \
   "${FLASH[@]}" "$TAMPERED" --panel tianma --dry-run >"$TMP_DIR/tamper.log" 2>&1; then
  fail "flash-linux.sh should abort on a checksum mismatch"
fi
grep -q 'boot-tianma.img' "$TMP_DIR/tamper.log" || fail "the checksum failure should name the tampered image"
[[ ! -e "$TMP_DIR/tamper-fastboot.log" ]] || fail "flash-linux.sh must not run fastboot when checksums fail"

NO_SUMS="$TMP_DIR/no-sums"
cp -r "$IMG_OUT" "$NO_SUMS"
rm "$NO_SUMS/SHA256SUMS"
if PATH="$MOCK_BIN:$PATH" "${FLASH[@]}" "$NO_SUMS" --panel tianma --dry-run \
     >"$TMP_DIR/no-sums.log" 2>&1; then
  fail "flash-linux.sh should abort when SHA256SUMS is missing"
fi
grep -q 'SHA256SUMS' "$TMP_DIR/no-sums.log" || fail "the missing SHA256SUMS should be reported"
ok "flash-linux.sh aborts on missing or tampered checksums"

if printf 'no\n' | PATH="$MOCK_BIN:$PATH" MOCK_FASTBOOT_LOG="$TMP_DIR/prompt-fastboot.log" \
   "${FLASH[@]}" "$IMG_OUT" --panel tianma >"$TMP_DIR/prompt.log" 2>&1; then
  fail "flash-linux.sh should abort when the confirmation is declined"
fi
grep -q 'userdata' "$TMP_DIR/prompt.log" || fail "the confirmation prompt should warn about userdata"
[[ ! -e "$TMP_DIR/prompt-fastboot.log" ]] || fail "flash-linux.sh must not flash when confirmation is declined"
ok "flash-linux.sh requires confirmation"

# g) flash-linux.sh --yes --reboot flashes boot, userdata and reboots in order.
FASTBOOT_LOG="$TMP_DIR/flash-fastboot.log"
if ! PATH="$MOCK_BIN:$PATH" MOCK_FASTBOOT_LOG="$FASTBOOT_LOG" \
     "${FLASH[@]}" "$IMG_OUT" --panel huaxing --yes --reboot >"$TMP_DIR/flash.log" 2>&1; then
  cat "$TMP_DIR/flash.log" >&2
  fail "flash-linux.sh --yes --reboot failed"
fi
expected=$(printf 'flash boot %s/boot-huaxing.img\nflash userdata %s/rootfs.simg\nreboot' \
  "$IMG_OUT" "$IMG_OUT")
[[ "$(cat "$FASTBOOT_LOG")" == "$expected" ]] \
  || fail "fastboot was not invoked in the expected order: $(cat "$FASTBOOT_LOG")"
ok "flash-linux.sh --yes --reboot flashes boot, userdata and reboots in order"

printf '\nall %d test cases passed\n' "$passed"
