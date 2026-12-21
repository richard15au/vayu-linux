#!/usr/bin/env bash
# Tests for the networking/SSH overlay, scripts/configure-network.sh and the
# networking flags of scripts/build-rootfs.sh.
set -euo pipefail

REPO_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
SCRIPTS="$REPO_ROOT/scripts"
OVERLAY="$REPO_ROOT/overlay/networking"
CONFIGURE=(bash "$SCRIPTS/configure-network.sh")
BUILD_ROOTFS=(bash "$SCRIPTS/build-rootfs.sh")

TMP_DIR=$(mktemp -d)
trap 'rm -rf "$TMP_DIR"' EXIT

passed=0
fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
ok() { passed=$((passed + 1)); printf 'ok - %s\n' "$1"; }

# a) The overlay files exist and the gadget script parses.
for f in \
  "$OVERLAY/usr/local/sbin/vayu-usb-gadget.sh" \
  "$OVERLAY/etc/systemd/system/vayu-usb-gadget.service" \
  "$OVERLAY/etc/ssh/sshd_config.d/99-vayu-hardening.conf"; do
  [[ -f "$f" ]] || fail "missing overlay file: $f"
done
bash -n "$OVERLAY/usr/local/sbin/vayu-usb-gadget.sh" \
  || fail "vayu-usb-gadget.sh failed bash -n"
grep -q 'rndis.usb0' "$OVERLAY/usr/local/sbin/vayu-usb-gadget.sh" \
  || fail "the gadget script does not configure rndis.usb0"
grep -q '^ExecStart=/usr/local/sbin/vayu-usb-gadget\.sh$' \
  "$OVERLAY/etc/systemd/system/vayu-usb-gadget.service" \
  || fail "the gadget unit does not run vayu-usb-gadget.sh"
grep -q '^PermitRootLogin no$' "$OVERLAY/etc/ssh/sshd_config.d/99-vayu-hardening.conf" \
  || fail "the sshd drop-in does not disable root login"
ok "overlay files exist and the gadget script parses"

# b) --dry-run prints the resolved settings and never leaks the Wi-Fi PSK.
DRY_LOG="$TMP_DIR/dry-run.log"
if ! WIFI_PSK="s3cret-wifi-pass" "${CONFIGURE[@]}" --rootfs "$TMP_DIR/not-created" \
     --usb-ip 172.16.42.1/24 --wifi-ssid TestNet --dry-run >"$DRY_LOG" 2>&1; then
  cat "$DRY_LOG" >&2
  fail "configure-network.sh --dry-run failed"
fi
grep -qE '^  usb-ip: +172\.16\.42\.1/24$' "$DRY_LOG" \
  || fail "the dry run did not print the resolved usb ip"
grep -qE '^  wifi-ssid: +TestNet$' "$DRY_LOG" \
  || fail "the dry run did not print the resolved wifi ssid"
grep -qF -- 'vayu-wifi.nmconnection' "$DRY_LOG" \
  || fail "the dry run did not plan the Wi-Fi profile"
if grep -q 's3cret-wifi-pass' "$DRY_LOG"; then
  fail "configure-network.sh --dry-run leaked the Wi-Fi PSK"
fi
[[ ! -e "$TMP_DIR/not-created" ]] || fail "configure-network.sh --dry-run must not write anything"
ok "configure-network.sh --dry-run prints settings without the PSK"

# c) A real run populates a temp rootfs.
ROOTFS="$TMP_DIR/rootfs"
mkdir -p "$ROOTFS"
if ! "${CONFIGURE[@]}" --rootfs "$ROOTFS" --usb-ip 10.1.2.3/24 \
     >"$TMP_DIR/install.log" 2>&1; then
  cat "$TMP_DIR/install.log" >&2
  fail "configure-network.sh failed on a temp rootfs"
fi
GADGET="$ROOTFS/usr/local/sbin/vayu-usb-gadget.sh"
[[ -f "$GADGET" && -x "$GADGET" ]] \
  || fail "vayu-usb-gadget.sh was not installed as an executable"
[[ "$(stat -c %a "$GADGET")" == "755" ]] || fail "vayu-usb-gadget.sh mode is not 0755"
grep -q '^USB_IP=10\.1\.2\.3/24$' "$ROOTFS/etc/default/vayu-usb-gadget" \
  || fail "etc/default/vayu-usb-gadget does not carry --usb-ip"
[[ -f "$ROOTFS/etc/systemd/system/vayu-usb-gadget.service" ]] \
  || fail "vayu-usb-gadget.service was not installed"
GADGET_LINK="$ROOTFS/etc/systemd/system/multi-user.target.wants/vayu-usb-gadget.service"
[[ -L "$GADGET_LINK" ]] || fail "vayu-usb-gadget.service is not enabled"
[[ "$(readlink "$GADGET_LINK")" == "/etc/systemd/system/vayu-usb-gadget.service" ]] \
  || fail "vayu-usb-gadget.service symlink points at $(readlink "$GADGET_LINK")"
FW_UNIT="$ROOTFS/etc/systemd/system/vayu-firewall-init.service"
FW_LINK="$ROOTFS/etc/systemd/system/multi-user.target.wants/vayu-firewall-init.service"
[[ -f "$FW_UNIT" ]] || fail "vayu-firewall-init.service was not written"
[[ -L "$FW_LINK" ]] || fail "vayu-firewall-init.service is not enabled"
grep -q '^ConditionPathExists=!/etc/vayu-firewall-ready$' "$FW_UNIT" \
  || fail "the firewall unit is not guarded by /etc/vayu-firewall-ready"
grep -q 'ufw --force enable' "$FW_UNIT" || fail "the firewall unit does not enable ufw"
SSHD_CONF="$ROOTFS/etc/ssh/sshd_config.d/99-vayu-hardening.conf"
[[ -f "$SSHD_CONF" ]] || fail "99-vayu-hardening.conf was not installed"
if grep -q 'PasswordAuthentication' "$SSHD_CONF"; then
  fail "PasswordAuthentication must not change without --disable-password-auth"
fi
[[ ! -e "$ROOTFS/etc/NetworkManager/system-connections/vayu-wifi.nmconnection" ]] \
  || fail "a Wi-Fi profile was written without --wifi-ssid"
ok "configure-network.sh populates a temp rootfs"

# d) --wifi-ssid + --wifi-psk-file + --disable-password-auth.
ROOTFS_WIFI="$TMP_DIR/rootfs-wifi"
mkdir -p "$ROOTFS_WIFI"
PSK_FILE="$TMP_DIR/psk.txt"
printf 'wifi-pass-1234\n' > "$PSK_FILE"
if ! "${CONFIGURE[@]}" --rootfs "$ROOTFS_WIFI" --usb-ip 172.16.42.1/24 \
     --wifi-ssid HomeNet --wifi-psk-file "$PSK_FILE" --disable-password-auth \
     >"$TMP_DIR/install-wifi.log" 2>&1; then
  cat "$TMP_DIR/install-wifi.log" >&2
  fail "configure-network.sh failed with the Wi-Fi flags"
fi
NM="$ROOTFS_WIFI/etc/NetworkManager/system-connections/vayu-wifi.nmconnection"
[[ -f "$NM" ]] || fail "vayu-wifi.nmconnection was not created"
[[ "$(stat -c %a "$NM")" == "600" ]] \
  || fail "vayu-wifi.nmconnection mode is $(stat -c %a "$NM"), expected 0600"
grep -q '^\[connection\]$' "$NM" || fail "the Wi-Fi profile has no [connection] section"
grep -q '^\[wifi\]$' "$NM" || fail "the Wi-Fi profile has no [wifi] section"
grep -q '^\[wifi-security\]$' "$NM" || fail "the Wi-Fi profile has no [wifi-security] section"
grep -q '^\[ipv4\]$' "$NM" || fail "the Wi-Fi profile has no [ipv4] section"
grep -q '^\[ipv6\]$' "$NM" || fail "the Wi-Fi profile has no [ipv6] section"
grep -q '^ssid=HomeNet$' "$NM" || fail "the Wi-Fi profile is missing the ssid"
grep -q '^key-mgmt=wpa-psk$' "$NM" || fail "the Wi-Fi profile is not wpa-psk"
grep -q '^psk=wifi-pass-1234$' "$NM" || fail "the Wi-Fi profile is missing the psk"
grep -q '^PasswordAuthentication no$' \
  "$ROOTFS_WIFI/etc/ssh/sshd_config.d/99-vayu-hardening.conf" \
  || fail "--disable-password-auth did not add PasswordAuthentication no"
ok "configure-network.sh writes a 0600 Wi-Fi profile and disables password auth"

# e) Invalid --usb-ip, a missing PSK and a missing rootfs are rejected.
for bad in "172.16.42.1" "not-an-ip" "172.16.42.1/24/8"; do
  if "${CONFIGURE[@]}" --rootfs "$TMP_DIR/absent" --usb-ip "$bad" --dry-run \
       >"$TMP_DIR/bad-ip.log" 2>&1; then
    fail "configure-network.sh should reject --usb-ip '$bad'"
  fi
  grep -q -- '--usb-ip' "$TMP_DIR/bad-ip.log" \
    || fail "the rejection of --usb-ip '$bad' should name the flag"
done
if ( unset WIFI_PSK; "${CONFIGURE[@]}" --rootfs "$TMP_DIR/absent" \
       --wifi-ssid HomeNet --dry-run ) >"$TMP_DIR/no-psk.log" 2>&1; then
  fail "configure-network.sh should require a PSK with --wifi-ssid"
fi
grep -q 'WIFI_PSK' "$TMP_DIR/no-psk.log" \
  || fail "the missing PSK error should mention WIFI_PSK"
if "${CONFIGURE[@]}" --rootfs "$TMP_DIR/absent" --dry-run --usb-ip 172.16.42.1/24 \
     --wifi-ssid HomeNet --wifi-psk-file "$TMP_DIR/no-such-psk" \
     >"$TMP_DIR/no-psk-file.log" 2>&1; then
  fail "configure-network.sh should reject a missing PSK file"
fi
if "${CONFIGURE[@]}" --rootfs "$TMP_DIR/absent" >"$TMP_DIR/no-rootfs.log" 2>&1; then
  fail "configure-network.sh should reject a missing rootfs directory"
fi
ok "configure-network.sh rejects invalid input"

# f) build-rootfs.sh --dry-run honours --wifi-ssid, --wifi-psk-file and --usb-ip.
KREL="7.0.0-gdeadbeef"
KERNEL_DIR="$TMP_DIR/kernel/$KREL"
mkdir -p "$KERNEL_DIR" "$TMP_DIR/module-stage/lib/modules/$KREL"
printf 'mock-module\n' > "$TMP_DIR/module-stage/lib/modules/$KREL/vayu_mock.ko"
tar -C "$TMP_DIR/module-stage" -czf "$KERNEL_DIR/modules.tar.gz" .
printf 'kernelrelease: %s\n' "$KREL" > "$KERNEL_DIR/build-info.txt"
BUILD_LOG="$TMP_DIR/build-dry-run.log"
if ! "${BUILD_ROOTFS[@]}" --kernel-dir "$KERNEL_DIR" --dry-run \
     --usb-ip 10.9.8.1/24 --wifi-ssid HomeNet --wifi-psk-file "$PSK_FILE" \
     >"$BUILD_LOG" 2>&1; then
  cat "$BUILD_LOG" >&2
  fail "build-rootfs.sh --dry-run failed with the networking flags"
fi
grep -qE '^  usb-ip: +10\.9\.8\.1/24$' "$BUILD_LOG" \
  || fail "build-rootfs.sh --dry-run ignored --usb-ip"
grep -qE '^  wifi-ssid: +HomeNet$' "$BUILD_LOG" \
  || fail "build-rootfs.sh --dry-run ignored --wifi-ssid"
grep -qF 'configure-network.sh --rootfs' "$BUILD_LOG" \
  || fail "build-rootfs.sh --dry-run did not plan configure-network.sh"
grep -qF -- '--usb-ip 10.9.8.1/24' "$BUILD_LOG" \
  || fail "the planned configure-network.sh call is missing --usb-ip"
grep -qF -- '--wifi-ssid HomeNet' "$BUILD_LOG" \
  || fail "the planned configure-network.sh call is missing --wifi-ssid"
grep -qF -- "--wifi-psk-file $PSK_FILE" "$BUILD_LOG" \
  || fail "the planned configure-network.sh call is missing --wifi-psk-file"
if grep -q 'wifi-pass-1234' "$BUILD_LOG"; then
  fail "build-rootfs.sh --dry-run leaked the Wi-Fi PSK"
fi
grep -qw ufw "$BUILD_LOG" || fail "build-rootfs.sh does not install ufw"
ok "build-rootfs.sh --dry-run honours --wifi-ssid and --usb-ip"

printf '\nall %d test cases passed\n' "$passed"
