---
title: Mainline Kernel and DTB Build Pipeline
date: 2026-12-21
status: ready
tags: [spec, kernel, dtb, sm8150, vayu]
goal: "[[poco-x3-pro-mainline-server]]"
---

## Goal
Reproducibly build a mainline SM8150 Linux kernel (`Image.gz`), `vayu` device tree blob(s), and kernel modules natively on this Oracle Ubuntu ARM64 instance with server, Docker/container, USB gadget networking, UFS, Wi-Fi, and battery/PMIC support enabled.

## Scope
- In:
  - `config/kernel/vayu-server.fragment` — Kconfig fragment layered onto `defconfig` enabling Docker/Podman container requirements (namespaces, cgroups v2, `overlayfs`, `veth`, `bridge`, `iptables`/`nftables`, NAT/conntrack, `seccomp`), USB gadget Ethernet (`USB_CONFIGFS_ECM`/`RNDIS`/`NCM`), Qualcomm UFS/Wi-Fi/PMIC/battery drivers, and `ramoops`/pstore crash logs.
  - `scripts/setup-build-deps.sh` — Installs native ARM64 kernel build dependencies on Ubuntu (`build-essential`, `bc`, `bison`, `flex`, `libssl-dev`, `libelf-dev`, `device-tree-compiler`, `lz4`, `kmod`, `cpio`, `git`, `python3`) with `--dry-run` support.
  - `scripts/build-kernel.sh` — Shallow-clones `https://gitlab.postmarketos.org/soc/qualcomm-sm8150/linux.git` (default branch `sm8150/6.18`, overridable via `KERNEL_REPO` and `KERNEL_BRANCH`), merges `defconfig` + `config/kernel/vayu-server.fragment`, builds `Image.gz`, `qcom/sm8150-xiaomi-vayu*.dtb`, and modules natively on `aarch64` (or via `CROSS_COMPILE` if non-aarch64), packages outputs into `build/kernel/<release>/` with `SHA256SUMS` and `build-info.txt`. Supports `--dry-run`, `--jobs N`, `--source-dir DIR`, `--out-dir DIR`.
  - `tests/test_kernel_build.sh` — Validates `config/kernel/vayu-server.fragment` required symbols/format and tests `scripts/setup-build-deps.sh --dry-run` and `scripts/build-kernel.sh --dry-run` (plus error handling on bad args).
  - `.gitignore` updated to ignore `build/` and `.cache/`.
  - `.agents/stack.json` updated so `test` runs all `tests/test_*.sh`.
- Out:
  - Debian rootfs creation, initramfs, and `boot.img` packaging (`[[headless-rootfs-and-flashing]]`).
  - Flashing anything to the phone.
  - Committing kernel source trees or compiled binaries.

## Data changes
- Local-only (gitignored) build cache & output layout:
  - `.cache/linux/` — shallow clone of upstream SM8150 kernel tree
  - `build/kernel/<release>/Image.gz`
  - `build/kernel/<release>/dtbs/sm8150-xiaomi-vayu*.dtb`
  - `build/kernel/<release>/modules.tar.gz`
  - `build/kernel/<release>/config`
  - `build/kernel/<release>/build-info.txt`
  - `build/kernel/<release>/SHA256SUMS`

## API / UI
CLI scripts (Bash, `set -euo pipefail`):
- `scripts/setup-build-deps.sh [--dry-run]`
- `scripts/build-kernel.sh [--repo URL] [--branch NAME] [--source-dir DIR] [--out-dir DIR] [--jobs N] [--dry-run]`

## Acceptance checks
- [ ] `config/kernel/vayu-server.fragment` contains valid Kconfig lines covering containers/Docker, USB gadget Ethernet, UFS, Wi-Fi, PMIC/battery, and pstore/ramoops.
- [ ] `scripts/setup-build-deps.sh --dry-run` and `scripts/build-kernel.sh --dry-run` succeed and print planned steps cleanly.
- [ ] `bash -n scripts/*.sh tests/*.sh` and all tests in `tests/test_*.sh` pass cleanly.
- [ ] Real native ARM64 kernel build on this Oracle Ubuntu instance produces `Image.gz`, `sm8150-xiaomi-vayu*.dtb`, `modules.tar.gz`, and verified `SHA256SUMS` in `build/kernel/`.

## Files likely involved
- `.gitignore`
- `.agents/stack.json`
- `config/kernel/vayu-server.fragment`
- `scripts/setup-build-deps.sh`
- `scripts/build-kernel.sh`
- `tests/test_kernel_build.sh`

## Tasks (orchestrator ticks these off as it goes)
- [x] Update `.gitignore` and `.agents/stack.json`
- [x] Create `config/kernel/vayu-server.fragment`, `scripts/setup-build-deps.sh`, `scripts/build-kernel.sh`, and `tests/test_kernel_build.sh`
- [x] Install build deps and run real native ARM64 kernel build on Oracle instance
- [x] Review diff minimality and run all checks
- [x] Write changelog note, commit, open PR, and auto-merge
