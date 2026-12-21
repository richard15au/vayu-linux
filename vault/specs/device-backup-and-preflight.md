---
title: Device Backup and Preflight
date: 2026-12-21
status: ready
tags: [spec, preflight, backup, vayu]
goal: "[[poco-x3-pro-mainline-server]]"
---

## Goal
Verify a rooted Xiaomi Poco X3 Pro (`vayu`) over `adb`/`fastboot`, back up all irreplaceable partitions and Qualcomm firmware blobs needed by mainline Linux, and provide a tested fastboot rollback script before any destructive flashing happens.

## Scope
- In:
  - `scripts/preflight.sh` — verifies host tools (`adb`, `fastboot`, `sha256sum`), confirms connected device codename is `vayu` (aborts otherwise), confirms root (`su`) and unlocked bootloader, and writes a hardware/partition report to `backups/<timestamp>/device-info.txt`.
  - `scripts/backup-device.sh` — dumps critical partitions (`boot`, `dtbo`, `vbmeta`, `vbmeta_system`, `recovery`, `persist`, `modemst1`, `modemst2`, `fsg`, `fsc`) and extracts `/vendor/firmware_mnt/image` + `/vendor/firmware` blobs to `backups/<timestamp>/`, verifying non-zero sizes and generating `SHA256SUMS`.
  - `scripts/restore-boot.sh` — fastboot rollback script that verifies `SHA256SUMS` and flashes backed-up `boot.img`, `dtbo.img`, and `vbmeta.img` (with `--dry-run` support and explicit confirmation prompt).
  - `.gitignore` entries for `backups/` and `firmware/` so device-unique IMEI/EFS/modem dumps are never committed.
  - `.agents/stack.json` configured with lint/test commands for shell scripts.
  - Automated test suite in `tests/test_backup_preflight.sh` using mocked `adb`/`fastboot` stubs on PATH so all scripts and error paths are verified locally on this Oracle Ubuntu server without a physical phone attached.
- Out:
  - Compiling the mainline Linux kernel or `vayu` DTB (`[[mainline-kernel-and-dtb]]`).
  - Building or flashing the Debian rootfs or wiping `userdata` (`[[headless-rootfs-and-flashing]]`).
  - Committing any real partition dumps or binary firmware blobs to git.

## Data changes
- Local-only (gitignored) backup directory structure:
  - `backups/<YYYYMMDD-HHMMSS>/device-info.txt`
  - `backups/<YYYYMMDD-HHMMSS>/partitions/<name>.img`
  - `backups/<YYYYMMDD-HHMMSS>/firmware/`
  - `backups/<YYYYMMDD-HHMMSS>/SHA256SUMS`

## API / UI
CLI scripts (POSIX/Bash, `set -euo pipefail`):
- `scripts/preflight.sh [--out-dir DIR]`
- `scripts/backup-device.sh [--out-dir DIR]`
- `scripts/restore-boot.sh <backup-dir> [--dry-run] [--yes]`

## Acceptance checks
- [ ] `scripts/preflight.sh` aborts with non-zero exit code when the connected device is not `vayu` or lacks root (`su`).
- [ ] `scripts/preflight.sh` succeeds with mocked `vayu` device and writes `device-info.txt` containing codename, bootloader state, RAM, and partition list.
- [ ] `scripts/backup-device.sh` dumps all required partitions, pulls firmware blobs, writes `SHA256SUMS`, and fails if any dumped partition is missing or 0 bytes.
- [ ] `scripts/restore-boot.sh` verifies checksums before flashing, supports `--dry-run`, and aborts if `SHA256SUMS` validation fails.
- [ ] All scripts pass `bash -n` syntax check (and `shellcheck` if installed) and `tests/test_backup_preflight.sh` passes cleanly on this Oracle Ubuntu server.
- [ ] `git status` confirms `backups/` and `firmware/` are ignored by `.gitignore`.

## Files likely involved
- `.gitignore`
- `.agents/stack.json`
- `scripts/preflight.sh`
- `scripts/backup-device.sh`
- `scripts/restore-boot.sh`
- `tests/test_backup_preflight.sh`

## Tasks (orchestrator ticks these off as it goes)
- [x] Configure `.gitignore` and `.agents/stack.json`
- [x] Implement `scripts/preflight.sh`, `scripts/backup-device.sh`, and `scripts/restore-boot.sh`
- [x] Implement mocked test suite `tests/test_backup_preflight.sh` and verify all checks pass
- [x] Review diff minimality and run checks
- [x] Write changelog note in `vault/changelog/`
