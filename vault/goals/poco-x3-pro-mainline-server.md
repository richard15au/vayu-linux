---
title: Port Mainline Linux to Poco X3 Pro (vayu) as a Headless Server
date: 2026-12-21
status: active
tags: [goal, mainline-linux, vayu, sm8150, home-server]
---

## Outcome
A rooted Xiaomi Poco X3 Pro (`vayu`, 8GB RAM / 256GB UFS, Qualcomm Snapdragon 860 / SM8150) boots a reproducible mainline Linux kernel and headless Linux server OS, stays reachable 24/7 over SSH and Wi-Fi (with USB gadget networking as a recovery fallback), manages its battery safely as a built-in UPS, and runs containerized server workloads reliably.

## Hardware & Starting State
- **Device**: Xiaomi Poco X3 Pro (`vayu`), 8GB RAM / 256GB UFS storage, SM8150 SoC.
- **Current state**: Bootloader unlocked and device already rooted.
- **Target role**: Always-on headless ARM64 Linux server (no desktop UI, cellular, or camera required).

## Measure
The goal is reached when all of the following are verified on the physical device:
- **Reproducible boot**: Mainline Linux boots cleanly from internal flash across cold boots and reboots without manual intervention.
- **Core hardware working**: All 8 CPU cores, ~8GB RAM, and the 256GB UFS storage partition are mounted and usable; thermals stay within safe operating limits under sustained load.
- **Reliable connectivity**: Persistent Wi-Fi connection with static/DHCP-reserved IP, hardened key-only SSH access, and working USB gadget Ethernet (`usb0`) fallback for local recovery.
- **24/7 power & battery safety**: Charging cap/limit configured to prevent battery swelling while plugged in continuously, plus automated safe shutdown on low battery (UPS behavior) and auto-boot when power returns.
- **Server workloads**: Container runtime (Docker or Podman) runs cleanly with mainline kernel cgroups/namespaces/networking enabled, demonstrated by a persistent test service surviving a reboot.
- **Documented & repeatable**: Build, flash, backup, and rollback steps are scripted and documented in this repository so the device can be reflashed or restored to Android if needed.

## Specs
Planned specs that will deliver this goal (to be drafted in `vault/specs/`):
- [[device-backup-and-preflight]] — Partition backups (`boot`, `dtbo`, `persist`, `efs`/modem), firmware extraction, and rollback procedure before flashing.
- [[mainline-kernel-and-dtb]] — Mainline/SM8150 Linux kernel config (with server, Docker/cgroup, Wi-Fi, USB gadget, and PMIC options) and `vayu` device tree build pipeline.
- [[headless-rootfs-and-flashing]] — Minimal headless ARM64 rootfs (Debian or Alpine/postmarketOS base), initramfs, `boot.img` packaging, and flashing workflow onto `userdata` or dedicated partition.
- [[server-networking-and-ssh]] — Persistent Wi-Fi configuration, USB gadget network fallback, firewall, and hardened SSH setup.
- [[power-management-and-ups]] — Battery charge limiting, thermal tuning, low-battery graceful shutdown daemon, and charger auto-boot configuration.
- [[container-runtime-and-services]] — Docker/Podman setup, storage layout on UFS, and baseline monitoring/health checks.

## Deadline
Open (milestone-driven).
