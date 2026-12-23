# Complete AWS DeepLens Revival & Secure Boot Unlock Guide

AWS DeepLens units are cheap on eBay (~$20-$50) and pack solid x86-64 hardware (**Intel Atom x5 Apollo Lake, 8 GB LPDDR4 RAM, 16 GB eMMC, microSD slot, 3x USB, micro-HDMI, dual-band Wi-Fi**), making them great Raspberry Pi alternatives.

The catch: AWS discontinued DeepLens and locked UEFI Secure Boot to an end-of-life **Ubuntu 16.04** image running a signed **Linux 4.13** Unified Kernel Image (`BOOTX64.efi`). This guide documents every hardware identifier, firmware flag, and step needed to unlock them — whether or not you own an SPI programmer.

---

> **Want the full reverse-engineering breakdown?** See [BIOS_DEEP_DIVE.md](BIOS_DEEP_DIVE.md) for the exact InsydeH2O BIOS version (`APL.1.0.3`), AWS X.509 certificates, UEFI variable GUIDs (`59d1c24f-50f1-401a-b101-f33e0daed443`), full x86-64 disassembly, and why common shortcuts fail.

## Which Track Should You Pick?

| Feature | Track 1: Zero-Hardware (`pivot_root`) | Track 2: Full BIOS Unlock (CH341A + 1.8V) |
| :--- | :---: | :---: |
| **Hardware tools required** | None (just microSD or USB) | CH341A + **1.8V adapter** + SOIC-8 clip (~$12) |
| **Risk of bricking** | Zero (unplug SD/USB to revert) | Low (if double-dumped & verified first) |
| **Linux kernel** | Stock AWS `4.13.0-1007-deeplens` | **Any modern Linux 6.x kernel** |
| **Supported OSes** | Alpine Linux 3.25+, Devuan (OpenRC) | **Ubuntu 24.04 LTS, Debian 12/13, Proxmox, Arch, Windows** |
| **Time required** | ~10 minutes | ~15 minutes |

---

## Unique Hardware & Firmware Identifiers (`DEEPCAM-MB REV:2.0`)

Every retail AWS DeepLens shares the same motherboard and SPI flash hardware, **but each unit has a unique CPU-bound Intel TXE key**:

| Identifier | Exact Value | Why It Matters |
| :--- | :--- | :--- |
| **Motherboard PCB** | `DEEPCAM-MB REV:2.0` | Apollo Lake SoC, 8 GB LPDDR4, 16 GB SK hynix eMMC (`HAG2e`) |
| **SPI Flash Chip** | Macronix **`MX25U6473F`** (`M2I-10G`, 8 MB) | Strictly **1.8V** — never clip a 3.3V/5V programmer without a 1.8V adapter |
| **JEDEC ID** | `0xC2 0x25 0x37` | Pass `-c "MX25U6435E/F"` to `flashrom` |
| **SPI Status Register (`SR1`)** | **`0x40`** (`QE = 1`, Quad Enable ON) | `FLCOMP` (`0x265c02f4`) enables **Quad Output Fast Read** (bit 29). Never clear `0x40` to `0x00`! |
| **CMOS / TXE Reset Pads** | `JRST0701` & `JRST0702` | Orange triangle pad pairs beside `MX25U6473F` (`RTCRST#` / `SRTCRST#`) |
| **Per-Unit TXE Region (`AFSP`)** | `0x6FF000`–`0x7FEFFF` (1 MB, `FLREG5`) | Sealed with a **CPU-unique Intel TXE hardware HMAC**. Flashing another DeepLens's `.bin` causes TXE to reject boot and log `0x0049` faults to `FCNT` (`0x704c4e`). |
| **Host Master Access (`FLMSTR1`)** | `0x00200300` | Grants Host CPU read (`FLREG0`+`FLREG1`) and write (`FLREG1`) permissions; `AFSP` (`FLREG5`) is TXE-protected |
| **Stock Bootloader** | `/EFI/Boot/BOOTX64.efi` (50.4 MB UKI) | No GRUB; hardcoded `.cmdline` boots `/dev/mmcblk0p2` -> `/sbin/init` with `console=ttyS6,115200` |

---

## The Exact 2 Flags (4 Bytes Total) That Unlock Secure Boot

Apollo Lake Boot Guard on AWS DeepLens verifies `IBB` (`0x001000`–`0x385fff`), **but does NOT block patching the compressed `OBB` Firmware Volume (`0x386000`–`0x6fefff`)**.

Inside the LZMA-compressed `OBB` section (`0x3860a8`, decompressing to `6,918,160` bytes), InsydeH2O hides and locks Secure Boot behind **exactly two** checks of the hidden NVRAM variable `AdministerSecureBoot`:

1. **`BdsDxe` (`PE+0x24ff8`, `decomp+0x109414`):**
   * **Original:** `8a c3` (`mov al, bl`) -> returns `FALSE` when `AdministerSecureBoot != 1`, hiding the `Administer Secure Boot` screen.
   * **Patched:** `b0 01` (`mov al, 1`) -> forces `BdsDxe` to launch the **`Administer Secure Boot`** screen.
2. **`VariableRuntimeDxe` (`PE+0x79e3`, `decomp+0x13e8ae`):**
   * **Original:** `8a c3` (`mov al, bl`) -> returns `FALSE` when `AdministerSecureBoot != 1`, silently blocking writes to `SecureBootEnforce` (causing `<Disabled>` to snap back to `<Enabled>` on reset!).
   * **Patched:** `b0 01` (`mov al, 1`) -> allows **`Enforce Secure Boot -> <Disabled>`** to save cleanly into live `AFSP` NVRAM.

### Why a 2-Stage Flash Is Used
Because InsydeH2O treats `AdministerSecureBoot == 1` as a "boot directly into Administer Secure Boot" flag, keeping the `BdsDxe` patch installed makes the board enter `Administer Secure Boot` on every boot.

Once you toggle **`Enforce Secure Boot` -> `<Disabled>`** and save (`F10`), **`Secure Boot Status: Disabled` is permanently written to your unit's live `AFSP` NVRAM (`0x6ff000`)**. Stage 2 then flashes back **only** the stock `OBB` region (`0x386000`–`0x6fefff`) while leaving `AFSP` untouched — restoring normal UEFI boot + Boot Manager with **Secure Boot permanently Disabled**!

---

## Step-by-Step: Track 2 (Full Secure Boot Unlock for Ubuntu 24.04 / Debian / Proxmox)

### What You Need
* A **CH341A** USB SPI programmer + **1.8V adapter** + **SOIC-8 test clip**
* **`flashrom`** (Windows x64 users: install WinUSB for `VID 1A86 / PID 5512` via Zadig)
* Python 3.8+ (uses built-in `lzma`, no pip packages required)

### Step 0 (Recommended Before Wiping eMMC): Back Up 4MP Camera Firmware
Before erasing stock Ubuntu 16.04, back up your unit's proprietary `/opt/awscam/camera/` files (`mxcam`, `mxuvc`, and `fw/`) to a USB drive so you keep your own copy:
```bash
bash tools/extract_camera_fw.sh --live --out /media/usb/deeplens_camera_fw
```
*(Already wiped your eMMC? You can also extract the same files offline on Linux/WSL from an official factory image: `sudo bash tools/extract_camera_fw.sh --image DeepLens_image_1.3.22.bin --out ./deeplens_camera_fw`.)*

### Stage 1: Backup, Patch, and Disable Secure Boot
1. Unplug wall power from your DeepLens and clip the **1.8V** SOIC-8 clip onto `MX25U6473F` (red wire on the pin 1 dot by the thick white L silkscreen).
2. Run Stage 1:
   ```bash
   python3 tools/deeplens_unlock.py --stage 1 --workdir ./my_deeplens
   ```
   This automatically double-dumps `stock_backup.bin` (verifying identical SHA-256 and `SR = 0x40`), patches ONLY your unit's `OBB` (keeping your unique `AFSP` keys intact), flashes it, and SHA-256 verifies the chip.
3. Unclip completely, connect HDMI + USB keyboard + power. The DeepLens boots straight into **`Administer Secure Boot`**.
4. Change **`Enforce Secure Boot`** from `<Enabled>` to **`<Disabled>`** and press **`F10`** (`Operation is completed. System will reset!!`).
5. After reset, verify the screen now shows **`Secure Boot Status: Disabled`**.

### Stage 2: Restore Normal Boot (Keeping Secure Boot Disabled)
1. Unplug power, clip the 1.8V SOIC-8 clip back onto `MX25U6473F`, and run Stage 2:
   ```bash
   python3 tools/deeplens_unlock.py --stage 2 --workdir ./my_deeplens
   ```
   This writes **only** `0x386000`–`0x6fefff` (`obb`) from your `stock_backup.bin`, leaving `AFSP` (`0x6ff000`–`0x7fefff`) completely untouched.
2. Unclip completely, plug in any **Ubuntu 24.04 LTS / Debian / Proxmox** USB installer + HDMI + keyboard + power.
3. Enter the UEFI Boot Manager (tap **`F2`/`Esc`**, or run `sudo systemctl reboot --firmware-setup` from stock Ubuntu 16.04), select your USB drive, and install any modern OS directly to the 16 GB eMMC (or microSD/USB)!

---

## Step-by-Step: Track 1 (Zero-Hardware Alpine Linux `pivot_root`)

If you do **not** have an SPI programmer, you can still run modern **Alpine Linux 3.25+** with zero hardware tools:
1. Plug a 2 GB+ microSD card or USB stick into your DeepLens running stock Ubuntu 16.04.
2. Run:
   ```bash
   sudo bash install-alpine.sh --device /dev/mmcblk2
   sudo reboot
   ```
3. Eject the microSD/USB anytime to fall straight back to stock Ubuntu 16.04.
---

## Post-Install Compatibility Checklist (Ubuntu 24.04 / Linux 6.8+)

Before wiping the stock Ubuntu 16.04 eMMC (optional):
* Copy `/opt/awscam/camera/` (`mxcam`, `mxuvc`, and `fw/`) to a USB drive if you ever plan to work on the built-in 4MP camera (`29fe:b00c`). On mainline Linux 6.x, `mxcam` boots the camera into `29fe:4d53`, but mainline `uvcvideo` rejects GEO Semi's proprietary `MUX` GUID (`0058554d-0000-0010-8000-00aa00389b71`), so live streaming requires a `uvcvideo` kernel patch or a UVC-only camera JSON config.

After installing Ubuntu 24.04 LTS:
1. **Fix boot-time kernel Oops (`snd_soc_tlv320aic31xx`):**
   ```bash
   echo "blacklist snd_soc_tlv320aic31xx" | sudo tee /etc/modprobe.d/blacklist-deeplens-audio.conf
   sudo update-initramfs -u
   ```
2. **Disable `s2idle` suspend (prevents hard hang):**
   ```bash
   sudo systemctl mask sleep.target suspend.target hibernate.target hybrid-sleep.target
   ```
3. **Fix reboot/shutdown stall (`reboot=pci`):**
   ```bash
   sudo sed -i 's/GRUB_CMDLINE_LINUX_DEFAULT="\([^"]*\)"/GRUB_CMDLINE_LINUX_DEFAULT="\1 reboot=pci"/' /etc/default/grub
   sudo update-grub
   ```
