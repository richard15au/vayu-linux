---
title: Container Runtime (Docker) and Baseline Health Checks
date: 2026-12-21
tags: [changelog, docker, containers, monitoring, vayu]
spec: "[[container-runtime-and-services]]"
---

## What changed
- Added `overlay/containers/etc/docker/daemon.json` configuring `overlay2`, `json-file` log rotation (`10m` x 3 files for UFS flash longevity), and `live-restore: true`.
- Added `overlay/containers/usr/local/bin/vayu-health.sh` for quick server health checks (uptime, memory, UFS disk, battery, IPs, Docker status).
- Added `overlay/containers/etc/systemd/system/vayu-docker-init.service` (first-boot `docker.io` + `docker-compose` installer and `docker` group setup).
- Added `scripts/configure-containers.sh`, integrated it into `scripts/build-rootfs.sh`, and added `tests/test_containers.sh` (5 test cases).

## Why
Implements [[container-runtime-and-services]] for [[poco-x3-pro-mainline-server]], enabling containerized workloads and simple operational monitoring on the Poco X3 Pro ARM64 server.

## Files
- `overlay/containers/etc/docker/daemon.json`
- `overlay/containers/usr/local/bin/vayu-health.sh`
- `overlay/containers/etc/systemd/system/vayu-docker-init.service`
- `scripts/configure-containers.sh`
- `scripts/build-rootfs.sh`
- `tests/test_containers.sh`
- `vault/specs/container-runtime-and-services.md`
- `vault/changelog/2026-12-21-container-runtime-and-services.md`
