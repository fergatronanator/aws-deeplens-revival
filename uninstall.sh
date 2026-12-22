#!/usr/bin/env bash
set -euo pipefail

[[ "$(id -u)" -eq 0 ]] || { echo "Run as root (sudo)."; exit 1; }

if [[ ! -x /lib/systemd/systemd ]]; then
  echo "Error: /lib/systemd/systemd not found. Run this from stock Ubuntu 16.04 (with the DEEPLENS_OS drive unplugged)."
  exit 1
fi

rm -f /sbin/init
ln -s /lib/systemd/systemd /sbin/init
rm -f /sbin/init.stock
sync
echo "Restored /sbin/init -> /lib/systemd/systemd cleanly."
