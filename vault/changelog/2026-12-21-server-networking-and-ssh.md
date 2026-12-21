---
title: Server Networking, USB Gadget Fallback, and Hardened SSH
date: 2026-12-21
tags: [changelog, networking, ssh, usb-gadget, wifi, firewall, vayu]
spec: "[[server-networking-and-ssh]]"
---

## What changed
- Added ConfigFS USB Ethernet gadget (`overlay/networking/usr/local/sbin/vayu-usb-gadget.sh` + `vayu-usb-gadget.service`) exposing RNDIS `usb0` at `172.16.42.1/24` on boot for Windows/Linux recovery access.
- Added SSH hardening drop-in (`overlay/networking/etc/ssh/sshd_config.d/99-vayu-hardening.conf`) disabling root login and empty passwords, limiting auth tries, and configuring keepalives.
- Added `scripts/configure-network.sh` to install the USB gadget, SSH hardening (with optional `--disable-password-auth`), `0600` NetworkManager Wi-Fi profile (`--wifi-ssid` + `--wifi-psk-file`/`WIFI_PSK`), and a first-boot `ufw` default-deny + allow-OpenSSH systemd unit.
- Integrated `configure-network.sh` and `ufw` into `scripts/build-rootfs.sh` (`--wifi-ssid`, `--wifi-psk-file`, `--usb-ip`).
- Added `export MSYS_NO_PATHCONV=1` to `scripts/preflight.sh` and `scripts/backup-device.sh` to prevent Windows Git Bash path-rewriting on Android paths.
- Added `tests/test_networking_ssh.sh` (6 test cases; 36 total tests passing across the repo).

## Why
Implements [[server-networking-and-ssh]] for [[poco-x3-pro-mainline-server]], guaranteeing headless SSH reachability over both USB gadget Ethernet and Wi-Fi with hardened SSH and firewall defaults on first boot.

## Files
- `overlay/networking/usr/local/sbin/vayu-usb-gadget.sh`
- `overlay/networking/etc/systemd/system/vayu-usb-gadget.service`
- `overlay/networking/etc/ssh/sshd_config.d/99-vayu-hardening.conf`
- `scripts/configure-network.sh`
- `scripts/build-rootfs.sh`
- `scripts/preflight.sh`
- `scripts/backup-device.sh`
- `tests/test_networking_ssh.sh`
- `vault/specs/server-networking-and-ssh.md`
- `vault/changelog/2026-12-21-server-networking-and-ssh.md`
