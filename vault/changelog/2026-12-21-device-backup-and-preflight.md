---
title: Device Backup and Preflight Scripts
date: 2026-12-21
tags: [changelog, preflight, backup, vayu]
spec: "[[device-backup-and-preflight]]"
---

## What changed
- Added `scripts/preflight.sh` to verify host tools (`adb`, `fastboot`, `sha256sum`), confirm the connected device is a rooted Poco X3 Pro (`vayu`), support `ADB_SERIAL` (USB or TCP/IP), and write a hardware/partition report to `backups/<timestamp>/device-info.txt`.
- Added `scripts/backup-device.sh` to dump 10 critical partitions (`boot`, `dtbo`, `vbmeta`, `vbmeta_system`, `recovery`, `persist`, `modemst1`, `modemst2`, `fsg`, `fsc`), extract Qualcomm firmware blobs from `/vendor/firmware_mnt/image` and `/vendor/firmware`, and verify `SHA256SUMS`.
- Added `scripts/restore-boot.sh` to verify `SHA256SUMS` before flashing `boot`, `dtbo`, and `vbmeta` via `fastboot`, with `--dry-run` and interactive confirmation (`--yes` override).
- Added mocked unit test suite `tests/test_backup_preflight.sh` (11 test cases) and wired `bash -n`, optional `shellcheck`, and tests into `.agents/stack.json`.
- Updated `.gitignore` to ignore `backups/`, `firmware/`, and `*.img` so device-unique dumps are never committed.

## Why
Implements [[device-backup-and-preflight]] as the first safety milestone toward [[poco-x3-pro-mainline-server]], ensuring irreplaceable device partitions and Qualcomm firmware blobs are backed up and verifiable before any mainline Linux flashing occurs.

## Files
- `.gitignore`
- `.agents/stack.json`
- `scripts/preflight.sh`
- `scripts/backup-device.sh`
- `scripts/restore-boot.sh`
- `tests/test_backup_preflight.sh`
- `vault/specs/device-backup-and-preflight.md`
- `vault/changelog/2026-12-21-device-backup-and-preflight.md`
