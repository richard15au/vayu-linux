# vayu-linux — Mainline Linux 7.0 Headless Debian Server for Poco X3 Pro (`vayu`)

Turn a rooted **Xiaomi Poco X3 Pro (`vayu`, 8 GB RAM / 256 GB UFS, Qualcomm Snapdragon 860 / SM8150)** into a 24/7 headless **Debian Bookworm ARM64** home server running **Mainline Linux 7.0** with Wi-Fi, USB gadget SSH recovery, Docker, and battery-as-UPS protection.

<p align="center">
  <img src="docs/images/vayu-debian-neofetch-closeup.jpg" alt="Poco X3 Pro running Debian 12 Bookworm on Mainline Linux 7.0.0-sm8150" width="32%" />
  <img src="docs/images/vayu-debian-neofetch.jpg" alt="Full device view showing Debian neofetch on Poco X3 Pro" width="32%" />
  <img src="docs/images/vayu-health-console.jpg" alt="Live vayu-health.sh console showing 7.2 GiB RAM, 223 GB UFS, Wi-Fi and USB gadget networking" width="32%" />
</p>

---

## Verified Hardware & Features

Tested on a physical **Xiaomi Poco X3 Pro (`vayu`, 8 GB / 256 GB, Huaxing panel)**:

| Component | Status | Notes |
| --- | --- | --- |
| **Kernel** | Working | Mainline `7.0.0-sm8150` (`v7.0.0-sm8150`) + `vayu-server.fragment` |
| **CPU & RAM** | Working | 8-core Snapdragon 860 (SM8150), `7.2 GiB` usable RAM, `schedutil` governor |
| **UFS 3.1 Storage** | Working | Full `223 GiB` `userdata` partition auto-expanded on first boot (`HS-G4 Rate A` + NoC interconnect votes) |
| **Wi-Fi (`wlan0`)** | Working | Qualcomm WCN3990 (`ath10k_snoc` + `qrtr-ns`, `rmtfs`, `tqftpserv` + vendor firmware) |
| **USB Gadget (`usb0`)** | Working | ConfigFS RNDIS Ethernet at `172.16.42.1/24` for local recovery SSH |
| **Docker (`arm64v8`)** | Working | `overlay2` + 10 MB log rotation for UFS flash longevity, verified with `hello-world` |
| **Power / Battery UPS** | Working | `qcom-battery` & `pm8150b-charger`; 60%–80% charge limit hysteresis + 10% low-battery graceful shutdown (`vayu-power-guard.timer`) |
| **Headless Display** | Working | `simplefb` console on boot (`CONFIG_FB_SIMPLE=y`), LCD backlight auto-turned off by `vayu-screen-off.service` |
| **Security** | Working | Hardened SSH (`PermitRootLogin no`, keepalives, `UseDNS no`) + `ufw` default-deny firewall |

---

## Architecture & Build Pipeline

- **Build Host**: Native ARM64 Ubuntu (e.g., Oracle Cloud Ampere `aarch64` instance — no QEMU or cross-compiler required) or any x86_64 Linux host with `CROSS_COMPILE=aarch64-linux-gnu-`.
- **Flashing Host**: Any Linux, macOS, or Windows PC with `adb` and `fastboot` (Android Platform Tools).
- **Automated Tests**: 47 mocked unit tests across `tests/test_*.sh` covering preflight, backup, kernel config, rootfs/bootimg packaging, networking, power/UPS guard, and containers.

---

## Step-by-Step Installation Guide

> **Warning**: Flashing `userdata` wipes Android and all user data on the phone. Always complete **Step 1 (Backup)** and copy your `backups/` folder somewhere safe before flashing.

### Prerequisites
- Xiaomi Poco X3 Pro (`vayu`) with **unlocked bootloader** and **root access** (`Magisk` / `KernelSU`).
- USB cable and a PC with [Android Platform Tools](https://developer.android.com/tools/releases/platform-tools) (`adb` + `fastboot`).
  - On Windows: `winget install Google.PlatformTools` + Git for Windows (Git Bash).
- An Ubuntu ARM64 build host (recommended) to compile the kernel and bootstrap the Debian ARM64 rootfs.

---

### Step 1 — Back Up Your Phone & Check Display Panel (While Still in Android)

1. Enable **USB Debugging** and grant root (`su`) access to **Shell** (`com.android.shell`) in Magisk/KernelSU (*Settings -> Superuser Access -> Apps and ADB*).
2. Clone this repo on your PC and run the preflight + partition backup script:
   ```bash
   git clone https://github.com/richard15au/vayu-linux.git
   cd vayu-linux
   bash scripts/backup-device.sh
   ```
   *(On Windows PowerShell with Git Bash: `& "C:\Program Files\Git\bin\bash.exe" scripts/backup-device.sh`)*

   This saves `backups/<YYYYMMDD-HHMMSS>/` (gitignored) with `device-info.txt`, 10 critical partition dumps (`boot`, `dtbo`, `vbmeta`, `vbmeta_system`, `recovery`, `persist`, `modemst1`, `modemst2`, `fsg`, `fsc`), Qualcomm firmware blobs, and verified `SHA256SUMS`.
3. Detect your display panel (**Tianma** vs. **Huaxing**) while Android is running:
   ```bash
   adb shell "su -c 'cat /proc/cmdline'" | grep -o 'dsi_display0=[^ ]*'
   ```
   - `j20s_36_02_0a` -> **`tianma`** (`boot-tianma.img`)
   - `j20s_42_02_0b` -> **`huaxing`** (`boot-huaxing.img`)

---

### Step 2 — Build the Mainline Linux 7.0 SM8150 Kernel (On Ubuntu ARM64)

```bash
git clone https://github.com/richard15au/vayu-linux.git
cd vayu-linux

# 1. Install kernel build dependencies
bash scripts/setup-build-deps.sh

# 2. Clone v7.0.0-sm8150, merge sm8150-base.config + vayu-server.fragment, and build
bash scripts/build-kernel.sh
```

This stages `Image.gz`, `sm8150-xiaomi-vayu-{tianma,huaxing}.dtb`, `modules.tar.gz`, `config`, `build-info.txt`, and verified `SHA256SUMS` into `build/kernel/7.0.0-sm8150-<commit>/`.

---

### Step 3 — Stage Qualcomm Firmware & Build Headless Debian Rootfs + `boot.img`

1. Install rootfs & `boot.img` dependencies:
   ```bash
   bash scripts/setup-rootfs-deps.sh
   ```
2. Stage the `vayu` Qualcomm firmware blobs into `firmware/staged/` (gitignored):
   - `/lib/firmware/ath10k/WCN3990/hw1.0/{board-2.bin,firmware-5.bin,wlanmdsp.mbn}`
   - `/lib/firmware/qcom/sm8150/Xiaomi/vayu/{a640_zap.mbn,adsp*,cdsp*,modem*,wlanmdsp.mbn}`
3. Build the headless Debian Bookworm ARM64 rootfs (`rootfs.simg` + lean 4 MB `initrd.img`) with your Wi-Fi credentials baked in (never committed to git):
   ```bash
   KDIR="build/kernel/$(ls build/kernel | head -n 1)"
   read -r -p "Wi-Fi SSID: " SSID
   read -r -s -p "Wi-Fi Password: " PSK; echo
   printf '%s' "$PSK" > /tmp/wifi.psk && chmod 600 /tmp/wifi.psk

   bash scripts/build-rootfs.sh \
     --kernel-dir "$KDIR" \
     --firmware-dir firmware/staged \
     --wifi-ssid "$SSID" \
     --wifi-psk-file /tmp/wifi.psk

   rm -f /tmp/wifi.psk
   ```
4. Package `boot-tianma.img` and `boot-huaxing.img` (automatically patches the DTB with Qualcomm ABL `/__symbols__` DTBO sinks, UFS interconnect votes + `HS-G4 Rate A`, PON reboot modes, and `--header_version 0`):
   ```bash
   IMG_DIR="build/images/$(basename "$KDIR")"
   bash scripts/build-bootimg.sh --kernel-dir "$KDIR" --initrd "$IMG_DIR/initrd.img"
   ```

---

### Step 4 — Flash Your Poco X3 Pro via Fastboot

1. Copy `build/images/<release>/*` to your flashing PC.
2. Boot the phone into **Fastboot mode** (`adb reboot bootloader`, or hold **Power + Volume Down** for ~10 seconds).
   - **Windows Fastboot driver tip**: If `fastboot devices` is blank, install the official [Google USB Driver](https://dl.google.com/android/repository/latest_usb_driver_windows.zip), open **Device Manager** (`devmgmt.msc`) -> **Other devices -> Android -> Update driver -> Browse -> Let me pick -> Android Device -> Android Bootloader Interface**.
3. Verify checksums and flash (`--panel huaxing` or `--panel tianma`):
   - **Linux / macOS**:
     ```bash
     bash scripts/flash-linux.sh build/images/<release> --panel huaxing --reboot
     ```
   - **Windows PowerShell**:
     ```powershell
     fastboot flash boot build\images\<release>\boot-huaxing.img
     fastboot flash userdata build\images\<release>\rootfs.simg
     fastboot reboot
     ```
   > **Note**: Do **not** erase `dtbo` — Qualcomm's SM8150 bootloader requires the `dtbo` partition to exist, and our `build-bootimg.sh` adds the `/__symbols__` sinks so ABL applies it harmlessly. Also, Xiaomi's bootloader blocks temporary `fastboot boot`; always use `fastboot flash boot`.

---

### Step 5 — First Boot, SSH, Wi-Fi & Docker

1. Wait ~30–45 seconds after reboot while Debian expands the `ext4` rootfs to the full 256 GB UFS partition, starts `qrtr-ns`/`rmtfs`/`tqftpserv`, joins Wi-Fi, and turns off the LCD backlight.
2. **Connect over Wi-Fi**:
   ```bash
   ssh vayu@<phone-ip>
   ```
   - Initial login: user **`vayu`**, password **`vayu`** (you will be prompted to set a new password on first login).
3. **USB Recovery Fallback (`172.16.42.1`)**:
   - Plugging the phone into your PC exposes a **USB RNDIS Ethernet** device (`VAYU-SERVER`).
   - On Windows, bind **Microsoft -> Remote NDIS Compatible Device** in Device Manager, assign `172.16.42.2/24` to that adapter, and run `ssh vayu@172.16.42.1`.
4. **Post-boot server setup**:
   ```bash
   # Sync clock (in case RTC started at epoch) and install NTP + mDNS
   sudo date -s "$(curl -sI http://deb.debian.org | grep -i '^date:' | cut -d' ' -f2-)"
   sudo apt-get update && sudo apt-get install -y systemd-timesyncd avahi-daemon

   # Disable Wi-Fi power-save for snappy SSH/network latency
   sudo nmcli con mod vayu-wifi 802-11-wireless.powersave 2
   sudo iw dev wlan0 set power_save off 2>/dev/null || true

   # Start first-boot Docker setup and check server health
   sudo systemctl start vayu-docker-init.service
   vayu-health.sh
   sudo docker run --rm hello-world
   ```

---

## Rolling Back to Android

If you ever want to restore your stock Android boot partitions from Fastboot:
```bash
bash scripts/restore-boot.sh backups/<YYYYMMDD-HHMMSS>
```

---

## Repository Structure & Tests

```text
config/
  dtb/dtbo-labels.txt               # 127 Android dtbo labels for Qualcomm ABL /__symbols__ sinks
  kernel/sm8150-base.config         # Battle-tested SM8150 kernel base config
  kernel/vayu-server.fragment       # Docker/cgroups, USB RNDIS gadget, UFS, Wi-Fi, PMIC, pstore
overlay/
  networking/                       # USB gadget Ethernet (usb0) + SSH hardening
  power/                            # 60%-80% battery charge limit + 10% UPS auto-shutdown timer
  containers/                       # Docker daemon.json (overlay2 + log rotation) + vayu-health.sh
scripts/
  preflight.sh                      # Verify vayu codename, root, bootloader, partition layout
  backup-device.sh                  # Dump 10 critical partitions + firmware + SHA256SUMS
  restore-boot.sh                   # Checksum-verified fastboot rollback
  setup-build-deps.sh               # Install ARM64 kernel build deps
  build-kernel.sh                   # Build SM8150 mainline kernel + vayu DTBs + modules
  setup-rootfs-deps.sh              # Install debootstrap, mkbootimg, img2simg
  build-rootfs.sh                   # Build headless Debian Bookworm ARM64 rootfs + initrd.img
  build-bootimg.sh                  # Patch vayu DTB + package boot-{tianma,huaxing}.img
  configure-network.sh              # Apply USB gadget, Wi-Fi, SSH hardening, ufw overlay
  configure-power.sh                # Apply battery charge-limit & UPS guard overlay
  configure-containers.sh           # Apply Docker daemon & health CLI overlay
  flash-linux.sh                    # Checksum-verified fastboot flasher
tests/                              # 47 automated mocked tests (run without a phone attached)
vault/                              # Project goal, specs, and dated changelogs
```

Run all automated checks locally:
```bash
bash -n scripts/*.sh tests/*.sh overlay/*/*/*/*/*.sh
for t in tests/test_*.sh; do bash "$t" || exit 1; done
```

---

## Credits
- [postmarketOS `qualcomm-sm8150/linux`](https://gitlab.postmarketos.org/soc/qualcomm-sm8150/linux) & `device-xiaomi-vayu` maintainers for the SM8150 mainline kernel tree and device trees.
- [`firmware-xiaomi-vayu`](https://gitlab.com/alinasrullayev/firmware-xiaomi-vayu) for the pre-squashed `vayu` Qualcomm firmware layout.
- [`vayu-debian-mainline-linux`](https://github.com/noobed-max/vayu-debian-mainline-linux) for the `vayu` ABL DTBO sink, UFS Rate A, and `MODULES=list` hardware notes.
