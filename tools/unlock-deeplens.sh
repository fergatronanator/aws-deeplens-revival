#!/usr/bin/env bash
# AWS DeepLens Beginner Secure Boot Unlocker (macOS & Linux)
# Wraps setup (python3 + flashrom), chip probing, Stage 1, and Stage 2 into a guided menu.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORKDIR="${SCRIPT_DIR}/../my_deeplens_backup"
OS="$(uname -s)"

if [[ "$OS" == "Linux" && "${EUID:-$(id -u)}" -ne 0 ]]; then
  SUDO="sudo"
else
  SUDO=""
fi

has_cmd() { command -v "$1" >/dev/null 2>&1; }

install_deps() {
  echo "========================================================================"
  echo "  First-Time Setup: Installing python3 and flashrom ($OS)"
  echo "========================================================================"
  if [[ "$OS" == "Darwin" ]]; then
    if ! has_cmd brew; then
      echo "[!] Homebrew is not installed yet."
      echo "    Install Homebrew first from https://brew.sh/ :"
      echo '    /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"'
      return 1
    fi
    brew install python3 flashrom
  elif [[ "$OS" == "Linux" ]]; then
    if has_cmd apt-get; then
      sudo apt-get update && sudo apt-get install -y python3 flashrom
    elif has_cmd dnf; then
      sudo dnf install -y python3 flashrom
    elif has_cmd pacman; then
      sudo pacman -Sy --noconfirm python flashrom
    elif has_cmd zypper; then
      sudo zypper install -y python3 flashrom
    else
      echo "[!] Unknown Linux package manager. Please install 'python3' and 'flashrom' manually."
      return 1
    fi
  else
    echo "[!] Unsupported OS: $OS (use Unlock-DeepLens-Windows.bat on Windows)."
    return 1
  fi
  echo "[OK] Dependencies installed!"
}

probe_chip() {
  echo "========================================================================"
  echo "  Safe Read-Only Probe for Macronix MX25U6473F (8192 kB)"
  echo "========================================================================"
  echo "  Checklist:"
  echo "    - DeepLens wall power UNPLUGGED"
  echo "    - 1.8V adapter seated in the 25XX half of the CH341A ZIF socket"
  echo "    - SOIC-8 red wire on Pin 1 (by the thick white L silkscreen)"
  echo
  $SUDO flashrom -p ch341a_spi -c "MX25U6435E/F" || true
  echo
  echo '  Look for: Found Macronix flash chip "MX25U6435E/F" (8192 kB, SPI)'
}

run_stage1() {
  echo "========================================================================"
  echo "  STAGE 1: Double-Backup + 4-Byte OBB Patch + Flash + Verify"
  echo "========================================================================"
  echo "  Keep the SOIC-8 clip completely still (~3 minutes total)."
  echo "  Stock backup folder: $WORKDIR"
  echo
  $SUDO python3 "${SCRIPT_DIR}/deeplens_unlock.py" --stage 1 --workdir "$WORKDIR"
}

run_stage2() {
  echo "========================================================================"
  echo "  STAGE 2: Restore Normal Boot (Keep Secure Boot Disabled Forever)"
  echo "========================================================================"
  echo "  Make sure you ALREADY booted your DeepLens, set Enforce Secure Boot"
  echo "  to <Disabled>, pressed F10, and confirmed Secure Boot Status: Disabled!"
  echo
  read -r -p "Press Enter once DeepLens power is unplugged and the 1.8V clip is back on..."
  $SUDO python3 "${SCRIPT_DIR}/deeplens_unlock.py" --stage 2 --workdir "$WORKDIR"
}

while true; do
  clear || true
  echo "========================================================================"
  echo "       AWS DeepLens Beginner Secure Boot Unlocker ($OS)"
  echo "========================================================================"
  echo
  echo "  WARNING: You MUST use a 1.8V adapter with your CH341A programmer!"
  echo "           Unplug wall power from your DeepLens before clipping on."
  echo
  if has_cmd python3; then
    echo "  [OK] python3  : $(command -v python3)"
  else
    echo "  [!!] python3  : NOT FOUND (choose option 1)"
  fi
  if has_cmd flashrom; then
    echo "  [OK] flashrom : $(command -v flashrom)"
  else
    echo "  [!!] flashrom : NOT FOUND (choose option 1)"
  fi
  echo "  [..] Backups  : $WORKDIR"
  echo
  echo "  1. First-Time Setup (Install python3 + flashrom)"
  echo "  2. Test CH341A Clip Connection (Safe read-only chip probe)"
  echo "  3. Run Stage 1 (Double-Backup + 4-Byte Patch + Flash)"
  echo "  4. Run Stage 2 (Restore Normal Boot, Keep Secure Boot Disabled)"
  echo "  5. Exit"
  echo
  read -r -p "Enter a number (1-5): " choice
  echo
  case "$choice" in
    1) install_deps || true ;;
    2) probe_chip ;;
    3) run_stage1 || true ;;
    4) run_stage2 || true ;;
    5) exit 0 ;;
    *) echo "Invalid choice." ;;
  esac
  echo
  read -r -p "Press Enter to return to menu..."
done