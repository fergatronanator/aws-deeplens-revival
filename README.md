# AWS DeepLens Revival Kit

Turn an abandoned **AWS DeepLens** (Intel Atom x5 Apollo Lake, 8 GB LPDDR4, 16 GB eMMC, microSD, 3x USB, micro-HDMI, dual-band Wi-Fi) into a modern Raspberry Pi replacement — with **two hardware-verified paths**:

1. **Track 1 — Zero-Hardware `pivot_root` (Alpine Linux 3.25+):** No programmer, no case opening, zero brick risk. Eject the microSD/USB anytime to revert to stock Ubuntu 16.04.
2. **Track 2 — Full UEFI Secure Boot Unlock (Ubuntu 24.04 LTS / Debian / Proxmox / Any OS):** Hardware-verified 4-byte `OBB` patch (`BdsDxe` + `VariableRuntimeDxe`) wrapped in a 1-command 2-stage Python tool (`tools/deeplens_unlock.py`) that preserves each unit's CPU-unique Intel TXE `AFSP` keys.

> **Full Technical & Beginner Writeup:** Read [docs/UNLOCK_GUIDE.md](docs/UNLOCK_GUIDE.md) for every hardware identifier, flag, offset, and step-by-step walkthrough.

---

## Track 1: Zero-Hardware Revival (Alpine Linux 3.25+)

1. Plug a **2 GB+ microSD card or USB flash drive** into your DeepLens running stock Ubuntu 16.04.
2. Run the installer as root (replace `/dev/mmcblk2` with your target device from `lsblk`; `/dev/mmcblk0` internal eMMC is protected):
   ```bash
   sudo bash install-alpine.sh --device /dev/mmcblk2
   sudo reboot
   ```
3. To revert to stock Ubuntu 16.04 anytime, eject the card/USB and reboot (or run `sudo bash uninstall.sh` from stock Ubuntu).

---

## Track 2: Full UEFI Secure Boot Unlock (Hardware-Verified)

Verified on retail AWS DeepLens (`DEEPCAM-MB REV:2.0`, `MX25U6473F` 1.8V SPI) booting **Ubuntu Server 24.04.5 LTS** natively:

1. **Stage 1** (1.8V CH341A clipped to `MX25U6473F` — double-dumps, patches your own `OBB`, flashes & SHA-256 verifies):
   ```bash
   python3 tools/deeplens_unlock.py --stage 1 --workdir ./my_deeplens
   ```
2. Unclip and power on -> DeepLens boots into **`Administer Secure Boot`** -> set **`Enforce Secure Boot`** to **`<Disabled>`** -> press **`F10`** to Save & Reset -> confirm **`Secure Boot Status: Disabled`**.
3. **Stage 2** (re-clip — restores ONLY stock `OBB` `0x386000`–`0x6fefff` while keeping `AFSP` `Secure Boot: Disabled` untouched):
   ```bash
   python3 tools/deeplens_unlock.py --stage 2 --workdir ./my_deeplens
   ```
4. Unclip, plug in any **Ubuntu 24.04 / Debian / Proxmox** USB installer, open Boot Manager (`F2`/`Esc` or `sudo systemctl reboot --firmware-setup` from Ubuntu 16.04), and install!

---

## Repository Contents

* [docs/UNLOCK_GUIDE.md](docs/UNLOCK_GUIDE.md) — Complete public guide with all hardware IDs, flags, offsets, and walkthroughs.
* [docs/BIOS_DEEP_DIVE.md](docs/BIOS_DEEP_DIVE.md) — Deep technical reference: what Amazon locked down, exact UEFI GUIDs/flags, x86-64 disassembly, SPI/TXE/AFSP map, and pitfalls.
* [docs/FIRMWARE_MAP.md](docs/FIRMWARE_MAP.md) — Raw SPI layout, `MX25U6473F` `SR=0x40` (`QE=1`) warnings, and UKI `.cmdline` breakdown.
* [tools/deeplens_unlock.py](tools/deeplens_unlock.py) — 1-command interactive 2-stage CH341A unlocker.
* [tools/deeplens_obb_patcher.py](tools/deeplens_obb_patcher.py) — Standalone offline 4-byte `OBB` patcher (`BdsDxe+0x24ff8` + `VariableRuntimeDxe+0x79e3`).
* [install-alpine.sh](install-alpine.sh) & [uninstall.sh](uninstall.sh) — Zero-hardware reversible Alpine Linux `pivot_root` kit.
## Post-Install Fixes for Modern Linux (Ubuntu 24.04 / Linux 6.8+)

After unlocking Secure Boot and installing Ubuntu 24.04 LTS (or Debian/Proxmox), apply these 3 one-line fixes for a rock-solid, zero-Oops headless server:

```bash
# 1. Eliminate boot-time kernel Oops from the TI audio codec (i2c-10TI3100:00)
echo "blacklist snd_soc_tlv320aic31xx" | sudo tee /etc/modprobe.d/blacklist-deeplens-audio.conf
sudo update-initramfs -u

# 2. Prevent hard hang on s2idle suspend (firmware has no ACPI S3 deep sleep)
sudo systemctl mask sleep.target suspend.target hibernate.target hybrid-sleep.target

# 3. Fix reboot/shutdown stall on Apollo Lake InsydeH2O 1.0.3
sudo sed -i 's/GRUB_CMDLINE_LINUX_DEFAULT="\([^"]*\)"/GRUB_CMDLINE_LINUX_DEFAULT="\1 reboot=pci"/' /etc/default/grub
sudo update-grub
```

> **Built-In 4MP Camera Note:** Wi-Fi 5 (`wls1`), Intel HD 500 QuickSync (`/dev/dri/renderD128`), eMMC, microSD, USB 3.0, and HDMI all work natively on Ubuntu 24.04. The built-in 4MP camera (`GEO Semi Condor 29fe:b00c`) does **not** stream out of the box on mainline Linux 6.x because it needs firmware uploaded via `mxcam` *and* a custom `uvcvideo` kernel patch for GEO Semi's `MUX` GUID (`0058554d-0000-0010-8000-00aa00389b71`). If you want to experiment with it later, copy `/opt/awscam/camera/` off your stock eMMC **before** wiping it (see [docs/BIOS_DEEP_DIVE.md](docs/BIOS_DEEP_DIVE.md)).
