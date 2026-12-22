# AWS DeepLens Revival Kit

Turn an abandoned **AWS DeepLens** (Intel Atom x5 Apollo Lake, 8 GB LPDDR4, 16 GB eMMC, dual-band Wi-Fi, micro-HDMI, 3x USB) from end-of-life Ubuntu 16.04 into a modern **Alpine Linux** mini-PC in ~10 minutes — **no soldering, no BIOS flasher, and zero brick risk**.

## How It Works (Zero-Hardware `pivot_root`)

AWS DeepLens ships with UEFI Secure Boot locked to an AWS-signed 50.4 MB Unified Kernel Image (`/EFI/Boot/BOOTX64.efi`, Linux kernel `4.13.0-1007-deeplens`, no GRUB). Modern `systemd` distros (Ubuntu 22.04/24.04) fail on kernel `4.13`, but **Alpine Linux (OpenRC)** runs cleanly and uses ~49 MB of RAM.

Because `BOOTX64.efi` always mounts `/dev/mmcblk0p2` and executes `/sbin/init`, this kit places a tiny reversible wrapper at `/sbin/init`:

```text
UEFI Secure Boot -> AWS BOOTX64.efi (kernel 4.13) -> /sbin/init wrapper
    |-- microSD / USB labeled "DEEPLENS_OS" present -> pivot_root -> Alpine Linux 3.25+
    `-- microSD / USB unplugged or mount fails      -> exec /lib/systemd/systemd (Stock Ubuntu 16.04)
```

**Instant Recovery:** Unplug the microSD card or USB drive and reboot to fall straight back to stock Ubuntu 16.04.

## Quick Start (Track 1: Zero-Hardware Revival)

1. Plug a **2 GB or larger microSD card or USB flash drive** into your DeepLens (its contents will be wiped).
2. Copy `install-alpine.sh` onto your DeepLens (running stock Ubuntu 16.04) and run it as root:
   ```bash
   sudo bash install-alpine.sh --device /dev/mmcblk2
   ```
   *(Use `lsblk` first to confirm whether your card/USB is `/dev/mmcblk2` or `/dev/sda`. The script refuses to touch internal eMMC `/dev/mmcblk0`.)*
3. Reboot:
   ```bash
   sudo reboot
   ```
4. SSH into your DeepLens as `root` (with the SSH key or password you chose during install).

## Uninstall / Revert to Stock

Eject the microSD/USB drive, boot into stock Ubuntu 16.04, and run:
```bash
sudo bash uninstall.sh
```

## Track 2: Full UEFI Secure Boot Unlock (Hardware-Verified!)

If you have a **CH341A + 1.8V SPI adapter** and want to install **Ubuntu 24.04, Debian, Proxmox, or any modern x86-64 OS** directly with a modern Linux 6.x kernel, `tools/deeplens_obb_patcher.py` is **hardware-verified on retail AWS DeepLens (`DEEPCAM-MB REV:2.0`)**:

1. Dump your own unit's 8 MB `MX25U6473F` chip twice with `flashrom` (confirm matching SHA-256 and `Status Register = 0x40`):
   ```bash
   flashrom -p ch341a_spi -c "MX25U6435E/F" -r stock_backup.bin
   ```
2. Patch **only** your own dump (preserves your CPU-unique Intel TXE `AFSP` keys):
   ```bash
   python3 tools/deeplens_obb_patcher.py stock_backup.bin unlocked_bios.bin
   ```
3. Flash `unlocked_bios.bin` back and verify with `flashrom`:
   ```bash
   flashrom -p ch341a_spi -c "MX25U6435E/F" -w unlocked_bios.bin
   ```
4. Boot into UEFI Front Page (`F2`/`Esc`) -> **`Administer Secure Boot`** -> set **`Enforce Secure Boot`** to **`<Disabled>`** -> press **`F10`** to Save & Reset.
5. **`Secure Boot Status`** now stays **`Disabled`** permanently and you can boot any standard x86-64 USB installer!

See [docs/FIRMWARE_MAP.md](docs/FIRMWARE_MAP.md) for the complete hardware and UEFI reverse-engineering map (`MX25U6473F` 1.8V SPI chip, Intel TXE per-unit `AFSP` HMAC keys, why wiping `PK` in `_FDC` fails, and the exact 4-byte `BdsDxe` + `VariableRuntimeDxe` patch).

> **Warning:** Never flash another DeepLens's BIOS `.bin` onto your board. Each unit seals its `AFSP` NVRAM (`0x6ff000`) with a CPU-unique Intel TXE key. Always dump your own chip twice (matching SHA-256) with a **1.8V SPI adapter** before modifying anything.
