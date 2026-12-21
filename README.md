# vayu-linux — Turn Your Poco X3 Pro Into a Mainline Linux 7.0 Server

Run a 24/7 headless **Debian 12 (Bookworm) ARM64** home server on **Mainline Linux 7.0** (`7.0.0-sm8150`) on your **Xiaomi Poco X3 Pro (`vayu`)** — with full 8 GB RAM, 256 GB UFS storage, Wi-Fi, Docker, USB recovery SSH, auto screen-off, and 60%–80% battery UPS protection.

<p align="center">
  <img src="docs/images/vayu-debian-neofetch-closeup.jpg" alt="Poco X3 Pro running Debian 12 Bookworm on Mainline Linux 7.0.0-sm8150" width="32%" />
  <img src="docs/images/vayu-debian-neofetch.jpg" alt="Full device view showing Debian neofetch on Poco X3 Pro" width="32%" />
  <img src="docs/images/vayu-health-console.jpg" alt="Live vayu-health.sh console showing 7.2 GiB RAM, 223 GB UFS, Wi-Fi and USB gadget networking" width="32%" />
</p>

---

## Downloads (Prebuilt — No Compiling Needed!)

Grab the ready-to-flash files from **[Release v0.1.0](https://github.com/richard15au/vayu-linux/releases/tag/v0.1.0)**:

| File | Size | What It Is | Direct Download |
| --- | --- | --- | --- |
| **`rootfs.simg.gz`** | 418 MB | Headless Debian 12 ARM64 server rootfs (unzip to `rootfs.simg`) | [Download `rootfs.simg.gz`](https://github.com/richard15au/vayu-linux/releases/download/v0.1.0/rootfs.simg.gz) |
| **`boot-huaxing.img`** | 20 MB | Mainline Linux 7.0 kernel for **Huaxing** display panel | [Download `boot-huaxing.img`](https://github.com/richard15au/vayu-linux/releases/download/v0.1.0/boot-huaxing.img) |
| **`boot-tianma.img`** | 20 MB | Mainline Linux 7.0 kernel for **Tianma** display panel | [Download `boot-tianma.img`](https://github.com/richard15au/vayu-linux/releases/download/v0.1.0/boot-tianma.img) |
| **`SHA256SUMS`** | <1 KB | Checksums to verify your downloads | [Download `SHA256SUMS`](https://github.com/richard15au/vayu-linux/releases/download/v0.1.0/SHA256SUMS) |

**Tools you need on your PC:**
- **Android Platform Tools (`adb` + `fastboot`)**: [Official Download](https://developer.android.com/tools/releases/platform-tools) *(Windows: `winget install Google.PlatformTools`)*
- **Windows Fastboot Driver** *(Windows only)*: [Official Google USB Driver ZIP](https://dl.google.com/android/repository/latest_usb_driver_windows.zip)

---

## 5-Minute Setup Guide

> **Warning**: Flashing `userdata` erases Android and all data on the phone. Back up anything you care about first! Your Poco X3 Pro must have an **unlocked bootloader**.

### Step 1 — Check Which Panel Your Phone Has (While Still in Android)
Plug your phone into your PC with **USB Debugging** enabled and run:

- **Windows PowerShell**:
  ```powershell
  adb shell "su -c 'cat /proc/cmdline'" | Select-String -Pattern "dsi_display0=[^ ]+" -AllMatches | ForEach-Object { $_.Matches.Value }
  ```
- **Linux / macOS**:
  ```bash
  adb shell "su -c 'cat /proc/cmdline'" | grep -o 'dsi_display0=[^ ]*'
  ```

Look at the output:
- `j20s_42_02_0b` -> download **`boot-huaxing.img`**
- `j20s_36_02_0a` -> download **`boot-tianma.img`**

*(Optional but recommended: back up your Android partitions first with `bash scripts/backup-device.sh` so you can restore Android anytime.)*

---

### Step 2 — Unzip `rootfs.simg.gz`
Extract `rootfs.simg.gz` so you have **`rootfs.simg`** and **`boot-huaxing.img`** (or `boot-tianma.img`) in the same folder:
- **Windows**: Right-click -> Extract with 7-Zip, or in Git Bash: `gunzip rootfs.simg.gz`
- **Linux / macOS**: `gunzip rootfs.simg.gz`

---

### Step 3 — Flash in Fastboot
1. Put your phone in **Fastboot mode**: run `adb reboot bootloader` (or hold **Power + Volume Down** for ~10 seconds until **FASTBOOT** appears).
2. Verify your PC sees it:
   ```bash
   fastboot devices
   ```
   > **Windows tip if `fastboot devices` is blank**: Unzip the Google USB Driver, open **Device Manager** (`devmgmt.msc`) -> **Other devices -> Android -> Update driver -> Browse -> Let me pick -> Android Device -> Android Bootloader Interface**.
3. Flash the kernel and Debian rootfs (replace `huaxing` with `tianma` if you have a Tianma panel):
   ```bash
   fastboot flash boot boot-huaxing.img
   fastboot flash userdata rootfs.simg
   fastboot reboot
   ```
   > **Important**: Do **not** erase `dtbo`, and do **not** use `fastboot boot` (Xiaomi's bootloader blocks temporary `fastboot boot` and requires `dtbo` to exist).

Wait ~30–45 seconds while Debian boots, expands to your full 256 GB UFS storage, and turns off the screen backlight.

---

### Step 4 — Log In Over USB & Connect to Your Wi-Fi
1. Keep the USB cable plugged into your PC — the phone shows up as a **USB RNDIS Ethernet** network device (`VAYU-SERVER`).
   - **Windows**: Open **Device Manager** -> **Other devices -> RNDIS -> Update driver -> Browse -> Let me pick -> Network adapters -> Microsoft -> Remote NDIS Compatible Device**. Then assign `172.16.42.2` / `255.255.255.0` to that adapter in PowerShell (Admin):
     ```powershell
     $nic = Get-NetAdapter | Where-Object InterfaceDescription -match 'Remote NDIS'
     New-NetIPAddress -InterfaceIndex $nic.ifIndex -IPAddress 172.16.42.2 -PrefixLength 24
     ```
   - **Linux**: `sudo ip addr add 172.16.42.2/24 dev usb0 && sudo ip link set usb0 up`
2. SSH into your phone:
   ```bash
   ssh vayu@172.16.42.1
   ```
   - **Default password**: `vayu` (you will be prompted to set your own password immediately, then reconnect once with your new password).
3. Connect to your Wi-Fi (replace `<SSID>` and `<PASSWORD>`):
   ```bash
   sudo nmcli dev wifi connect "<SSID>" password "<PASSWORD>"
   ip -4 -brief addr show
   ```
   Write down the **`wlan0`** IP address (e.g. `192.168.1.50`).

---

### Step 5 — Unplug USB, Sync Clock & Enable Docker!
You can now **unplug USB from your PC** and SSH over Wi-Fi (`ssh vayu@<wlan0-ip>`):

```bash
# 1. Sync clock & install NTP + mDNS (so vayu-server.local works)
sudo date -s "$(curl -sI http://deb.debian.org | grep -i '^date:' | cut -d' ' -f2-)"
sudo apt-get update && sudo apt-get install -y systemd-timesyncd avahi-daemon

# 2. Disable Wi-Fi power-save so SSH & downloads stay fast
sudo iw dev wlan0 set power_save off 2>/dev/null || true

# 3. Install & verify Docker (arm64v8)
sudo systemctl start vayu-docker-init.service
vayu-health.sh
sudo docker run --rm hello-world
```

Plug your Poco X3 Pro into a regular wall charger — `vayu-power-guard.timer` automatically keeps the battery safely between **60% and 80%** and shuts down cleanly at **10%** if the power goes out!

---

## Verified Hardware Status

| Component | Status | Details |
| --- | --- | --- |
| **Kernel** | Working | Mainline `7.0.0-sm8150` (`v7.0.0-sm8150`) + server/Docker Kconfig fragment |
| **CPU & RAM** | Working | 8-core Snapdragon 860, `7.2 GiB` usable RAM, `schedutil` governor |
| **Storage (UFS 3.1)** | Working | Full `223 GiB` auto-expanded on first boot (`HS-G4 Rate A` + NoC interconnects) |
| **Wi-Fi (`wlan0`)** | Working | WCN3990 (`ath10k_snoc` + `qrtr-ns`, `rmtfs`, `tqftpserv` + vendor firmware) |
| **USB Gadget (`usb0`)** | Working | RNDIS Ethernet at `172.16.42.1/24` for recovery SSH |
| **Docker (`arm64v8`)** | Working | `overlay2` + 10 MB log rotation for UFS longevity (`hello-world` verified) |
| **Power / UPS** | Working | `qcom-battery` + `pm8150b-charger`, 60%–80% charge cap + 10% UPS shutdown |
| **Display** | Working | `simplefb` console on boot, LCD backlight auto-off (`vayu-screen-off.service`) |

---

<details>
<summary><strong>Build From Source (Optional — For Developers)</strong></summary>

Best run on a native ARM64 Ubuntu machine (e.g., Oracle Cloud Ampere `aarch64`):

```bash
git clone https://github.com/richard15au/vayu-linux.git
cd vayu-linux

# 1. Build mainline Linux 7.0 SM8150 kernel + vayu DTBs
bash scripts/setup-build-deps.sh
bash scripts/build-kernel.sh

# 2. Build Debian 12 ARM64 rootfs + boot-{tianma,huaxing}.img
bash scripts/setup-rootfs-deps.sh
KDIR="build/kernel/$(ls build/kernel | head -n 1)"
bash scripts/build-rootfs.sh --kernel-dir "$KDIR" --firmware-dir firmware/staged
IMG_DIR="build/images/$(basename "$KDIR")"
bash scripts/build-bootimg.sh --kernel-dir "$KDIR" --initrd "$IMG_DIR/initrd.img"

# 3. Run all 47 automated unit tests
for t in tests/test_*.sh; do bash "$t" || exit 1; done
```

</details>

<details>
<summary><strong>Rolling Back to Android</strong></summary>

If you backed up your phone with `scripts/backup-device.sh`, boot into Fastboot and run:
```bash
bash scripts/restore-boot.sh backups/<YYYYMMDD-HHMMSS>
```

</details>

---

## Credits
- [postmarketOS `qualcomm-sm8150/linux`](https://gitlab.postmarketos.org/soc/qualcomm-sm8150/linux) & `device-xiaomi-vayu` maintainers
- [`firmware-xiaomi-vayu`](https://gitlab.com/alinasrullayev/firmware-xiaomi-vayu)
- [`vayu-debian-mainline-linux`](https://github.com/noobed-max/vayu-debian-mainline-linux)
