---
title: Headless Debian ARM64 Rootfs, Boot Image, and Flashing
date: 2026-12-21
tags: [changelog, rootfs, debian, bootimg, fastboot, vayu]
spec: "[[headless-rootfs-and-flashing]]"
---

## What changed
- Added `scripts/setup-rootfs-deps.sh` to install `debootstrap`, `mkbootimg`, `android-sdk-libsparse-utils`, `e2fsprogs`, `cpio`, and `gzip` (with `--dry-run`).
- Added `scripts/build-rootfs.sh` to bootstrap a headless Debian Bookworm ARM64 server rootfs, install `openssh-server`, `network-manager`, `wpasupplicant`, `initramfs-tools`, and `sudo`, inject the staged SM8150 kernel modules (preserving Debian's `/lib -> usr/lib` symlink) and kernel config, configure admin user `vayu` + first-boot `resize2fs` systemd unit, and package `initrd.img` + Android sparse `rootfs.simg`.
- Added `scripts/build-bootimg.sh` to append `sm8150-xiaomi-vayu-{tianma,huaxing}.dtb` to `Image.gz`, package `boot-tianma.img` and `boot-huaxing.img` using verified `vayu` fastboot offsets (including a clean workaround for Ubuntu 24.04's missing `gki` python module in `mkbootimg`), and write/verify `SHA256SUMS`.
- Added `scripts/flash-linux.sh` to verify `SHA256SUMS`, require explicit panel selection (`--panel tianma|huaxing`) and interactive confirmation (`--yes` override), and flash `boot` + `userdata` via `fastboot`.
- Added `tests/test_rootfs_flashing.sh` (12 test cases; 30 total tests across the repo).
- Verified a full native ARM64 build on this Oracle instance producing `build/images/7.0.0-g8e126dbc4044/{initrd.img,rootfs.simg,boot-tianma.img,boot-huaxing.img,SHA256SUMS}`.

## Why
Implements [[headless-rootfs-and-flashing]] for [[poco-x3-pro-mainline-server]], producing ready-to-flash headless Debian ARM64 server images for the Poco X3 Pro (`vayu`).

## Files
- `scripts/setup-rootfs-deps.sh`
- `scripts/build-rootfs.sh`
- `scripts/build-bootimg.sh`
- `scripts/flash-linux.sh`
- `tests/test_rootfs_flashing.sh`
- `vault/specs/headless-rootfs-and-flashing.md`
- `vault/changelog/2026-12-21-headless-rootfs-and-flashing.md`
