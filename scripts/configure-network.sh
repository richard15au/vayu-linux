#!/usr/bin/env bash
# Install the networking/SSH overlay (USB gadget, Wi-Fi profile, hardening, ufw) into a rootfs.
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
REPO_ROOT=$(cd "$SCRIPT_DIR/.." && pwd)
OVERLAY_DIR="$REPO_ROOT/overlay/networking"

ROOTFS=""
USB_IP="172.16.42.1/24"
WIFI_SSID=""
WIFI_PSK_FILE=""
DISABLE_PASSWORD_AUTH=0
DRY_RUN=0

usage() {
  cat <<'USAGE'
Usage: scripts/configure-network.sh --rootfs DIR [--usb-ip 172.16.42.1/24]
                                    [--wifi-ssid SSID] [--wifi-psk-file FILE]
                                    [--disable-password-auth] [--dry-run]

Installs the USB Ethernet gadget script/unit, SSH hardening drop-in, an optional
NetworkManager Wi-Fi profile and a first-boot ufw unit into DIR (/ for a live
system).

  --rootfs DIR             target rootfs directory
  --usb-ip CIDR            IPv4/CIDR for usb0 (default: 172.16.42.1/24)
  --wifi-ssid SSID         create a NetworkManager Wi-Fi profile for SSID
  --wifi-psk-file FILE     read the WPA passphrase from FILE (else WIFI_PSK env)
  --disable-password-auth  also disable SSH PasswordAuthentication
  --dry-run                print the resolved settings and planned actions, then exit
  -h, --help               show this help
USAGE
}

die() { echo "configure-network: $*" >&2; exit 1; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    --rootfs)
      [[ $# -ge 2 && -n "$2" ]] || die "--rootfs requires a directory"
      ROOTFS="$2"
      shift 2
      ;;
    --usb-ip)
      [[ $# -ge 2 && -n "$2" ]] || die "--usb-ip requires an IPv4 CIDR"
      USB_IP="$2"
      shift 2
      ;;
    --wifi-ssid)
      [[ $# -ge 2 && -n "$2" ]] || die "--wifi-ssid requires an SSID"
      WIFI_SSID="$2"
      shift 2
      ;;
    --wifi-psk-file)
      [[ $# -ge 2 && -n "$2" ]] || die "--wifi-psk-file requires a file"
      WIFI_PSK_FILE="$2"
      shift 2
      ;;
    --disable-password-auth) DISABLE_PASSWORD_AUTH=1; shift ;;
    --dry-run) DRY_RUN=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) die "unknown argument: $1" ;;
  esac
done

[[ -n "$ROOTFS" ]] || die "--rootfs is required"
[[ "$USB_IP" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+/[0-9]+$ ]] \
  || die "--usb-ip must look like an IPv4 CIDR (e.g. 172.16.42.1/24), got: $USB_IP"

# The passphrase is only ever read from a file or the environment, never argv.
WIFI_PSK="${WIFI_PSK:-}"
if [[ -n "$WIFI_SSID" ]]; then
  [[ "$WIFI_SSID" != *[[:cntrl:]]* ]] || die "--wifi-ssid must not contain control characters"
  if [[ -n "$WIFI_PSK_FILE" ]]; then
    [[ -s "$WIFI_PSK_FILE" ]] || die "wifi psk file not found or empty: $WIFI_PSK_FILE"
    WIFI_PSK=$(<"$WIFI_PSK_FILE")
  fi
  [[ -n "$WIFI_PSK" ]] \
    || die "--wifi-ssid requires --wifi-psk-file or the WIFI_PSK environment variable"
  [[ "$WIFI_PSK" != *[[:cntrl:]]* ]] || die "the wifi psk must not contain control characters"
elif [[ -n "$WIFI_PSK_FILE" ]]; then
  die "--wifi-psk-file requires --wifi-ssid"
fi

ROOTFS="${ROOTFS%/}"
if [[ "$DRY_RUN" -eq 1 ]]; then
  echo "configure-network: dry run, nothing will be written"
  printf '  rootfs:                %s\n' "${ROOTFS:-/}"
  printf '  usb-ip:                %s\n' "$USB_IP"
  printf '  wifi-ssid:             %s\n' "${WIFI_SSID:-<none>}"
  printf '  wifi-psk:              %s\n' "$([[ -n "$WIFI_PSK" ]] && echo '<set>' || echo '<unset>')"
  printf '  disable-password-auth: %s\n' \
    "$([[ "$DISABLE_PASSWORD_AUTH" -eq 1 ]] && echo yes || echo no)"
  echo "planned actions:"
  printf '  install -m 0755 vayu-usb-gadget.sh -> %s/usr/local/sbin/vayu-usb-gadget.sh\n' "$ROOTFS"
  printf '  write %s/etc/default/vayu-usb-gadget (USB_IP=%s)\n' "$ROOTFS" "$USB_IP"
  printf '  install -m 0644 vayu-usb-gadget.service and enable it in multi-user.target.wants\n'
  printf '  install -m 0644 99-vayu-hardening.conf%s\n' \
    "$([[ "$DISABLE_PASSWORD_AUTH" -eq 1 ]] && echo ' with PasswordAuthentication no' || echo '')"
  if [[ -n "$WIFI_SSID" ]]; then
    printf '  write %s/etc/NetworkManager/system-connections/vayu-wifi.nmconnection (0600, ssid %s)\n' \
      "$ROOTFS" "$WIFI_SSID"
  fi
  printf '  write %s/etc/systemd/system/vayu-firewall-init.service and enable it in multi-user.target.wants\n' "$ROOTFS"
  exit 0
fi

ROOTFS="${ROOTFS:-/}"
[[ -d "$ROOTFS" ]] || die "rootfs directory not found: $ROOTFS"

install -D -m 0755 "$OVERLAY_DIR/usr/local/sbin/vayu-usb-gadget.sh" \
  "$ROOTFS/usr/local/sbin/vayu-usb-gadget.sh"

install -d "$ROOTFS/etc/default"
printf 'USB_IP=%s\n' "$USB_IP" > "$ROOTFS/etc/default/vayu-usb-gadget"
chmod 0644 "$ROOTFS/etc/default/vayu-usb-gadget"

install -d "$ROOTFS/etc/systemd/system/multi-user.target.wants"
install -D -m 0644 "$OVERLAY_DIR/etc/systemd/system/vayu-usb-gadget.service" \
  "$ROOTFS/etc/systemd/system/vayu-usb-gadget.service"
ln -sfn /etc/systemd/system/vayu-usb-gadget.service \
  "$ROOTFS/etc/systemd/system/multi-user.target.wants/vayu-usb-gadget.service"

install -D -m 0644 "$OVERLAY_DIR/etc/ssh/sshd_config.d/99-vayu-hardening.conf" \
  "$ROOTFS/etc/ssh/sshd_config.d/99-vayu-hardening.conf"
if [[ "$DISABLE_PASSWORD_AUTH" -eq 1 ]]; then
  printf 'PasswordAuthentication no\n' \
    >> "$ROOTFS/etc/ssh/sshd_config.d/99-vayu-hardening.conf"
fi

if [[ -n "$WIFI_SSID" ]]; then
  install -d -m 0700 "$ROOTFS/etc/NetworkManager/system-connections"
  NM_FILE="$ROOTFS/etc/NetworkManager/system-connections/vayu-wifi.nmconnection"
  (
    umask 077
    cat > "$NM_FILE" <<EOF
[connection]
id=vayu-wifi
type=wifi

[wifi]
mode=infrastructure
ssid=$WIFI_SSID

[wifi-security]
key-mgmt=wpa-psk
psk=$WIFI_PSK

[ipv4]
method=auto

[ipv6]
method=auto
EOF
  )
  chmod 0600 "$NM_FILE"
fi

cat > "$ROOTFS/etc/systemd/system/vayu-firewall-init.service" <<'EOF'
[Unit]
Description=Enable the ufw default-deny firewall on first boot
ConditionPathExists=!/etc/vayu-firewall-ready
After=network.target

[Service]
Type=oneshot
ExecStart=/bin/sh -c 'ufw default deny incoming && ufw default allow outgoing && ufw allow OpenSSH && ufw --force enable && touch /etc/vayu-firewall-ready'

[Install]
WantedBy=multi-user.target
EOF
chmod 0644 "$ROOTFS/etc/systemd/system/vayu-firewall-init.service"
ln -sfn /etc/systemd/system/vayu-firewall-init.service \
  "$ROOTFS/etc/systemd/system/multi-user.target.wants/vayu-firewall-init.service"

echo "configure-network: networking overlay installed into ${ROOTFS} (usb0 $USB_IP, wifi ${WIFI_SSID:-<none>})"
