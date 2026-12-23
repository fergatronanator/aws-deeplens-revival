#!/usr/bin/env bash
# extract_camera_fw.sh - Back up proprietary AWS DeepLens 4MP camera firmware
# and loader utilities (/opt/awscam/camera/) from your own DeepLens device or
# factory restore image BEFORE wiping stock Ubuntu 16.04.
#
# Why this exists:
#   The GEO Semiconductor GC6500 firmware, OV4689 sensor blob, and mxcam/mxuvc
#   binaries are proprietary vendor files and are not redistributed in this repo.
#   Use this script to back up your own copy locally.
#
# Usage:
#   # 1. On a stock AWS DeepLens (before wiping Ubuntu 16.04):
#   bash tools/extract_camera_fw.sh --live --out /media/usb/deeplens_camera_fw
#
#   # 2. Offline on Linux/WSL from a factory image or eMMC dump:
#   sudo bash tools/extract_camera_fw.sh --image DeepLens_image_1.3.22.bin --out ./deeplens_camera_fw

set -euo pipefail

MODE="live"
IMAGE_PATH=""
OUT_DIR="./deeplens_camera_fw"
MAKE_ARCHIVE=1
MOUNT_DIR=""

usage() {
  cat <<'EOF'
Usage: extract_camera_fw.sh [OPTIONS]

Back up /opt/awscam/camera/ from a running stock AWS DeepLens or an offline
DeepLens factory/eMMC image (e.g., DeepLens_image_1.3.22.bin).

Options:
  --live            Copy from /opt/awscam/camera on the running DeepLens (default)
  --image <file>    Extract from a local DeepLens disk/factory image (requires root/sudo)
  --out <dir>       Output directory (default: ./deeplens_camera_fw)
  --no-archive      Skip creating a .tar.gz backup archive next to the output folder
  -h, --help        Show this help message
EOF
}

cleanup() {
  if [[ -n "${MOUNT_DIR}" && -d "${MOUNT_DIR}" ]]; then
    if mountpoint -q "${MOUNT_DIR}" 2>/dev/null; then
      umount "${MOUNT_DIR}" 2>/dev/null || true
    fi
    rmdir "${MOUNT_DIR}" 2>/dev/null || true
  fi
}
trap cleanup EXIT

while [[ $# -gt 0 ]]; do
  case "$1" in
    --live)
      MODE="live"
      shift
      ;;
    --image)
      [[ $# -ge 2 ]] || { echo "Error: --image requires a file path." >&2; exit 1; }
      MODE="image"
      IMAGE_PATH="$2"
      shift 2
      ;;
    --out)
      [[ $# -ge 2 ]] || { echo "Error: --out requires a directory path." >&2; exit 1; }
      OUT_DIR="$2"
      shift 2
      ;;
    --no-archive)
      MAKE_ARCHIVE=0
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Error: Unknown option '$1'" >&2
      usage >&2
      exit 1
      ;;
  esac
done

SRC_ROOT=""

if [[ "${MODE}" == "live" ]]; then
  if [[ ! -d "/opt/awscam/camera" ]]; then
    echo "Error: /opt/awscam/camera not found on this system." >&2
    echo "Run this on a stock AWS DeepLens (Ubuntu 16.04) before wiping eMMC," >&2
    echo "or pass --image <DeepLens_image_1.3.22.bin> on any Linux/WSL machine." >&2
    exit 1
  fi
  SRC_ROOT=""
else
  if [[ ! -f "${IMAGE_PATH}" ]]; then
    echo "Error: Image file not found: ${IMAGE_PATH}" >&2
    exit 1
  fi
  if [[ "${EUID}" -ne 0 ]]; then
    echo "Error: --image mode needs root privileges to loop-mount the partition (re-run with sudo)." >&2
    exit 1
  fi

  MOUNT_DIR="$(mktemp -d /tmp/deeplens_cam_mnt.XXXXXX)"

  # Find the largest Linux/ext4 partition in the image via sfdisk or fdisk
  START_SECTOR=""
  SECTOR_SIZE=512
  if command -v fdisk >/dev/null 2>&1; then
    SECTOR_SIZE="$(fdisk -l "${IMAGE_PATH}" 2>/dev/null | awk '/Sector size/ {print $4; exit}' || true)"
    SECTOR_SIZE="${SECTOR_SIZE:-512}"
    # Pick the largest partition (the rootfs ext4 partition)
    START_SECTOR="$(fdisk -l "${IMAGE_PATH}" 2>/dev/null | awk -v img="${IMAGE_PATH}" '
      index($1, img) == 1 {
        # Handle optional boot flag (*)
        if ($2 == "*") { start=$3; sectors=$5 } else { start=$2; sectors=$4 }
        if (sectors + 0 > max_s) { max_s = sectors + 0; best = start }
      }
      END { print best }
    ')"
  fi

  if [[ -z "${START_SECTOR}" ]]; then
    echo "Error: Could not detect root partition offset in ${IMAGE_PATH}." >&2
    exit 1
  fi

  OFFSET=$(( START_SECTOR * SECTOR_SIZE ))
  echo "[*] Mounting root partition read-only at offset ${OFFSET} bytes..."
  mount -o ro,loop,offset="${OFFSET}" "${IMAGE_PATH}" "${MOUNT_DIR}"

  if [[ ! -d "${MOUNT_DIR}/opt/awscam/camera" ]]; then
    echo "Error: Mounted image does not contain /opt/awscam/camera." >&2
    exit 1
  fi
  SRC_ROOT="${MOUNT_DIR}"
fi

CAM_DIR="${SRC_ROOT}/opt/awscam/camera"
mkdir -p "${OUT_DIR}/fw"

copy_first_found() {
  local dest="$1"
  shift
  for candidate in "$@"; do
    if [[ -f "${candidate}" ]]; then
      cp -p "${candidate}" "${dest}"
      echo "  [+] Copied $(basename "${dest}")"
      return 0
    fi
  done
  echo "  [!] Missing expected file for $(basename "${dest}")" >&2
  return 1
}

echo "[*] Extracting camera loader utilities and firmware from ${CAM_DIR}..."
copy_first_found "${OUT_DIR}/mxcam" \
  "${CAM_DIR}/installed/bin/mxcam" \
  "${CAM_DIR}/mxcam"
copy_first_found "${OUT_DIR}/mxuvc" \
  "${CAM_DIR}/installed/bin/mxuvc" \
  "${CAM_DIR}/mxuvc"
copy_first_found "${OUT_DIR}/start_cam.sh" \
  "${CAM_DIR}/start_cam.sh" || true

for fw_file in \
  gc6500_ddrboot_no_audio_fw.img \
  gc6500_btld_ddrboot_534_epwr.rom \
  sensor_ov4689_intelAI_le.bin \
  app_2ch.json; do
  copy_first_found "${OUT_DIR}/fw/${fw_file}" "${CAM_DIR}/fw/${fw_file}"
done

# Write local SHA256SUMS.txt
(
  cd "${OUT_DIR}"
  sha256sum mxcam mxuvc start_cam.sh fw/* 2>/dev/null | sort -k2 > SHA256SUMS.txt
)

# Compare against known DeepLens_image_1.3.22.bin hashes (informational)
echo "[*] Verifying against known AWS DeepLens 1.3.22 factory checksums..."
KNOWN_SUMS=$(cat <<'EOF'
c3dec9cbcfd015d81d16c3e9a5239a85e11bbba727acd96fa3b4f949e5df89ae  fw/app_2ch.json
697637089d126600261168c9d0c39d7a67a596947d437052c1710d483c881006  fw/gc6500_btld_ddrboot_534_epwr.rom
d90c014594faefe666211472fc91454834107f01b19f2aa5da24ac5d2e144f4b  fw/gc6500_ddrboot_no_audio_fw.img
9750727166d5b27de08a8646a2f8fa27182abdc1b8863df2cea91d662911e696  fw/sensor_ov4689_intelAI_le.bin
33b6dd24656644388702cfbbc72266bc2ffd402fb38d9f4ed5a0fe6ab59367b4  mxcam
7c01b0d6de0a05ec3ff2fa986abebfad4ed411ef30651607897eb4fb5d3e25ca  mxuvc
03df28817da2ac23b7f200d820536de29115ff61ec2c7ceae1835a7867b48636  start_cam.sh
EOF
)

if ( cd "${OUT_DIR}" && printf '%s\n' "${KNOWN_SUMS}" | sha256sum -c --quiet 2>/dev/null ); then
  echo "[+] All 7 files match AWS DeepLens 1.3.22 factory checksums."
else
  echo "[!] Checksums differ from 1.3.22 reference (normal if your unit ran an older/newer stock image)."
  echo "    Your extracted hashes were saved to ${OUT_DIR}/SHA256SUMS.txt."
fi

if [[ "${MAKE_ARCHIVE}" -eq 1 ]]; then
  ARCHIVE_PATH="${OUT_DIR%/}.tar.gz"
  tar -czf "${ARCHIVE_PATH}" -C "$(dirname "${OUT_DIR}")" "$(basename "${OUT_DIR}")"
  echo "[+] Created portable backup archive: ${ARCHIVE_PATH}"
fi

echo "[+] Done! Keep these proprietary files in your personal backup (do not upload them to public repos)."