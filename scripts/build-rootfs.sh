#!/usr/bin/env bash
# Build a headless Debian ARM64 rootfs (initrd.img + Android sparse rootfs.simg) for the vayu device.
set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
REPO_ROOT=$(cd "$SCRIPT_DIR/.." && pwd)

MIRROR="http://deb.debian.org/debian"
BASE_INCLUDES=(systemd systemd-sysv ca-certificates)
EXTRA_PACKAGES=(
  openssh-server sudo curl iproute2 iputils-ping network-manager
  wpasupplicant initramfs-tools e2fsprogs kmod udev parted zstd ufw
  rmtfs tqftpserv qrtr-tools wireless-regdb iw
)
INITIAL_PASSWORD="vayu"

KERNEL_DIR=""
OUT_DIR=""
SUITE="bookworm"
TARGET_HOSTNAME="vayu-server"
ADMIN_USER="vayu"
SSH_KEY=""
USB_IP="172.16.42.1/24"
WIFI_SSID=""
WIFI_PSK_FILE=""
FIRMWARE_DIR=""
IMAGE_SIZE_MB=2048
DRY_RUN=0

usage() {
  cat <<'USAGE'
Usage: scripts/build-rootfs.sh --kernel-dir DIR [--out-dir DIR] [--suite NAME]
                               [--hostname NAME] [--user NAME] [--ssh-key FILE]
                               [--usb-ip CIDR] [--wifi-ssid SSID] [--wifi-psk-file FILE]
                               [--firmware-dir DIR] [--image-size-mb N] [--dry-run]

Bootstraps a headless Debian ARM64 rootfs with debootstrap, installs the staged
kernel modules, creates the admin user, enables ssh and NetworkManager, grows
the root filesystem on first boot, then writes <out-dir>/initrd.img and
<out-dir>/rootfs.simg.

  --kernel-dir DIR     staged kernel directory from scripts/build-kernel.sh
  --out-dir DIR        image output directory (default: build/images/<kernelrelease>)
  --suite NAME         Debian suite to bootstrap (default: bookworm)
  --hostname NAME      target hostname (default: vayu-server)
  --user NAME          admin user to create (default: vayu)
  --ssh-key FILE       public key for the admin user (default: password 'vayu', expired)
  --usb-ip CIDR        IPv4/CIDR for the USB gadget interface (default: 172.16.42.1/24)
  --wifi-ssid SSID     create a NetworkManager Wi-Fi profile for SSID
  --wifi-psk-file FILE read the Wi-Fi passphrase from FILE (required with --wifi-ssid)
  --firmware-dir DIR   extra firmware blobs to copy into /lib/firmware
  --image-size-mb N    size of the raw ext4 image in MiB (default: 2048)
  --dry-run            print the resolved settings and planned commands, then exit
  -h, --help           show this help
USAGE
}

die() { echo "build-rootfs: $*" >&2; exit 1; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    --kernel-dir)
      [[ $# -ge 2 && -n "$2" ]] || die "--kernel-dir requires a directory"
      KERNEL_DIR="$2"
      shift 2
      ;;
    --out-dir)
      [[ $# -ge 2 && -n "$2" ]] || die "--out-dir requires a directory"
      OUT_DIR="$2"
      shift 2
      ;;
    --suite)
      [[ $# -ge 2 && -n "$2" ]] || die "--suite requires a name"
      SUITE="$2"
      shift 2
      ;;
    --hostname)
      [[ $# -ge 2 && -n "$2" ]] || die "--hostname requires a name"
      TARGET_HOSTNAME="$2"
      shift 2
      ;;
    --user)
      [[ $# -ge 2 && -n "$2" ]] || die "--user requires a name"
      ADMIN_USER="$2"
      shift 2
      ;;
    --ssh-key)
      [[ $# -ge 2 && -n "$2" ]] || die "--ssh-key requires a file"
      SSH_KEY="$2"
      shift 2
      ;;
    --usb-ip)
      [[ $# -ge 2 && -n "$2" ]] || die "--usb-ip requires an IPv4 CIDR"
      USB_IP="$2"
      shift 2
      ;;
    --wifi-ssid)
      [[ $# -ge 2 && -n "$2" ]] || die "--wifi-ssid requires an SSID"
      WIFI_SSID="$2"
      shift 2
      ;;
    --wifi-psk-file)
      [[ $# -ge 2 && -n "$2" ]] || die "--wifi-psk-file requires a file"
      WIFI_PSK_FILE="$2"
      shift 2
      ;;
    --firmware-dir)
      [[ $# -ge 2 && -n "$2" ]] || die "--firmware-dir requires a directory"
      FIRMWARE_DIR="$2"
      shift 2
      ;;
    --image-size-mb)
      [[ $# -ge 2 && -n "$2" ]] || die "--image-size-mb requires a number"
      IMAGE_SIZE_MB="$2"
      shift 2
      ;;
    --dry-run) DRY_RUN=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) die "unknown argument: $1" ;;
  esac
done

[[ -n "$KERNEL_DIR" ]] || die "--kernel-dir is required"
[[ -d "$KERNEL_DIR" ]] || die "kernel directory not found: $KERNEL_DIR"
[[ -s "$KERNEL_DIR/modules.tar.gz" ]] || die "missing or empty kernel modules: $KERNEL_DIR/modules.tar.gz"
[[ -f "$KERNEL_DIR/build-info.txt" ]] || die "missing kernel build info: $KERNEL_DIR/build-info.txt"

[[ "$IMAGE_SIZE_MB" =~ ^[1-9][0-9]*$ ]] || die "--image-size-mb must be a positive integer, got: $IMAGE_SIZE_MB"
[[ "$ADMIN_USER" =~ ^[a-z_][a-z0-9_-]*$ ]] || die "invalid --user name: $ADMIN_USER"
[[ "$TARGET_HOSTNAME" =~ ^[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?$ ]] || die "invalid --hostname: $TARGET_HOSTNAME"
[[ "$SUITE" =~ ^[A-Za-z0-9._-]+$ ]] || die "invalid --suite: $SUITE"
if [[ -n "$SSH_KEY" ]]; then
  [[ -s "$SSH_KEY" ]] || die "ssh key not found or empty: $SSH_KEY"
fi
[[ "$USB_IP" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+/[0-9]+$ ]] \
  || die "--usb-ip must look like an IPv4 CIDR (e.g. 172.16.42.1/24), got: $USB_IP"
[[ "$WIFI_SSID" != *[[:cntrl:]]* ]] || die "--wifi-ssid must not contain control characters"
if [[ -n "$WIFI_PSK_FILE" ]]; then
  [[ -s "$WIFI_PSK_FILE" ]] || die "wifi psk file not found or empty: $WIFI_PSK_FILE"
fi
if [[ -n "$WIFI_SSID" && -z "$WIFI_PSK_FILE" ]]; then
  die "--wifi-ssid requires --wifi-psk-file (secrets are never taken from the environment here)"
fi
if [[ -n "$WIFI_PSK_FILE" && -z "$WIFI_SSID" ]]; then
  die "--wifi-psk-file requires --wifi-ssid"
fi
if [[ -n "$FIRMWARE_DIR" ]]; then
  [[ -d "$FIRMWARE_DIR" ]] || die "firmware directory not found: $FIRMWARE_DIR"
fi

KREL=$(sed -n 's/^kernelrelease:[[:space:]]*//p' "$KERNEL_DIR/build-info.txt" | head -n 1 || true)
[[ -n "$KREL" ]] || KREL=$(basename "$KERNEL_DIR")
[[ "$KREL" =~ ^[A-Za-z0-9._+-]+$ ]] || die "unexpected kernelrelease value: '$KREL'"

OUT_DIR="${OUT_DIR:-$REPO_ROOT/build/images/$KREL}"
[[ "$OUT_DIR" != "/" ]] || die "refusing to use / as --out-dir"
ROOTFS_DIR="$OUT_DIR/rootfs"
INCLUDE_CSV=$(IFS=,; echo "${BASE_INCLUDES[*]}")

NETWORK_ARGS=(--usb-ip "$USB_IP")
if [[ -n "$WIFI_SSID" ]]; then
  NETWORK_ARGS+=(--wifi-ssid "$WIFI_SSID" --wifi-psk-file "$WIFI_PSK_FILE")
fi
if [[ -n "$SSH_KEY" ]]; then
  NETWORK_ARGS+=(--disable-password-auth)
fi

if [[ "$DRY_RUN" -eq 1 ]]; then
  echo "build-rootfs: dry run, nothing will be bootstrapped"
  printf '  suite:         %s\n' "$SUITE"
  printf '  hostname:      %s\n' "$TARGET_HOSTNAME"
  printf '  user:          %s\n' "$ADMIN_USER"
  printf '  kernel-dir:    %s\n' "$KERNEL_DIR"
  printf '  kernelrelease: %s\n' "$KREL"
  printf '  out-dir:       %s\n' "$OUT_DIR"
  printf '  image-size-mb: %s\n' "$IMAGE_SIZE_MB"
  printf '  firmware-dir:  %s\n' "${FIRMWARE_DIR:-<none>}"
  printf '  ssh-key:       %s\n' "${SSH_KEY:-<none>}"
  printf '  usb-ip:        %s\n' "$USB_IP"
  printf '  wifi-ssid:     %s\n' "${WIFI_SSID:-<none>}"
  printf '  mirror:        %s\n' "$MIRROR"
  echo "planned commands:"
  printf '  sudo debootstrap --arch=arm64 --include=%s %s %s %s\n' \
    "$INCLUDE_CSV" "$SUITE" "$ROOTFS_DIR" "$MIRROR"
  printf '  write /etc/hostname (%s), /etc/hosts and /etc/fstab (LABEL=vayu-root)\n' "$TARGET_HOSTNAME"
  printf '  sudo mount --bind /{dev,dev/pts,proc,sys} %s/<dir>\n' "$ROOTFS_DIR"
  printf '  sudo chroot %s apt-get update && apt-get install -y --no-install-recommends %s\n' \
    "$ROOTFS_DIR" "${EXTRA_PACKAGES[*]}"
  printf '  sudo tar -C %s -xzf %s/modules.tar.gz\n' "$ROOTFS_DIR" "$KERNEL_DIR"
  printf '  sudo chroot %s depmod -a %s\n' "$ROOTFS_DIR" "$KREL"
  if [[ -n "$FIRMWARE_DIR" ]]; then
    printf '  sudo cp -a %s/. %s/lib/firmware/\n' "$FIRMWARE_DIR" "$ROOTFS_DIR"
  else
    printf '  # no --firmware-dir given, skipping firmware injection\n'
  fi
  printf '  sudo chroot %s useradd -m -s /bin/bash -G sudo %s\n' "$ROOTFS_DIR" "$ADMIN_USER"
  printf '  write /etc/sudoers.d/90-vayu-admin (NOPASSWD: ALL)\n'
  if [[ -n "$SSH_KEY" ]]; then
    printf '  install %s as /home/%s/.ssh/authorized_keys (0700/0600) and lock the password\n' \
      "$SSH_KEY" "$ADMIN_USER"
  else
    printf '  set initial password for %s and expire it with chage -d 0\n' "$ADMIN_USER"
  fi
  printf '  write /etc/systemd/system/vayu-resize-root.service\n'
  printf '  sudo chroot %s systemctl enable ssh NetworkManager vayu-resize-root.service\n' "$ROOTFS_DIR"
  printf '  sudo bash %s/configure-network.sh --rootfs %s %s\n' \
    "$SCRIPT_DIR" "$ROOTFS_DIR" "${NETWORK_ARGS[*]}"
  printf '  sudo chroot %s update-initramfs -c -k %s\n' "$ROOTFS_DIR" "$KREL"
  printf '  copy %s/boot/initrd.img-%s to %s/initrd.img\n' "$ROOTFS_DIR" "$KREL" "$OUT_DIR"
  printf '  sudo truncate -s %sM <work>/rootfs.raw\n' "$IMAGE_SIZE_MB"
  printf '  sudo mkfs.ext4 -b 4096 -L vayu-root -d %s <work>/rootfs.raw\n' "$ROOTFS_DIR"
  printf '  sudo img2simg <work>/rootfs.raw %s/rootfs.simg\n' "$OUT_DIR"
  exit 0
fi

for tool in sudo debootstrap mkfs.ext4 img2simg tar sha256sum; do
  command -v "$tool" >/dev/null 2>&1 || die "required command not found: $tool"
done

mkdir -p "$OUT_DIR"
OUT_DIR=$(cd "$OUT_DIR" && pwd)
ROOTFS_DIR="$OUT_DIR/rootfs"
WORK_DIR=$(mktemp -d "$OUT_DIR/.work.XXXXXX")

MOUNTS=()
cleanup() {
  local i
  for (( i = ${#MOUNTS[@]} - 1; i >= 0; i-- )); do
    sudo umount "${MOUNTS[$i]}" 2>/dev/null || true
  done
  sudo rm -rf "$WORK_DIR" "$ROOTFS_DIR"
}
trap cleanup EXIT

chroot_run() { sudo chroot "$ROOTFS_DIR" env PATH=/usr/sbin:/usr/bin:/sbin:/bin "$@"; }

echo "build-rootfs: bootstrapping Debian $SUITE (arm64) into $ROOTFS_DIR"
sudo debootstrap --arch=arm64 --include="$INCLUDE_CSV" "$SUITE" "$ROOTFS_DIR" "$MIRROR"

printf '%s\n' "$TARGET_HOSTNAME" | sudo tee "$ROOTFS_DIR/etc/hostname" >/dev/null
sudo tee "$ROOTFS_DIR/etc/hosts" >/dev/null <<EOF
127.0.0.1	localhost
127.0.1.1	$TARGET_HOSTNAME

::1		localhost ip6-localhost ip6-loopback
EOF
sudo tee "$ROOTFS_DIR/etc/fstab" >/dev/null <<'EOF'
LABEL=vayu-root / ext4 defaults,noatime 0 1
EOF

sudo mkdir -p "$ROOTFS_DIR/dev/pts" "$ROOTFS_DIR/proc" "$ROOTFS_DIR/sys"
for dir in dev dev/pts proc sys; do
  sudo mount --bind "/$dir" "$ROOTFS_DIR/$dir"
  MOUNTS+=("$ROOTFS_DIR/$dir")
done

echo "build-rootfs: installing headless server packages"
sudo cp /etc/resolv.conf "$ROOTFS_DIR/etc/resolv.conf"
sudo chroot "$ROOTFS_DIR" env DEBIAN_FRONTEND=noninteractive apt-get update
sudo chroot "$ROOTFS_DIR" env DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends "${EXTRA_PACKAGES[@]}"
sudo chroot "$ROOTFS_DIR" apt-get clean

echo "build-rootfs: installing kernel modules for $KREL"
sudo tar --keep-directory-symlink -C "$ROOTFS_DIR" -xzf "$KERNEL_DIR/modules.tar.gz"
if [[ -f "$KERNEL_DIR/config" ]]; then
  sudo cp "$KERNEL_DIR/config" "$ROOTFS_DIR/boot/config-$KREL"
fi
chroot_run depmod -a "$KREL"

if [[ -n "$FIRMWARE_DIR" ]]; then
  echo "build-rootfs: injecting firmware from $FIRMWARE_DIR"
  sudo cp -a "$FIRMWARE_DIR/." "$ROOTFS_DIR/lib/firmware/"
fi

echo "build-rootfs: creating admin user $ADMIN_USER"
chroot_run useradd -m -s /bin/bash -G sudo "$ADMIN_USER"
printf '%s ALL=(ALL) NOPASSWD:ALL\n' "$ADMIN_USER" \
  | sudo tee "$ROOTFS_DIR/etc/sudoers.d/90-vayu-admin" >/dev/null
sudo chmod 0440 "$ROOTFS_DIR/etc/sudoers.d/90-vayu-admin"

if [[ -n "$SSH_KEY" ]]; then
  chroot_run install -d -m 0700 -o "$ADMIN_USER" -g "$ADMIN_USER" "/home/$ADMIN_USER/.ssh"
  sudo cp "$SSH_KEY" "$ROOTFS_DIR/home/$ADMIN_USER/.ssh/authorized_keys"
  chroot_run chown "$ADMIN_USER:$ADMIN_USER" "/home/$ADMIN_USER/.ssh/authorized_keys"
  chroot_run chmod 0600 "/home/$ADMIN_USER/.ssh/authorized_keys"
  chroot_run passwd -l "$ADMIN_USER"
else
  printf '%s:%s\n' "$ADMIN_USER" "$INITIAL_PASSWORD" | chroot_run chpasswd
  chroot_run chage -d 0 "$ADMIN_USER"
fi

sudo tee "$ROOTFS_DIR/etc/systemd/system/vayu-resize-root.service" >/dev/null <<'EOF'
[Unit]
Description=Grow the root filesystem to fill its partition on first boot
ConditionPathExists=!/etc/vayu-root-resized
After=local-fs.target
DefaultDependencies=no

[Service]
Type=oneshot
ExecStart=/bin/sh -c 'resize2fs $(findmnt -n -o SOURCE /) && touch /etc/vayu-root-resized'

[Install]
WantedBy=multi-user.target
EOF

sudo tee "$ROOTFS_DIR/etc/systemd/system/vayu-screen-off.service" >/dev/null <<'EOF'
[Unit]
Description=Turn off Poco X3 Pro LCD backlight for headless server mode
After=multi-user.target

[Service]
Type=oneshot
ExecStart=/bin/sh -c 'for b in /sys/class/backlight/*/brightness; do [ -w "$b" ] && echo 0 > "$b"; done'

[Install]
WantedBy=multi-user.target
EOF

chroot_run systemctl enable ssh NetworkManager vayu-resize-root.service vayu-screen-off.service qrtr-ns rmtfs tqftpserv

echo "build-rootfs: configuring networking, SSH hardening and firewall"
sudo bash "$SCRIPT_DIR/configure-network.sh" --rootfs "$ROOTFS_DIR" "${NETWORK_ARGS[@]}"

echo "build-rootfs: configuring battery charge limit and UPS power guard"
sudo bash "$SCRIPT_DIR/configure-power.sh" --rootfs "$ROOTFS_DIR"

echo "build-rootfs: configuring Docker runtime and health CLI"
sudo bash "$SCRIPT_DIR/configure-containers.sh" --rootfs "$ROOTFS_DIR" --user "$ADMIN_USER"

echo "build-rootfs: generating initramfs for $KREL"
sudo mkdir -p "$ROOTFS_DIR/etc/initramfs-tools/conf.d"
sudo tee "$ROOTFS_DIR/etc/initramfs-tools/conf.d/vayu.conf" >/dev/null <<'EOF'
# UFS, ext4 and USB/PHY drivers are built into the sm8150 kernel; keep initrd lean for ABL.
MODULES=list
COMPRESS=zstd
EOF
chroot_run update-initramfs -c -k "$KREL"
INITRD_SRC="$ROOTFS_DIR/boot/initrd.img-$KREL"
[[ -s "$INITRD_SRC" ]] || die "update-initramfs did not create $INITRD_SRC"
sudo cp "$INITRD_SRC" "$OUT_DIR/initrd.img"
sudo chown "$(id -un):$(id -gn)" "$OUT_DIR/initrd.img"

# Unmount virtual filesystems before packing the rootfs directory into ext4.
for (( i = ${#MOUNTS[@]} - 1; i >= 0; i-- )); do
  sudo umount "${MOUNTS[$i]}"
done
MOUNTS=()

echo "build-rootfs: writing a ${IMAGE_SIZE_MB}M ext4 rootfs image"
RAW_IMG="$WORK_DIR/rootfs.raw"
sudo truncate -s "${IMAGE_SIZE_MB}M" "$RAW_IMG"
sudo mkfs.ext4 -F -b 4096 -L vayu-root -d "$ROOTFS_DIR" "$RAW_IMG"
sudo img2simg "$RAW_IMG" "$OUT_DIR/rootfs.simg"
sudo chown "$(id -un):$(id -gn)" "$OUT_DIR/rootfs.simg"
[[ -s "$OUT_DIR/rootfs.simg" ]] || die "img2simg produced no output: $OUT_DIR/rootfs.simg"

echo "build-rootfs: wrote $OUT_DIR/initrd.img and $OUT_DIR/rootfs.simg"
