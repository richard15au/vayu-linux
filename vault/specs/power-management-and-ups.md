---
title: Power Management, Battery Charge Limit, and UPS Shutdown
date: 2026-12-21
status: ready
tags: [spec, power, battery, ups, thermal, vayu]
goal: "[[poco-x3-pro-mainline-server]]"
---

## Goal
Protect the Poco X3 Pro (`vayu`) battery during 24/7 plugged-in server operation by enforcing a configurable charge cap (default 60%–80% hysteresis), gracefully shutting down on critically low battery during power outages (UPS mode), and capping CPU/thermal behavior cleanly.

## Scope
- In:
  - `overlay/power/usr/local/sbin/vayu-power-guard.sh` — Reads `/sys/class/power_supply/*` (configurable `POWER_SUPPLY_DIR` for testing!), enforces charge-limit hysteresis (`CHARGE_STOP_PCT=80`, `CHARGE_START_PCT=60` via `input_suspend` or `charging_enabled` when present), logs battery status, and triggers graceful shutdown (`SHUTDOWN_CMD`, default `systemctl poweroff`) when discharging and capacity <= `UPS_SHUTDOWN_PCT` (default `10`). Supports `--once` for systemd timer and testing.
  - `overlay/power/etc/systemd/system/vayu-power-guard.service` & `vayu-power-guard.timer` — Runs `vayu-power-guard.sh --once` every 60 seconds (`WantedBy=timers.target`).
  - `scripts/configure-power.sh` — Installs `vayu-power-guard.sh`, `.service`, `.timer` (enabled in `timers.target.wants`), and `/etc/default/vayu-power-guard` with configurable `--charge-stop`, `--charge-start`, `--ups-shutdown` into `--rootfs DIR`. Supports `--dry-run`.
  - `tests/test_power_ups.sh` — Automated tests using a fake `POWER_SUPPLY_DIR` verifying:
    - Stops charging when capacity >= `CHARGE_STOP_PCT` (`input_suspend=1`)
    - Resumes charging when capacity <= `CHARGE_START_PCT` (`input_suspend=0`)
    - Triggers `SHUTDOWN_CMD` when `status=Discharging` and capacity <= `UPS_SHUTDOWN_PCT`
    - Does NOT shut down when `status=Charging` even at low capacity
    - `configure-power.sh` installs files, systemd timer symlink, and rejects invalid threshold ranges (`start >= stop` or `ups >= start`).
- Out:
  - Hardware bootloader auto-boot fuse changes (documented as a fastboot `off-mode-charge` note).
  - Container runtime (`[[container-runtime-and-services]]`).

## Data changes
- Files installed inside the target rootfs:
  - `/usr/local/sbin/vayu-power-guard.sh` (`0755`)
  - `/etc/default/vayu-power-guard` (`0644`)
  - `/etc/systemd/system/vayu-power-guard.service` (`0644`)
  - `/etc/systemd/system/vayu-power-guard.timer` (`0644`, enabled in `timers.target.wants`)

## API / UI
- `scripts/configure-power.sh --rootfs DIR [--charge-stop 80] [--charge-start 60] [--ups-shutdown 10] [--dry-run]`
- `vayu-power-guard.sh [--once]`

## Acceptance checks
- [ ] `vayu-power-guard.sh --once` passes all charge-stop, charge-resume, and UPS-shutdown tests against a mocked `/sys/class/power_supply` directory.
- [ ] `scripts/configure-power.sh` installs all files and timer symlink into a temp rootfs and validates threshold ordering (`ups < start < stop`).
- [ ] `bash -n` and `tests/test_power_ups.sh` pass cleanly.

## Files likely involved
- `overlay/power/usr/local/sbin/vayu-power-guard.sh`
- `overlay/power/etc/systemd/system/vayu-power-guard.service`
- `overlay/power/etc/systemd/system/vayu-power-guard.timer`
- `scripts/configure-power.sh`
- `tests/test_power_ups.sh`

## Tasks (orchestrator ticks these off as it goes)
- [x] Implement power-guard script, systemd service/timer, and `configure-power.sh`
- [x] Implement `tests/test_power_ups.sh` and verify all checks pass
- [x] Integrate `configure-power.sh` into `build-rootfs.sh`
- [x] Write changelog note, commit, open PR, and auto-merge
