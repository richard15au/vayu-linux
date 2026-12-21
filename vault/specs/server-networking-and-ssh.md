---
title: Server Networking, USB Gadget Fallback, and Hardened SSH
date: 2026-12-21
status: ready
tags: [spec, networking, ssh, usb-gadget, wifi, firewall, vayu]
goal: "[[poco-x3-pro-mainline-server]]"
---

## Goal
Ensure the headless Debian ARM64 server on Poco X3 Pro (`vayu`) is reliably reachable on first boot over both **USB gadget Ethernet** (`usb0` at `172.16.42.1` for local Windows/Linux recovery) and **persistent Wi-Fi** (via NetworkManager), with hardened SSH and a `ufw` firewall.

## Scope
- In:
  - `overlay/networking/usr/local/sbin/vayu-usb-gadget.sh` — ConfigFS USB gadget setup script that configures an RNDIS + ECM/NCM Ethernet gadget (`usb0`), binds it to the first available UDC in `/sys/class/udc/`, assigns `172.16.42.1/24` to `usb0`, and runs cleanly (idempotent if already configured, graceful exit if no UDC present).
  - `overlay/networking/etc/systemd/system/vayu-usb-gadget.service` — Systemd unit (`WantedBy=multi-user.target`) running `vayu-usb-gadget.sh` on boot.
  - `overlay/networking/etc/ssh/sshd_config.d/99-vayu-hardening.conf` — Hardens SSH: disables root login (`PermitRootLogin no`), disables empty passwords, limits auth tries, enables keepalives (`ClientAliveInterval 60`). Keeps password auth enabled only if no SSH key was injected (disabled automatically when `--ssh-key` is passed).
  - `scripts/configure-network.sh` — Applies the networking overlay into a target rootfs directory (or live system with `--rootfs /`): installs `vayu-usb-gadget.sh`, `vayu-usb-gadget.service`, SSH hardening config, optional NetworkManager Wi-Fi profile (`--wifi-ssid` + `--wifi-psk-file` or `WIFI_PSK` env var so secrets are never passed on ps/committed), optional `--disable-password-auth`, and `ufw` default-deny-incoming + allow-SSH rules. Supports `--dry-run`.
  - Integrate `scripts/configure-network.sh` into `scripts/build-rootfs.sh` (optional `--wifi-ssid`, `--wifi-psk-file`, `--usb-ip`) AND install `ufw` in `EXTRA_PACKAGES`.
  - Also add `export MSYS_NO_PATHCONV=1` to `scripts/preflight.sh` and `scripts/backup-device.sh` so Windows Git Bash users don't hit path-mangling issues.
  - `tests/test_networking_ssh.sh` — Automated tests validating the overlay files, `configure-network.sh` against a temp fake rootfs (verifying systemd unit, USB gadget script, SSH hardening, Wi-Fi `.nmconnection` permissions `0600`, `--disable-password-auth`, and `--dry-run`), and `build-rootfs.sh --dry-run` with Wi-Fi flags.
- Out:
  - Committing any real Wi-Fi SSID/password or SSH private keys.
  - Battery charge limiting and UPS shutdown (`[[power-management-and-ups]]`).
  - Docker installation (`[[container-runtime-and-services]]`).

## Data changes
- Files installed inside the target Debian rootfs:
  - `/usr/local/sbin/vayu-usb-gadget.sh` (`0755`)
  - `/etc/systemd/system/vayu-usb-gadget.service` (`0644`, enabled in `multi-user.target.wants`)
  - `/etc/ssh/sshd_config.d/99-vayu-hardening.conf` (`0644`)
  - `/etc/NetworkManager/system-connections/vayu-wifi.nmconnection` (`0600`, only when `--wifi-ssid` is provided)

## API / UI
CLI scripts (Bash, `set -euo pipefail`):
- `scripts/configure-network.sh --rootfs DIR [--usb-ip 172.16.42.1/24] [--wifi-ssid SSID] [--wifi-psk-file FILE] [--disable-password-auth] [--dry-run]`
- `scripts/build-rootfs.sh ... [--wifi-ssid SSID] [--wifi-psk-file FILE] [--usb-ip CIDR]`

## Acceptance checks
- [ ] `scripts/configure-network.sh` installs `vayu-usb-gadget.sh` (`0755`), `vayu-usb-gadget.service` (enabled symlink), and `99-vayu-hardening.conf` into a temp rootfs.
- [ ] When `--wifi-ssid` and `--wifi-psk-file` (or `WIFI_PSK`) are passed, `vayu-wifi.nmconnection` is created with `0600` permissions and valid NetworkManager `[connection]`/`[wifi]`/`[wifi-security]` sections.
- [ ] When `--disable-password-auth` is passed, `PasswordAuthentication no` is added to `99-vayu-hardening.conf`.
- [ ] `bash -n scripts/*.sh tests/*.sh overlay/networking/usr/local/sbin/*.sh` and all tests in `tests/test_*.sh` pass cleanly.

## Files likely involved
- `overlay/networking/usr/local/sbin/vayu-usb-gadget.sh`
- `overlay/networking/etc/systemd/system/vayu-usb-gadget.service`
- `overlay/networking/etc/ssh/sshd_config.d/99-vayu-hardening.conf`
- `scripts/configure-network.sh`
- `scripts/build-rootfs.sh`
- `scripts/preflight.sh`
- `scripts/backup-device.sh`
- `tests/test_networking_ssh.sh`

## Tasks (orchestrator ticks these off as it goes)
- [x] Implement networking overlay, `scripts/configure-network.sh`, `build-rootfs.sh` integration, and Windows `MSYS_NO_PATHCONV=1` fix
- [x] Implement `tests/test_networking_ssh.sh` and verify all checks pass
- [x] Review diff minimality and run all checks
- [x] Write changelog note, commit, open PR, and auto-merge
