---
title: Mainline Kernel and DTB Build Pipeline
date: 2026-12-21
tags: [changelog, kernel, dtb, sm8150, vayu]
spec: "[[mainline-kernel-and-dtb]]"
---

## What changed
- Added `config/kernel/vayu-server.fragment` enabling Docker/Podman container support (namespaces, cgroups v2, `overlayfs`, `veth`, `bridge`, `iptables`/`nftables`, NAT/conntrack, `seccomp`), USB gadget Ethernet (`ECM`/`NCM`/`RNDIS`), Qualcomm UFS/Wi-Fi (`ath10k`)/PMIC drivers, and `pstore`/`ramoops`.
- Added `scripts/setup-build-deps.sh` (with `--dry-run`) to install native ARM64 Ubuntu kernel build packages.
- Added `scripts/build-kernel.sh` to shallow-clone `https://gitlab.postmarketos.org/soc/qualcomm-sm8150/linux.git` at tag `v7.0.0-sm8150`, merge `defconfig` + `config/kernel/vayu-server.fragment`, build `Image.gz`, both `vayu` DTBs (`sm8150-xiaomi-vayu-tianma.dtb` and `sm8150-xiaomi-vayu-huaxing.dtb`), and modules, and stage verified `SHA256SUMS` + `build-info.txt` into `build/kernel/<release>/`.
- Added `tests/test_kernel_build.sh` (7 test cases) and updated `.agents/stack.json` and `.gitignore` (`build/`, `.cache/`).
- Verified a full native ARM64 build on the Oracle Ubuntu instance producing `7.0.0-g8e126dbc4044` (`Image.gz` 16 MB, `modules.tar.gz` 87 MB, both `vayu` DTBs 104 KB each, verified `SHA256SUMS`).

## Why
Implements [[mainline-kernel-and-dtb]] for [[poco-x3-pro-mainline-server]], providing a reproducible mainline Linux 7.0 SM8150 kernel and device tree build pipeline ready for the upcoming Debian rootfs and `boot.img` packaging spec.

## Files
- `.gitignore`
- `.agents/stack.json`
- `config/kernel/vayu-server.fragment`
- `scripts/setup-build-deps.sh`
- `scripts/build-kernel.sh`
- `tests/test_kernel_build.sh`
- `vault/specs/mainline-kernel-and-dtb.md`
- `vault/changelog/2026-12-21-mainline-kernel-and-dtb.md`
