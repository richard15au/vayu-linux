---
title: Headless Debian ARM64 Rootfs, Boot Image, and Flashing
date: 2026-12-21
status: ready
tags: [spec, rootfs, debian, bootimg, fastboot, vayu]
goal: "[[poco-x3-pro-mainline-server]]"
---

## Goal
Build a reproducible headless Debian ARM64 server rootfs (`rootfs.simg` + `initrd.img`) and panel-specific Android `boot.img` images (`boot-tianma.img`, `boot-huaxing.img`) natively on this Oracle ARM64 instance using the compiled SM8150 mainline kernel, plus a verified fastboot flashing script.

## Scope
- In:
  - `scripts/setup-rootfs-deps.sh` — Installs `debootstrap`, `mkbootimg`, `android-sdk-libsparse-utils`, `e2fsprogs` on Ubuntu with `--dry-run` support.
  - `scripts/build-rootfs.sh` — Builds a minimal headless Debian Bookworm ARM64 rootfs via `debootstrap`, installs `systemd`, `openssh-server`, `sudo`, `ca-certificates`, `curl`, `iproute2`, `iputils-ping`, `network-manager`, `wpasupplicant`, `initramfs-tools`, `e2fsprogs`, `kmod`, `udev`, `parted`, `zstd`; extracts staged kernel `modules.tar.gz` and runs `depmod`; optionally injects Qualcomm firmware blobs (`--firmware-dir`); creates admin user `vayu` (with `sudo` + optional `--ssh-key`); configures `LABEL=vayu-root` in `/etc/fstab` and a first-boot `resize2fs` systemd unit; generates `initrd.img` and `rootfs.simg` (Android sparse `ext4`, 4096-byte block size) in `build/images/<release>/`. Supports `--dry-run`.
  - `scripts/build-bootimg.sh` — Appends `sm8150-xiaomi-vayu-{tianma,huaxing}.dtb` to `Image.gz`, packages `boot-tianma.img` and `boot-huaxing.img` using verified `vayu` fastboot offsets (`pagesize=4096`, `base=0x00000000`, `kernel_offset=0x00008000`, `ramdisk_offset=0x01000000`, `second_offset=0x00f00000`, `tags_offset=0x00000100`, cmdline `root=LABEL=vayu-root rw rootwait console=tty0`), and writes/verifies `SHA256SUMS`. Supports `--dry-run`.
  - `scripts/flash-linux.sh` — Verifies `SHA256SUMS` in `<image-dir>`, enforces `--panel tianma|huaxing`, supports `--dry-run` and `--yes` (interactive confirmation otherwise), and flashes `boot` and `userdata` via `fastboot`.
  - `tests/test_rootfs_flashing.sh` — Mocked unit tests for `setup-rootfs-deps.sh`, `build-rootfs.sh`, `build-bootimg.sh`, and `flash-linux.sh` (including checksum tamper rejection, invalid panel rejection, and confirmation gate).
- Out:
  - Wi-Fi credentials / firewall / USB gadget networking configuration (`[[server-networking-and-ssh]]`).
  - Battery charge limit and UPS daemon (`[[power-management-and-ups]]`).
  - Docker installation (`[[container-runtime-and-services]]`).

## Data changes
- Local-only (gitignored) image output layout in `build/images/<release>/`:
  - `initrd.img`
  - `rootfs.simg`
  - `boot-tianma.img`
  - `boot-huaxing.img`
  - `SHA256SUMS`

## API / UI
CLI scripts (Bash, `set -euo pipefail`):
- `scripts/setup-rootfs-deps.sh [--dry-run]`
- `scripts/build-rootfs.sh --kernel-dir DIR [--out-dir DIR] [--suite NAME] [--hostname NAME] [--user NAME] [--ssh-key FILE] [--firmware-dir DIR] [--image-size-mb N] [--dry-run]`
- `scripts/build-bootimg.sh --kernel-dir DIR --initrd FILE [--out-dir DIR] [--cmdline STR] [--dry-run]`
- `scripts/flash-linux.sh <image-dir> --panel tianma|huaxing [--dry-run] [--yes] [--reboot]`

## Acceptance checks
- [ ] `bash -n scripts/*.sh tests/*.sh` and all tests in `tests/test_*.sh` pass cleanly.
- [ ] `scripts/flash-linux.sh` aborts on missing/tampered `SHA256SUMS`, invalid `--panel`, or declined confirmation, and succeeds on `--dry-run`.
- [ ] Real native ARM64 build on this Oracle instance produces `initrd.img`, `rootfs.simg`, `boot-tianma.img`, `boot-huaxing.img`, and verified `SHA256SUMS` in `build/images/7.0.0-g8e126dbc4044/`.

## Files likely involved
- `scripts/setup-rootfs-deps.sh`
- `scripts/build-rootfs.sh`
- `scripts/build-bootimg.sh`
- `scripts/flash-linux.sh`
- `tests/test_rootfs_flashing.sh`

## Tasks (orchestrator ticks these off as it goes)
- [x] Install rootfs/bootimg build tools on Oracle instance
- [x] Implement `setup-rootfs-deps.sh`, `build-rootfs.sh`, `build-bootimg.sh`, `flash-linux.sh`, and `tests/test_rootfs_flashing.sh`
- [x] Run real native ARM64 Debian rootfs + `boot.img` build on Oracle instance
- [x] Review diff minimality and run all checks
- [x] Write changelog note, commit, open PR, and auto-merge
