---
title: Container Runtime (Docker) and Baseline Health Checks
date: 2026-12-21
status: ready
tags: [spec, docker, containers, monitoring, vayu]
goal: "[[poco-x3-pro-mainline-server]]"
---

## Goal
Provision Docker Engine (with `overlay2` storage driver and log rotation tuned for UFS flash longevity) and a lightweight health check command on the Poco X3 Pro (`vayu`) Debian ARM64 server.

## Scope
- In:
  - `overlay/containers/etc/docker/daemon.json` — Configures `overlay2` storage driver, `json-file` log driver with `max-size: 10m` and `max-file: 3` (prevents log bloat on UFS flash), and `live-restore: true`.
  - `overlay/containers/usr/local/bin/vayu-health.sh` — Lightweight CLI health check printing uptime, CPU/memory usage, UFS root disk usage, thermal zone temperatures, battery capacity/status, `usb0`/Wi-Fi IPs, and Docker daemon status (supports `--sys-root` / env overrides for testing).
  - `overlay/containers/etc/systemd/system/vayu-docker-init.service` — First-boot oneshot unit (`ConditionPathExists=!/etc/vayu-docker-ready`, `After=network-online.target`) that installs `docker.io` and `docker-compose` (if not already installed), adds the admin user to the `docker` group, enables `docker.service`, and touches `/etc/vayu-docker-ready`.
  - `scripts/configure-containers.sh` — Installs `daemon.json`, `vayu-health.sh` (`0755`), and `vayu-docker-init.service` (enabled in `multi-user.target.wants`) into `--rootfs DIR`, substituting `--user` (default `vayu`). Supports `--dry-run`.
  - `tests/test_containers.sh` — Validates `daemon.json` JSON syntax and required keys (`storage-driver`, `log-driver`, `max-size`, `live-restore`), tests `configure-containers.sh` (`--dry-run` and temp rootfs install), and tests `vayu-health.sh` output.
- Out:
  - Running specific application stacks (Portainer, Pi-hole, etc.) — user chooses containers after first boot.

## Data changes
- Files installed inside the target rootfs:
  - `/etc/docker/daemon.json` (`0644`)
  - `/usr/local/bin/vayu-health.sh` (`0755`)
  - `/etc/systemd/system/vayu-docker-init.service` (`0644`, enabled in `multi-user.target.wants`)

## API / UI
- `scripts/configure-containers.sh --rootfs DIR [--user vayu] [--dry-run]`
- `vayu-health.sh`

## Acceptance checks
- [ ] `overlay/containers/etc/docker/daemon.json` is valid JSON with `overlay2`, log rotation (`10m`, `3` files), and `live-restore: true`.
- [ ] `scripts/configure-containers.sh` installs all files and systemd symlink into a temp rootfs and substitutes `--user`.
- [ ] `vayu-health.sh` runs cleanly on Linux and prints system/storage/network/docker summary lines.
- [ ] `bash -n` and `tests/test_containers.sh` pass cleanly.

## Files likely involved
- `overlay/containers/etc/docker/daemon.json`
- `overlay/containers/usr/local/bin/vayu-health.sh`
- `overlay/containers/etc/systemd/system/vayu-docker-init.service`
- `scripts/configure-containers.sh`
- `tests/test_containers.sh`

## Tasks (orchestrator ticks these off as it goes)
- [x] Implement Docker daemon config, `vayu-health.sh`, `vayu-docker-init.service`, and `configure-containers.sh`
- [x] Implement `tests/test_containers.sh` and verify all checks pass
- [x] Integrate `configure-containers.sh` into `build-rootfs.sh`
- [x] Write changelog note, commit, open PR, and auto-merge
