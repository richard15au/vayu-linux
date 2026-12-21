---
title: Power Management, Battery Charge Limit, and UPS Shutdown
date: 2026-12-21
tags: [changelog, power, battery, ups, vayu]
spec: "[[power-management-and-ups]]"
---

## What changed
- Added `overlay/power/usr/local/sbin/vayu-power-guard.sh` enforcing 60%–80% battery charge-limit hysteresis (`input_suspend`/`charging_enabled`) and 10% low-battery graceful UPS shutdown when discharging.
- Added systemd unit and 60-second timer (`vayu-power-guard.service` and `vayu-power-guard.timer`).
- Added `scripts/configure-power.sh` with threshold validation and integrated it into `scripts/build-rootfs.sh`.
- Added `tests/test_power_ups.sh` (6 mocked test cases covering charge stop/start, UPS shutdown, charging guard, and threshold validation).

## Why
Implements [[power-management-and-ups]] for [[poco-x3-pro-mainline-server]] to prevent battery swelling during 24/7 plugged-in server operation and shut down cleanly on power outages.

## Files
- `overlay/power/usr/local/sbin/vayu-power-guard.sh`
- `overlay/power/etc/systemd/system/vayu-power-guard.service`
- `overlay/power/etc/systemd/system/vayu-power-guard.timer`
- `scripts/configure-power.sh`
- `scripts/build-rootfs.sh`
- `tests/test_power_ups.sh`
- `vault/specs/power-management-and-ups.md`
- `vault/changelog/2026-12-21-power-management-and-ups.md`
