#!/usr/bin/env bash
# Mocked adb/fastboot tests for scripts/preflight.sh, scripts/backup-device.sh and scripts/restore-boot.sh.
set -euo pipefail

REPO_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
SCRIPTS="$REPO_ROOT/scripts"

PREFLIGHT=(bash "$SCRIPTS/preflight.sh")
BACKUP=(bash "$SCRIPTS/backup-device.sh")
RESTORE=(bash "$SCRIPTS/restore-boot.sh")

TMP_DIR=$(mktemp -d)
trap 'rm -rf "$TMP_DIR"' EXIT

MOCK_BIN="$TMP_DIR/bin"
mkdir -p "$MOCK_BIN"

cat > "$MOCK_BIN/adb" <<'MOCK_ADB'
#!/usr/bin/env bash
set -euo pipefail

serial=""
if [[ "${1:-}" == "-s" ]]; then
  serial="${2:-}"
  [[ -n "$serial" ]] || { echo "mock adb: -s requires a serial" >&2; exit 1; }
  shift 2
fi

if [[ -n "${MOCK_ADB_LOG:-}" ]]; then
  printf '%s %s\n' "${serial:-default}" "$*" >> "$MOCK_ADB_LOG"
fi

mode="${1:-}"
shift || true

case "$mode" in
  shell)
    sub="${1:-}"
    shift || true
    case "$sub" in
      getprop)
        case "${1:-}" in
          ro.product.device|ro.build.product) printf '%s\r\n' "${MOCK_CODENAME:-vayu}" ;;
          ro.boot.flash.locked) printf '%s\r\n' "${MOCK_FLASH_LOCKED:-0}" ;;
          ro.boot.verifiedbootstate) printf '%s\r\n' "${MOCK_VB_STATE:-orange}" ;;
          ro.boot.slot_suffix) printf '%s\r\n' "${MOCK_SLOT_SUFFIX:-_a}" ;;
          *) printf '\r\n' ;;
        esac
        ;;
      su)
        if [[ "${MOCK_ROOT:-1}" == "1" ]]; then
          printf 'uid=0(root) gid=0(root)\r\n'
        else
          printf 'uid=2000(shell) gid=2000(shell)\r\n'
        fi
        ;;
      cat)
        [[ "${1:-}" == "/proc/meminfo" ]] || { echo "mock adb: unsupported cat: ${1:-}" >&2; exit 1; }
        printf 'MemTotal:        %s kB\r\n' "${MOCK_MEM_KB:-5898240}"
        ;;
      ls)
        [[ "${1:-}" == "/dev/block/by-name" ]] || { echo "mock adb: unsupported ls: ${1:-}" >&2; exit 1; }
        printf 'boot dtbo vbmeta vbmeta_system recovery persist modemst1 modemst2 fsg fsc\r\n'
        ;;
      *)
        echo "mock adb: unsupported shell subcommand: $sub" >&2
        exit 1
        ;;
    esac
    ;;
  exec-out)
    [[ "${1:-}" == "su" && "${2:-}" == "-c" ]] || { echo "mock adb: unsupported exec-out: $*" >&2; exit 1; }
    remote="${3:-}"
    case "$remote" in
      "cat /dev/block/by-name/"*)
        part="${remote##*/}"
        [[ "$part" != "${MOCK_EMPTY_PART:-}" ]] || exit 0
        printf 'mock-image-%s\n' "$part"
        ;;
      "tar -C /vendor/firmware_mnt/image -cf - .")
        tar -C "${MOCK_FW_MNT:?MOCK_FW_MNT is not set}" -cf - .
        ;;
      "tar -C /vendor/firmware -cf - .")
        tar -C "${MOCK_FW_VENDOR:?MOCK_FW_VENDOR is not set}" -cf - .
        ;;
      *)
        echo "mock adb: unsupported remote command: $remote" >&2
        exit 1
        ;;
    esac
    ;;
  *)
    echo "mock adb: unsupported mode: ${mode:-<none>}" >&2
    exit 1
    ;;
esac
MOCK_ADB

cat > "$MOCK_BIN/fastboot" <<'MOCK_FASTBOOT'
#!/usr/bin/env bash
set -euo pipefail
if [[ -n "${MOCK_FASTBOOT_LOG:-}" ]]; then
  printf '%s\n' "$*" >> "$MOCK_FASTBOOT_LOG"
fi
MOCK_FASTBOOT

chmod +x "$MOCK_BIN/adb" "$MOCK_BIN/fastboot"

# Firmware fixtures that the mocked adb streams out as tar archives.
FW_MNT="$TMP_DIR/fixtures/firmware_mnt-image"
FW_VENDOR="$TMP_DIR/fixtures/vendor-firmware"
mkdir -p "$FW_MNT" "$FW_VENDOR"
printf 'zap firmware\n' > "$FW_MNT/a634_zap.mbn"
printf 'ipa firmware\n' > "$FW_VENDOR/ipa_fws.mdt"

PARTITIONS=(boot dtbo vbmeta vbmeta_system recovery persist modemst1 modemst2 fsg fsc)

export PATH="$MOCK_BIN:$PATH"
export MOCK_FW_MNT="$FW_MNT"
export MOCK_FW_VENDOR="$FW_VENDOR"

passed=0
fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
ok() { passed=$((passed + 1)); printf 'ok - %s\n' "$1"; }

# a) preflight aborts on a non-vayu device.
if MOCK_CODENAME=beryllium "${PREFLIGHT[@]}" --out-dir "$TMP_DIR/non-vayu" >"$TMP_DIR/non-vayu.log" 2>&1; then
  fail "preflight should abort for a non-vayu device"
fi
grep -q "beryllium" "$TMP_DIR/non-vayu.log" || fail "preflight error should name the detected codename"
[[ ! -e "$TMP_DIR/non-vayu/device-info.txt" ]] || fail "preflight must not write a report for a non-vayu device"
ok "preflight aborts on non-vayu device"

# b) preflight aborts when su does not return uid=0.
if MOCK_ROOT=0 "${PREFLIGHT[@]}" --out-dir "$TMP_DIR/no-root" >"$TMP_DIR/no-root.log" 2>&1; then
  fail "preflight should abort without root"
fi
grep -q "uid=0" "$TMP_DIR/no-root.log" || fail "preflight error should mention the root check"
[[ ! -e "$TMP_DIR/no-root/device-info.txt" ]] || fail "preflight must not write a report without root"
ok "preflight aborts when su is not uid=0"

# c) preflight succeeds on a rooted vayu and writes the report.
VAYU_OUT="$TMP_DIR/vayu"
if ! MOCK_CODENAME=vayu "${PREFLIGHT[@]}" --out-dir "$VAYU_OUT" >"$TMP_DIR/vayu.log" 2>&1; then
  cat "$TMP_DIR/vayu.log" >&2
  fail "preflight failed on a mocked vayu device"
fi
VAYU_REPORT="$VAYU_OUT/device-info.txt"
[[ -f "$VAYU_REPORT" ]] || fail "preflight did not write device-info.txt"
grep -q '^codename: vayu$' "$VAYU_REPORT" || fail "report is missing the codename"
grep -q '^bootloader\.flash_locked: 0$' "$VAYU_REPORT" || fail "report is missing the bootloader state"
grep -q '^bootloader\.verified_boot_state: orange$' "$VAYU_REPORT" || fail "report is missing the verified boot state"
grep -q '^mem_total: 5898240 kB$' "$VAYU_REPORT" || fail "report is missing the RAM total"
for part in "${PARTITIONS[@]}"; do
  grep -q "^  - $part\$" "$VAYU_REPORT" || fail "report is missing partition $part"
done
ok "preflight writes device-info.txt for a rooted vayu"

# c2) preflight honours ADB_SERIAL by passing -s to adb.
if ! ADB_SERIAL=192.168.1.50:5555 MOCK_ADB_LOG="$TMP_DIR/serial-adb.log" \
     "${PREFLIGHT[@]}" --out-dir "$TMP_DIR/serial" >"$TMP_DIR/serial.log" 2>&1; then
  cat "$TMP_DIR/serial.log" >&2
  fail "preflight failed with ADB_SERIAL set"
fi
grep -q '^192\.168\.1\.50:5555 shell su -c id$' "$TMP_DIR/serial-adb.log" || fail "ADB_SERIAL was not passed to adb as -s"
grep -q '^adb_serial: 192\.168\.1\.50:5555$' "$TMP_DIR/serial/device-info.txt" || fail "report is missing adb_serial"
ok "preflight targets ADB_SERIAL"

# d) backup-device dumps all partitions, extracts firmware and writes valid SHA256SUMS.
BACKUP_OUT="$TMP_DIR/backup"
if ! MOCK_CODENAME=vayu "${BACKUP[@]}" --out-dir "$BACKUP_OUT" >"$TMP_DIR/backup.log" 2>&1; then
  cat "$TMP_DIR/backup.log" >&2
  fail "backup-device failed on a mocked vayu device"
fi
for part in "${PARTITIONS[@]}"; do
  [[ -s "$BACKUP_OUT/partitions/$part.img" ]] || fail "missing or empty partition dump: $part.img"
done
[[ -s "$BACKUP_OUT/firmware/firmware_mnt-image/a634_zap.mbn" ]] || fail "firmware_mnt image was not extracted"
[[ -s "$BACKUP_OUT/firmware/vendor-firmware/ipa_fws.mdt" ]] || fail "vendor firmware was not extracted"
[[ -f "$BACKUP_OUT/SHA256SUMS" ]] || fail "backup-device did not write SHA256SUMS"
[[ "$(wc -l < "$BACKUP_OUT/SHA256SUMS")" -eq "${#PARTITIONS[@]}" ]] || fail "SHA256SUMS must list all ${#PARTITIONS[@]} partition images"
( cd "$BACKUP_OUT" && sha256sum -c --quiet SHA256SUMS ) || fail "generated SHA256SUMS does not verify"
ok "backup-device dumps partitions, firmware and SHA256SUMS"

# e) backup-device fails when a partition dump is 0 bytes.
if MOCK_CODENAME=vayu MOCK_EMPTY_PART=persist "${BACKUP[@]}" --out-dir "$TMP_DIR/empty-part" >"$TMP_DIR/empty.log" 2>&1; then
  fail "backup-device should fail when a partition dump is empty"
fi
grep -q "persist.img" "$TMP_DIR/empty.log" || fail "backup-device error should name the empty partition"
[[ ! -e "$TMP_DIR/empty-part/SHA256SUMS" ]] || fail "backup-device must not write SHA256SUMS after a failed dump"
ok "backup-device fails on an empty partition dump"

# f) restore-boot --dry-run prints fastboot commands without running them.
if ! MOCK_FASTBOOT_LOG="$TMP_DIR/dry-run-fastboot.log" \
     "${RESTORE[@]}" "$BACKUP_OUT" --dry-run >"$TMP_DIR/dry-run.log" 2>&1; then
  cat "$TMP_DIR/dry-run.log" >&2
  fail "restore-boot --dry-run failed on a valid backup"
fi
for part in boot dtbo vbmeta; do
  grep -q "fastboot flash $part " "$TMP_DIR/dry-run.log" || fail "dry run did not print the $part flash command"
done
[[ ! -e "$TMP_DIR/dry-run-fastboot.log" ]] || fail "dry run must not invoke fastboot"
ok "restore-boot --dry-run prints fastboot commands only"

# g) restore-boot aborts when a partition image has been tampered with.
TAMPERED="$TMP_DIR/tampered"
cp -r "$BACKUP_OUT" "$TAMPERED"
printf 'tampered\n' >> "$TAMPERED/partitions/boot.img"
if MOCK_FASTBOOT_LOG="$TMP_DIR/tamper-fastboot.log" \
   "${RESTORE[@]}" "$TAMPERED" --dry-run >"$TMP_DIR/tamper.log" 2>&1; then
  fail "restore-boot should abort on a checksum mismatch"
fi
grep -q "boot.img" "$TMP_DIR/tamper.log" || fail "checksum failure should be reported"
[[ ! -e "$TMP_DIR/tamper-fastboot.log" ]] || fail "restore-boot must not run fastboot when checksums fail"
ok "restore-boot aborts on a tampered image"

# h) restore-boot aborts when a required image is missing.
MISSING="$TMP_DIR/missing"
cp -r "$BACKUP_OUT" "$MISSING"
rm "$MISSING/partitions/vbmeta.img"
if "${RESTORE[@]}" "$MISSING" --dry-run >"$TMP_DIR/missing.log" 2>&1; then
  fail "restore-boot should abort when a required image is missing"
fi
ok "restore-boot aborts on a missing image"

# i) restore-boot refuses to flash without confirmation.
if printf 'no\n' | MOCK_FASTBOOT_LOG="$TMP_DIR/prompt-fastboot.log" \
   "${RESTORE[@]}" "$BACKUP_OUT" >"$TMP_DIR/prompt.log" 2>&1; then
  fail "restore-boot should abort when the confirmation is declined"
fi
[[ ! -e "$TMP_DIR/prompt-fastboot.log" ]] || fail "restore-boot must not flash when confirmation is declined"
ok "restore-boot requires confirmation"

# j) restore-boot --yes flashes boot, dtbo and vbmeta.
if ! MOCK_FASTBOOT_LOG="$TMP_DIR/flash-fastboot.log" \
     "${RESTORE[@]}" "$BACKUP_OUT" --yes >"$TMP_DIR/flash.log" 2>&1; then
  cat "$TMP_DIR/flash.log" >&2
  fail "restore-boot --yes failed on a valid backup"
fi
[[ "$(wc -l < "$TMP_DIR/flash-fastboot.log")" -eq 3 ]] || fail "--yes should run three fastboot flash commands"
for part in boot dtbo vbmeta; do
  grep -q "^flash $part $BACKUP_OUT/partitions/$part.img\$" "$TMP_DIR/flash-fastboot.log" \
    || fail "fastboot was not called for $part"
done
ok "restore-boot --yes flashes boot, dtbo and vbmeta"

printf '\nall %d test cases passed\n' "$passed"
