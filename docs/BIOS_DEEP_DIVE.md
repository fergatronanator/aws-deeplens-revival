# AWS DeepLens BIOS & Secure Boot Deep-Dive Reference

This document is the complete technical reference for the **AWS DeepLens (`DEEPCAM-MB REV:2.0`)** UEFI firmware (`INSYDE Corp. APL.1.0.3`, dated `04/23/2018`). It explains **what Amazon did to lock down the device**, **every hardware and firmware flag involved**, **why common BIOS-modding tricks fail**, and **how our 4-byte `OBB` unlock works cleanly on any retail unit**.

---

## 1. What Amazon Did to Lock Down the AWS DeepLens

Amazon took a standard Intel Apollo Lake (Atom x5) mini-PC running **InsydeH2O UEFI (`APL.1.0.3`)** and locked it down in five layered ways so it would only ever boot Amazon's own Ubuntu 16.04 OS image:

1. **Custom AWS Secure Boot Key Hierarchy (No Microsoft/Canonical Keys):**
   * Instead of shipping standard Microsoft UEFI CA keys (which allow Ubuntu/Debian/Windows signed shims to boot), Amazon enrolled its own private X.509 certificate chain into Secure Boot:
     * **`AWS DeepLens Root CA`** (`Amazon.com Inc. / Amazon Web Services`, Seattle, WA, valid `2018-04-19` to `2028-04-16`)
     * **`AWS DeepLens PK Certificate`** (Platform Key in `_FDC` at `0x20206c`)
     * **`AWS DeepLens BIOS Certificate`** (embedded in `OBB` at `decomp+0x2d6f0a` for signed capsule updates via `/EFI/ubuntu/fwupx64.efi`)
   * Any standard Linux installer (even Microsoft-signed Ubuntu 24.04 `shimx64.efi` / `bootx64.efi`) is rejected with:
     `\EFI\boot\bootx64.efi has been blocked by the current security policy`.

2. **No GRUB — Single Signed Unified Kernel Image (UKI):**
   * On the internal 16 GB SK hynix eMMC (`HAG2e`, `/dev/mmcblk0`), UEFI launches `/EFI/Boot/BOOTX64.efi` (50.4 MB) directly.
   * That file bundles the Linux `4.13.0-1007-deeplens` kernel (7.8 MB), initrd (42.4 MB), and a hardcoded `.cmdline` signed with AWS's key:
     ```text
     root=/dev/mmcblk0p2 ro net.ifnames=0 biosdevname=0 console=tty0 console=ttyS6,115200 maxcpus=4 noxsave reboot=efi fsck.mode=skip rootflags=i_version panic=5
     ```

3. **Hidden & Locked `Administer Secure Boot` Menu (InsydeH2O Control Flags):**
   * Amazon stripped/hid the standard InsydeH2O Setup tabs and gated the **`Administer Secure Boot`** screen behind a hidden 1-byte NVRAM flag: **`AdministerSecureBoot`** under InsydeH2O's `gEfiGenericVariableGuid` (`59d1c24f-50f1-401a-b101-f33e0daed443`).
   * Because `AdministerSecureBoot` defaults to `0x00` (not set), normal users only see a minimal Boot Manager and cannot toggle Secure Boot.

4. **Dual-Gated NVRAM Protection (`BdsDxe` + `VariableRuntimeDxe`):**
   * Even if you unhide the `Administer Secure Boot` screen in `BdsDxe`, **InsydeH2O's `VariableRuntimeDxe` independently checks `AdministerSecureBoot == 1`** before allowing writes to **`SecureBootEnforce`**.
   * If you only patch `BdsDxe`, the UI lets you select `Enforce Secure Boot -> <Disabled>`, prints `Operation is completed. System will reset!!`, and then **silently discards the change** so it snaps right back to `<Enabled>` after reboot!

5. **Per-Unit CPU-Bound Intel TXE NVRAM (`AFSP`):**
   * Live UEFI NVRAM variables (including `PK`, `KEK`, `db`, and `SecureBootEnforce`) are **not** stored in plaintext flash. They live inside the 1 MB Intel TXE **`AFSP`** region (`FLREG5`, `0x6FF000`–`0x7FEFFF`), sealed with a **CPU-unique hardware HMAC key**.
   * **Consequence:** You can never distribute one pre-patched 8 MB `.bin` file for everyone. Flashing Unit A's BIOS onto Unit B causes Unit B's Intel TXE silicon to reject `AFSP`, append `0x0049` fault records to `FCNT` (`0x704c4e`), and refuse to POST.

---

## 2. Complete 8 MB SPI Flash & Hardware Breakdown

### Hardware & Electrical Specs (`DEEPCAM-MB REV:2.0`)

| Component / Register | Value | Critical Notes |
| :--- | :--- | :--- |
| **SPI Flash IC** | Macronix **`MX25U6473F`** (`M2I-10G`, 8 MB / 64 Mbit) | **1.8V ONLY.** Always use a 1.8V level-shifter adapter with CH341A. |
| **JEDEC ID** | `0xC2 0x25 0x37` | Use `-c "MX25U6435E/F"` in `flashrom`. |
| **Status Register (`SR1`)** | **`0x40`** (`01000000b`) | **Bit 6 (`QE`) = 1 (Quad Enable ON)**, BP3–BP0 = 0 (unprotected). **NEVER click "Unprotect" in AsProgrammer** if it writes `0x00` and clears `QE`! |
| **IFD `FLCOMP`** | `0x265c02f4` | Bit 29 = `1` (**Quad Output Fast Read enabled**). Requires `QE = 1` (`0x40`) in `SR1` for Apollo Lake to boot! |
| **IFD `FLMSTR1` (Host CPU)** | `0x00200300` | Read: `FLREG0` + `FLREG1`. Write: `FLREG1` (`0x001000`–`0x6FEFFF`). |
| **Hardware Reset Pads** | `JRST0701` & `JRST0702` | Two pairs of orange copper triangles beside `MX25U6473F` (`RTCRST#` / `SRTCRST#`). |

### 8 MB SPI Region Map (`0x000000` – `0x7FFFFF`)

```text
0x000000 - 0x000FFF  (   4 KB)  FLREG0: Intel Flash Descriptor (IFD: 5A A5 F0 0F, FLCOMP=0x265c02f4)
0x001000 - 0x201FFF  (2052 KB)  FLREG1: Intel TXE Firmware + IBB (Boot Guard verified!)
0x202000 - 0x242FFF  ( 260 KB)  FLREG1: _FDC Factory Default Variables (PK at 0x20206c, KEK at 0x202479)
0x243000 - 0x385FFF  (1292 KB)  FLREG1: Remaining IFWI / DMI ($DMI at 0x384000)
0x386000 - 0x6FEFFF  (3556 KB)  FLREG1: OBB Firmware Volume (_FVH at 0x386000)  <-- NOT Boot Guard blocked!
   |- 0x386078       (   24 B)    Outer FFS File Header (GUID c98abc20-d194-0842-ab28-5d673fd73486, data_chk=0xAA)
   |- 0x3860A8       (   24 B)    LZMA Guided Section Header (GUID ee4e5898-3914-4259-9d6e-dc7bd79403cf)
   |- 0x3860C0       (~1.44 MB)   UEFI LZMA1 Stream (props=0x5d, 16MB dict, exact 64-bit size = 6,918,160 bytes)
   `- 0x4F6893+      (~2.03 MB)   Pure 0xFF free padding up to 0x6FEFFF
0x6FF000 - 0x7FEFFF  (1024 KB)  FLREG5: AFSP (Per-unit TXE HMAC-sealed live NVRAM + FCNT fault log at 0x704c00)
0x7FF000 - 0x7FFFFF  (   4 KB)  Trailing pad
```

---

## 3. Exact UEFI Flags & Variables Controlling Secure Boot

All three runtime Secure Boot control variables live under the same InsydeH2O Vendor GUID:
**`59d1c24f-50f1-401a-b101-f33e0daed443`** (`gEfiGenericVariableGuid`).

| Variable Name | Vendor GUID | Size | Values & Behavior |
| :--- | :--- | :---: | :--- |
| **`AdministerSecureBoot`** | `59d1c24f-50f1-401a-b101-f33e0daed443` | 1 byte | `0x00` = Normal boot, Secure Boot UI hidden & writes blocked.<br>`0x01` = Boot straight into `Administer Secure Boot` UI AND permit modifying `SecureBootEnforce`. |
| **`SecureBootEnforce`** | `59d1c24f-50f1-401a-b101-f33e0daed443` | 1 byte | `0x01` = Enforce Secure Boot (reject unsigned/non-AWS `.efi` files).<br>`0x00` = **Secure Boot Disabled** (boot any UEFI x86-64 OS!). Read by `SecurityStubDxe` (`PE+0x2eca`). |

---

## 4. Exact Disassembly of Both 2-Byte Patches (4 Bytes Total)

Inside the decompressed 6,918,160-byte `OBB` volume, there are **only two** references to `AdministerSecureBoot` in the entire 8 MB flash. Both PE32 images have `PE CheckSum = 0x00000000` and `FFS_ATTRIB_CHECKSUM = 0` (`data_chk = 0xAA`), so no inner checksums need to be updated.

### Patch 1: `BdsDxe` (`decomp+0x0e441c`, `PE+0x24ff8` = `decomp+0x109414`)
`BdsDxe+0x24fac` calls `gRT->GetVariable(L"AdministerSecureBoot", &59d1c24f-..., ...)` and returns `bl` (`1` if value == `1`, else `0`):
```asm
; BdsDxe+0x24fed
40 38 7c 24 40    cmp   byte ptr [rsp+0x40], dil   ; compare variable value == 1
0f b6 db          movzx ebx, bl
0f 44 df          cmove ebx, edi                   ; if equal, ebx = 1
8a c3             mov   al, bl                     ; <--- PATCH TO: b0 01 (mov al, 1)
48 8b 5c 24 50    mov   rbx, [rsp+0x50]
48 83 c4 30       add   rsp, 0x30
5f                pop   rdi
c3                ret
```
**Effect:** Forces `BdsDxe` to enter the **`Administer Secure Boot`** UI.

### Patch 2: `VariableRuntimeDxe` (`decomp+0x136ec8`, `PE+0x79e3` = `decomp+0x13e8ae`)
`VariableRuntimeDxe+0x7960` independently queries `AdministerSecureBoot` before allowing writes to `SecureBootEnforce`:
```asm
; VariableRuntimeDxe+0x79d4
ba 01 00 00 00    mov   edx, 1
0f b6 c3          movzx eax, bl
3a ca             cmp   cl, dl
0f 44 c2          cmove eax, edx
8a d8             mov   bl, al
8a c3             mov   al, bl                     ; <--- PATCH TO: b0 01 (mov al, 1)
48 83 c4 60       add   rsp, 0x60
5b                pop   rbx
c3                ret
```
**Effect:** Allows **`Enforce Secure Boot -> <Disabled>`** + `F10` to actually write `SecureBootEnforce = 0x00` into live `AFSP` NVRAM and survive reboot!

### Recompression & Outer FFS Checksum Rules
When repacking the modified 6,918,160-byte `OBB` back into `0x386078`:
1. **UEFI LZMA1 Header:** EDK2's `LzmaUefiDecompressGetInfo()` requires the exact 64-bit little-endian uncompressed size (`6918160` = `10 90 69 00 00 00 00 00`) in bytes `5..12` of the 13-byte LZMA header (`5d 00 00 00 01 10 90 69 00 00 00 00 00`). Leaving `0xFFFFFFFFFFFFFFFF` causes UEFI decompression to fail.
2. **Guided Section Size (`0x3860A8`, 3 bytes LE):** `0x18 + len(new_lzma)`.
3. **Outer FFS Size (`0x386078+20`, 3 bytes LE):** `0x30 + len(new_lzma)`.
4. **Outer FFS Header Checksum (`0x386078+16`, 1 byte):** `(-sum(hdr[0:16]) - sum(hdr[18:23])) & 0xFF` (`data_chk` at `+17` remains `0xAA`).
5. **Pad trailing bytes** up to the old FFS end with `0xFF`, and never touch `0x6FF000` (`AFSP`).

---

## 5. Why Common Shortcuts Fail (Save Yourself a Brick!)

| Common Mistake | Why It Fails |
| :--- | :--- |
| **Flashing someone else's unlocked `.bin`** | `AFSP` (`0x6FF000`) is sealed with each CPU's unique TXE key. Another unit's dump causes TXE to reject boot (`FCNT` error `0x0049`). |
| **Wiping `PK` in `_FDC` (`0x20206c`)** | Live Secure Boot reads from `AFSP`, not `_FDC`. Wiping `PK` with `0xFF` while leaving its header valid (or overshooting 4 bytes into `KEK` at `0x202479`) corrupts the variable store. |
| **Only patching `BdsDxe` (without `VariableRuntimeDxe`)** | The `Administer Secure Boot` screen appears, but `Enforce Secure Boot -> <Disabled>` silently fails to save and snaps back to `<Enabled>` on reset. |
| **Stopping after Stage 1 (not restoring stock `OBB`)** | Because `BdsDxe` forces `AdministerSecureBoot = TRUE` on every boot, the board loops straight into `Administer Secure Boot` instead of booting normally. Restoring ONLY `0x386000`–`0x6FEFFF` (`obb`) in Stage 2 fixes the loop while keeping `AFSP`'s `SecureBootEnforce = 0` intact! |
| **Skipping the 1.8V adapter or clearing `SR1 = 0x40`** | 3.3V can damage the 1.8V `MX25U6473F` or Apollo Lake SoC; clearing `SR1` bit 6 (`QE`) disables Quad Output Fast Read and hangs POST. |

---

## 6. Automated Tools in This Repository

* **`tools/deeplens_obb_patcher.py`** — Offline Python 3 patcher (zero external dependencies). Takes your own `stock_backup.bin`, applies both 2-byte patches, rebuilds the exact UEFI LZMA1 header and FFS checksums, and self-verifies before writing.
* **`tools/deeplens_unlock.py`** — Guided 2-stage `flashrom` + patcher wrapper (`--stage 1` to double-dump, patch, flash, and verify; `--stage 2` to restore stock `OBB` while keeping `AFSP` unlocked).
* **`install-alpine.sh` / `uninstall.sh`** — Zero-hardware `pivot_root` revival kit for users who don't own an SPI programmer.
---

## 9. Live Ubuntu 24.04.5 LTS Verification (`flashrom -p internal` & Hardware Support)

Once unlocked and running native **Ubuntu Server 24.04.5 LTS** (`Linux 6.8.0-139-generic`, `mokutil --sb-state` -> `SecureBoot disabled`, Kernel Lockdown -> `[none]`), a read-only `flashrom -p internal -V` probe confirms **why software-only BIOS flashing from Linux is blocked** and why the external CH341A programmer is required:

```text
Found chipset "Intel Apollo Lake" with PCI ID 8086:5ae8.
BIOS_SPI_BC = 0x2aa: BIOS Interface Lock-Down: enabled, Boot BIOS Straps: 0x0 (SPI)
BIOS_CNTL = 0xaa: BIOS Lock Enable: enabled, BIOS Write Enable: disabled
Warning: BIOS region SMM protection is enabled!
Warning: Setting BIOS Control at 0xdc from 0xaa to 0x89 failed.
HSFS: FDONE=1, FCERR=0, AEL=0, BERASE=0, SCIP=0, FDOPSS=1, FDV=1, FLOCKDN=1
SPI Configuration is locked down.
0x54: 0x00000000 FREG0: Flash Descriptor region (0x00000000-0x00000fff) is read-only.
0x58: 0x06fe0001 FREG1: BIOS region (0x00001000-0x006fefff) is read-write.
0x68: 0x07fe06ff FREG5: Device Expansion region (0x006ff000-0x007fefff) is locked.
```

* **`BLE=1`, `SMM_BWP=1`, and `FLOCKDN=1`** lock out all OS-level writes to `FREG1` (`OBB`) at runtime, even though the Flash Descriptor (`FLMSTR1`) permits host writes.
* **`FREG5` (`0x6FF000`–`0x7FEFFF`, Intel TXE `AFSP`) is locked** from host SPI reads/writes, so only an external SPI programmer can capture a complete 8 MB recovery backup.
* **Live unlocked `efivars` state:** `SecureBootEnforce-59d1c24f-50f1-401a-b101-f33e0daed443` reads `17 00 00 00 00` (Disabled, `NV+BS+RT+HR`), confirming the change persists cleanly in NVRAM after restoring stock `OBB`.

### Hardware Compatibility on Ubuntu Server 24.04.5 LTS (`Linux 6.8`)

| Component | Hardware Detected | Ubuntu 24.04.5 Out-of-the-Box Status |
| :--- | :--- | :--- |
| **CPU** | Intel Atom E3930 (2C/2T, 1.3–1.8 GHz, x86-64) | Works natively |
| **RAM** | 8 GB (7.6 GiB usable) | Works natively |
| **Internal Storage** | 16 GB eMMC (`mmcblk1`, HS400, 14.7 GiB) | Works natively |
| **microSD Slot** | Intel SDXC/MMC (`00:1b.0`, `mmc0`) | Works natively |
| **GPU / QuickSync** | Intel HD Graphics 500 (`8086:5a85`) | Works natively (`/dev/dri/card1` + `/dev/dri/renderD128` VA-API) |
| **Wi-Fi 5 + BT** | Marvell 88W8997 2x2 802.11ac (`1b4b:2b42`, `mwifiex_pcie`) | Works natively (firmware loads automatically as `wls1`) |
| **USB 3.0 & HDMI** | Intel xHCI (`8086:5aa8`) + Micro-HDMI | Works natively (USB Ethernet, keyboards, drives) |
| **Built-in 4MP Camera** | GEO Semi Condor GC6500 + OV4689 (`29fe:b00c` -> `29fe:4d53`) | Enumerates as UVC 1.10 `/dev/video0` after `mxcam` boot, but stock `app_2ch.json` (`IPCAM` MUX/H.264 mode) returns 0 frames to plain `v4l2-ctl` (requires `mxuvc` or a UVC-only JSON config) |
### Post-Install Hardware Fixes for Ubuntu 24.04 LTS (`Linux 6.8`)

1. **Fix Boot-Time Kernel Oops (`snd_soc_tlv320aic31xx`):**
   On Linux 6.8, the TI audio codec (`i2c-10TI3100:00`) triggers a `NULL pointer dereference` in `aic31xx_i2c_probe` on every boot and kills a `udev` worker. Blacklist it to keep the kernel clean and untainted:
   ```bash
   echo "blacklist snd_soc_tlv320aic31xx" | sudo tee /etc/modprobe.d/blacklist-deeplens-audio.conf
   sudo update-initramfs -u
   ```

2. **Disable `s2idle` Suspend (Prevents Hard Hang):**
   The DeepLens firmware only exposes `s2idle` (no ACPI S3 `deep` sleep), and resuming from `s2idle` hangs userspace/eMMC on Linux 6.8. Mask sleep targets on headless installs:
   ```bash
   sudo systemctl mask sleep.target suspend.target hibernate.target hybrid-sleep.target
   ```

3. **Enable the Built-In 4MP UVC Camera (`/dev/video0`):**
   The built-in OmniVision OV4689 + GEO Semi Condor GC6500 camera boots as USB `29fe:b00c` (no firmware loaded). Copy `/opt/awscam/camera/installed/bin/mxcam` (a **statically linked** x86-64 binary with zero library dependencies) and the 3 firmware files from `/opt/awscam/camera/fw/` off your own stock DeepLens eMMC/factory image into `/opt/deeplens-cam/`, then run:
   ```bash
   sudo /opt/deeplens-cam/mxcam boot      /opt/deeplens-cam/fw/gc6500_ddrboot_no_audio_fw.img      /opt/deeplens-cam/fw/app_2ch.json      /opt/deeplens-cam/fw/sensor_ov4689_intelAI_le.bin
   ```
   The camera immediately re-enumerates as `29fe:4d53` (`GEO Semi Condor`, UVC 1.10) on `/dev/video0`, **however** mainline Linux 6.x `uvcvideo` rejects its primary interface `1-3:1.1` with `Unknown video format 0058554d-0000-0010-8000-00aa00389b71` (GEO Semi's proprietary `MUX` GUID). As a result, `mxuvc` fails with `EINVAL (22)` and plain `v4l2-ctl` times out with 0 frames unless `uvcvideo` is patched to accept the `MUX` GUID (as Amazon did in `4.13.0-1007-deeplens`) or a UVC-only camera JSON config is supplied.

4. **Thermals:**
   The DeepLens is **completely fanless** (passive aluminum heatsink) and idles around **35–36 °C** on Ubuntu Server 24.04.5 LTS.

5. **Fix Reboot / Shutdown Stall (`reboot=pci`):**
   On Ubuntu 24.04 (`Linux 6.8`), `systemd-shutdown` finishes cleanly (`Journal stopped`), but the kernel's default ACPI/EFI hardware reset hangs on Apollo Lake InsydeH2O `1.0.3`. Add `reboot=pci` to `GRUB_CMDLINE_LINUX_DEFAULT` in `/etc/default/grub` and run `sudo update-grub`:
   ```bash
   sudo sed -i 's/GRUB_CMDLINE_LINUX_DEFAULT="\([^"]*\)"/GRUB_CMDLINE_LINUX_DEFAULT="\1 reboot=pci"/' /etc/default/grub
   sudo update-grub
   ```
