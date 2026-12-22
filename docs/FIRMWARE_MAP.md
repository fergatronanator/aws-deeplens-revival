# AWS DeepLens (`DEEPCAM-MB REV:2.0`) Hardware & Firmware Map

Reverse-engineering notes gathered from two retail AWS DeepLens units (`bios1.bin` and `DeepLensnewv1.bin`) and factory restore image `DeepLens_image_1.3.22.bin`.

## 1. SPI Flash Chip & Electrical Warnings

| Property | Value |
| :--- | :--- |
| **Chip** | Macronix **`MX25U6473F`** (8 MB / 64 Mbit, **1.8V** SOIC-8) |
| **JEDEC ID** | `0xC2 0x25 0x37` (recognized by `flashrom` as `MX25U6435E/F`) |
| **Operating Voltage** | **1.8V strictly** — always use a 1.8V level-shifter adapter with CH341A |
| **Status Register (`SR1`)** | **`0x40`** (`QE = 1`, Quad Enable ON; BP3–BP0 = 0, unlocked) |
| **CMOS/TXE Reset Pads** | `JRST0701` and `JRST0702` (orange triangle pairs near `MX25U6473F`) |

> **Warning:** Never clear Status Register `0x40` (`QE = 1`). The Intel Flash Descriptor (`FLCOMP = 0x265c02f4`) enables **Quad Output Fast Read** (bit 29 = 1). If `QE` is cleared to `0`, 1-bit SPI programmers still work, but Apollo Lake Quad-SPI boot hangs.

## 2. 8 MB SPI Flash Layout

| Region | Offset | Size | Notes |
| :--- | :--- | :--- | :--- |
| **IFD (`FLREG0`)** | `0x000000`–`0x000fff` | 4 KB | Intel Flash Descriptor (`5A A5 F0 0F`, `FLCOMP = 0x265c02f4`) |
| **BIOS/IFWI (`FLREG1`)** | `0x001000`–`0x6fefff` | 7,160 KB | Intel TXE, IBB, `_FDC` factory defaults (`0x202000`), and `OBB` FV (`0x386000`) |
| **`OBB` LZMA Guided Section** | `0x3860a8`–`0x4f6893` | ~1.47 MB | LZMA1 (`props=0x5d`, 16 MB dict) decompressing to 6,918,160 bytes containing `BdsDxe` |
| **Free Space in `FV 0x386000`** | `0x4f6893`–`0x6fefff` | ~2.03 MB | Pure `0xFF` padding |
| **`AFSP` / TXE NVRAM (`FLREG5`)** | `0x6ff000`–`0x7fefff` | 1,024 KB | **Per-unit CPU-unique Intel TXE HMAC-sealed NVRAM** + `FCNT` fault log (`0x704c00`) |

## 3. Why Common BIOS Mods Fail

1. **Flashing another DeepLens's `.bin` bricks the board:** `AFSP` (`0x6ff000`) is sealed with each Apollo Lake SoC's unique TXE hardware key. Flashing Unit #2's dump onto Unit #1 causes TXE to reject the image and append `0x0049` fault records to `FCNT` (`0x704c4e`).
2. **Wiping `PK` in `_FDC` (`0x20206c`) does not disable Secure Boot:** Live `PK` and `SecureBootEnforce` are loaded from `AFSP`, not `_FDC`. Overwriting the `PK` body with `0xFF` while leaving its header valid (or overshooting into `KEK` at `0x202479`) corrupts the variable chain.

## 4. Factory Restore Image (`DeepLens_image_1.3.22.bin`)

* **No GRUB:** UEFI boots a single 50.4 MB AWS-signed Unified Kernel Image (`/EFI/Boot/BOOTX64.efi`) directly.
* **Hardcoded `.cmdline`:**
  ```text
  root=/dev/mmcblk0p2 ro net.ifnames=0 biosdevname=0 console=tty0 console=ttyS6,115200 maxcpus=4 noxsave reboot=efi fsck.mode=skip rootflags=i_version panic=5
  ```
* **Signed capsule updater:** `/EFI/ubuntu/fwupx64.efi` (65 KB).

## 5. Track 2: Full Secure Boot Unlock Patch (`tools/deeplens_obb_patcher.py`) — Hardware-Verified

Apollo Lake Boot Guard on AWS DeepLens does **not** reject modifications to the compressed `OBB` firmware volume (`0x3860a8`). Inside the decompressed 6,918,160-byte `OBB` volume, there are **exactly two** places that check the hidden `AdministerSecureBoot` NVRAM variable:

| Driver | Offset | Original Bytes | Patched Bytes | Effect |
| :--- | :--- | :--- | :--- | :--- |
| **`BdsDxe`** | `PE+0x24ff8` (`decomp+0x109414`) | `8a c3` (`mov al, bl`) | `b0 01` (`mov al, 1`) | Unhides **`Administer Secure Boot`** in the UEFI Front Page |
| **`VariableRuntimeDxe`** | `PE+0x79e3` (`decomp+0x13e8ae`) | `8a c3` (`mov al, bl`) | `b0 01` (`mov al, 1`) | Allows saving **`Enforce Secure Boot = <Disabled>`** cleanly across reboots |

Patching only these 4 bytes and recompressing `OBB` with standard UEFI LZMA1 (`props=0x5d`, 16 MB dict, exact 64-bit uncompressed length in header) leaves `IFD`, `IBB`, `TXE`, and per-unit `AFSP` (`0x6ff000`–`0x7fefff`) completely untouched and unlocks Secure Boot permanently.
