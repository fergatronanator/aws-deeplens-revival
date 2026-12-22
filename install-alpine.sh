#!/usr/bin/env bash
set -euo pipefail

# AWS DeepLens Zero-Hardware Alpine Linux Revival Installer
# Runs on stock DeepLens Ubuntu 16.04; installs reversible pivot_root to LABEL=DEEPLENS_OS.

ALPINE_BRANCH="v3.25"
ALPINE_VERSION="3.25.1"
ALPINE_URL="https://dl-cdn.alpinelinux.org/alpine/${ALPINE_BRANCH}/releases/x86_64/alpine-minirootfs-${ALPINE_VERSION}-x86_64.tar.gz"
TARGET_DEV=""
ROOT_PASSWORD=""
SSH_PUBKEY=""
HOSTNAME_NEW="deeplens-alpine"

usage() {
  cat <<EOF
Usage: sudo bash $0 --device /dev/mmcblk2 [--password PASS] [--ssh-key "ssh-ed25519 ..."] [--hostname deeplens-alpine]

Options:
  --device DEV       Target microSD or USB block device (e.g. /dev/mmcblk2 or /dev/sda). NEVER /dev/mmcblk0.
  --password PASS    Root password for Alpine (optional if --ssh-key is provided).
  --ssh-key KEY      SSH public key string for /root/.ssh/authorized_keys (optional).
  --hostname NAME    Hostname for Alpine (default: deeplens-alpine).
EOF
  exit 1
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --device) TARGET_DEV="$2"; shift 2 ;;
    --password) ROOT_PASSWORD="$2"; shift 2 ;;
    --ssh-key) SSH_PUBKEY="$2"; shift 2 ;;
    --hostname) HOSTNAME_NEW="$2"; shift 2 ;;
    -h|--help) usage ;;
    *) echo "Unknown arg: $1"; usage ;;
  esac
done

[[ "$(id -u)" -eq 0 ]] || { echo "Run as root (sudo)."; exit 1; }
[[ -n "$TARGET_DEV" ]] || { echo "Missing --device."; usage; }
[[ -b "$TARGET_DEV" ]] || { echo "Not a block device: $TARGET_DEV"; exit 1; }

if [[ "$TARGET_DEV" == "/dev/mmcblk0"* ]]; then
  echo "REFUSING to wipe internal eMMC ($TARGET_DEV)!"
  exit 1
fi

if [[ -z "$ROOT_PASSWORD" && -z "$SSH_PUBKEY" ]]; then
  read -rsp "Enter root password for Alpine Linux: " ROOT_PASSWORD
  echo
  [[ -n "$ROOT_PASSWORD" ]] || { echo "Need either --password or --ssh-key."; exit 1; }
fi

echo "[1/7] Unmounting any existing partitions on ${TARGET_DEV}..."
umount "${TARGET_DEV}"* 2>/dev/null || true

echo "[2/7] Partitioning and formatting ${TARGET_DEV} as ext4 (LABEL=DEEPLENS_OS)..."
parted -s "$TARGET_DEV" mklabel msdos
parted -s "$TARGET_DEV" mkpart primary ext4 1MiB 100%
partprobe "$TARGET_DEV" || true
sleep 2

if [[ "$TARGET_DEV" == *"mmcblk"* || "$TARGET_DEV" == *"nvme"* ]]; then
  PART="${TARGET_DEV}p1"
else
  PART="${TARGET_DEV}1"
fi

mkfs.ext4 -F -L DEEPLENS_OS "$PART"

MNT="/mnt/deeplens_alpine"
mkdir -p "$MNT"
mount "$PART" "$MNT"

echo "[3/7] Downloading Alpine Linux ${ALPINE_VERSION} x86_64 minirootfs..."
TMP_TAR="/tmp/alpine-minirootfs.tar.gz"
curl -fSL "$ALPINE_URL" -o "$TMP_TAR"

echo "[4/7] Extracting Alpine rootfs and copying stock DeepLens kernel modules + firmware..."
tar -xzpf "$TMP_TAR" -C "$MNT"
rm -f "$TMP_TAR"
mkdir -p "$MNT/lib/modules" "$MNT/lib/firmware" "$MNT/oldroot"
cp -a /lib/modules/* "$MNT/lib/modules/"
cp -a /lib/firmware/* "$MNT/lib/firmware/" 2>/dev/null || true

echo "[5/7] Configuring networking, OpenRC, SSH, and serial console inside Alpine..."
cp /etc/resolv.conf "$MNT/etc/resolv.conf"
echo "$HOSTNAME_NEW" > "$MNT/etc/hostname"

cat > "$MNT/etc/network/interfaces" <<'EOF'
auto lo
iface lo inet loopback

auto eth0
iface eth0 inet dhcp
EOF

mount --bind /dev "$MNT/dev"
mount -t proc proc "$MNT/proc"
mount -t sysfs sysfs "$MNT/sys"

chroot "$MNT" /bin/sh -eux <<CHROOT_EOF
apk update
apk add openrc alpine-base openssh dhcpcd ca-certificates curl nano htop util-linux e2fsprogs

rc-update add devfs sysinit
rc-update add dmesg sysinit
rc-update add mdev sysinit
rc-update add hwdrivers sysinit

rc-update add modules boot
rc-update add sysctl boot
rc-update add hostname boot
rc-update add bootmisc boot
rc-update add syslog boot
rc-update add networking boot
rc-update add dhcpcd default
rc-update add sshd default
rc-update add local default

sed -i 's/^#PermitRootLogin.*/PermitRootLogin yes/' /etc/ssh/sshd_config
grep -q '^PermitRootLogin yes' /etc/ssh/sshd_config || echo 'PermitRootLogin yes' >> /etc/ssh/sshd_config
grep -q '^ttyS6::respawn:' /etc/inittab || echo 'ttyS6::respawn:/sbin/getty -L 115200 ttyS6 vt100' >> /etc/inittab
CHROOT_EOF

if [[ -n "$ROOT_PASSWORD" ]]; then
  echo "root:${ROOT_PASSWORD}" | chroot "$MNT" chpasswd
fi

if [[ -n "$SSH_PUBKEY" ]]; then
  mkdir -p "$MNT/root/.ssh"
  chmod 700 "$MNT/root/.ssh"
  echo "$SSH_PUBKEY" >> "$MNT/root/.ssh/authorized_keys"
  chmod 600 "$MNT/root/.ssh/authorized_keys"
fi

umount "$MNT/sys" "$MNT/proc" "$MNT/dev"
sync
umount "$MNT"

echo "[6/7] Installing reversible /sbin/init pivot_root wrapper on eMMC..."
if [[ -L /sbin/init && ! -e /sbin/init.stock ]]; then
  cp -a /sbin/init /sbin/init.stock
fi

cat > /sbin/init.deeplens <<'EOF'
#!/bin/sh
# Reversible AWS DeepLens pivot_root wrapper
# If LABEL=DEEPLENS_OS is present, pivots cleanly into Alpine Linux.
# Otherwise immediately falls back to stock Ubuntu 16.04 systemd.

FALLBACK="/lib/systemd/systemd"
export PATH="/sbin:/usr/sbin:/bin:/usr/bin"

mount -t proc proc /proc 2>/dev/null || true
mount -t sysfs sysfs /sys 2>/dev/null || true
mount -t devtmpfs devtmpfs /dev 2>/dev/null || true

TARGET=""
i=0
while [ $i -lt 10 ]; do
  TARGET=$(blkid -L DEEPLENS_OS 2>/dev/null || true)
  [ -n "$TARGET" ] && break
  sleep 0.5
  i=$((i + 1))
done

if [ -n "$TARGET" ]; then
  mkdir -p /mnt/newroot
  if mount -t ext4 -o rw,noatime "$TARGET" /mnt/newroot 2>/dev/null; then
    if [ -x /mnt/newroot/sbin/init ]; then
      mkdir -p /mnt/newroot/oldroot /mnt/newroot/dev /mnt/newroot/proc /mnt/newroot/sys
      mount --move /dev /mnt/newroot/dev 2>/dev/null || true
      mount --move /proc /mnt/newroot/proc 2>/dev/null || true
      mount --move /sys /mnt/newroot/sys 2>/dev/null || true
      cd /mnt/newroot
      if pivot_root . oldroot 2>/dev/null; then
        exec chroot . /sbin/init "$@" <dev/console >dev/console 2>&1
      fi
    fi
    umount /mnt/newroot 2>/dev/null || true
  fi
fi

exec "$FALLBACK" "$@"
EOF

chmod 755 /sbin/init.deeplens
rm -f /sbin/init
mv /sbin/init.deeplens /sbin/init
sync

echo "[7/7] Done! Reboot to enter Alpine Linux (${HOSTNAME_NEW})."
echo "To return to stock Ubuntu 16.04 anytime, simply eject ${TARGET_DEV} and power on."
