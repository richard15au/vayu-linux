#!/usr/bin/env bash
# Expose the Poco X3 Pro (vayu) as a ConfigFS RNDIS USB Ethernet gadget and bring up usb0.
set -euo pipefail

# /etc/default/vayu-usb-gadget (written by scripts/configure-network.sh) may override USB_IP.
if [[ -r /etc/default/vayu-usb-gadget ]]; then
  # shellcheck source=/dev/null
  . /etc/default/vayu-usb-gadget
fi
USB_IP="${USB_IP:-172.16.42.1/24}"

GADGET=/sys/kernel/config/usb_gadget/vayu

log() { echo "vayu-usb-gadget: $*"; }

mountpoint -q /sys/kernel/config || mount -t configfs none /sys/kernel/config

mkdir -p "$GADGET/strings/0x409" "$GADGET/functions/rndis.usb0" \
  "$GADGET/configs/c.1/strings/0x409"

# 0x1d6b:0104 is the Linux Foundation "Multifunction Composite Gadget" (RNDIS + ACM),
# which Windows and Linux both enumerate without extra drivers or INF files.
echo 0x1d6b > "$GADGET/idVendor"
echo 0x0104 > "$GADGET/idProduct"
echo Xiaomi > "$GADGET/strings/0x409/manufacturer"
echo "Poco X3 Pro Linux Server" > "$GADGET/strings/0x409/product"
echo vayu-server > "$GADGET/strings/0x409/serialnumber"
echo rndis > "$GADGET/configs/c.1/strings/0x409/configuration"
ln -sfn "$GADGET/functions/rndis.usb0" "$GADGET/configs/c.1/rndis.usb0"

UDC=$(ls /sys/class/udc 2>/dev/null | head -n 1 || true)
if [[ -z "$UDC" ]]; then
  log "no UDC in /sys/class/udc (USB gadget controller missing); nothing to bind"
  exit 0
fi

bound_udc=$(cat "$GADGET/UDC" 2>/dev/null || true)
if [[ -n "$bound_udc" ]]; then
  log "gadget already bound to $bound_udc"
else
  echo "$UDC" > "$GADGET/UDC"
fi

# Binding the UDC makes the network device appear asynchronously.
for _ in {1..25}; do
  if [[ -e /sys/class/net/usb0 ]]; then
    break
  fi
  sleep 0.2
done

ip addr replace "$USB_IP" dev usb0
ip link set usb0 up
log "usb0 up with $USB_IP on UDC $UDC"
