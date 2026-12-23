# AWS DeepLens Revival Kit

**Turn a $20–$35 abandoned AWS DeepLens into an 8 GB x86-64 Linux mini-server with Intel Quick Sync hardware transcoding.**

Amazon shut down the AWS DeepLens service in January 2024 and stopped shipping updates, leaving thousands of capable Intel x86-64 mini-PCs stranded on end-of-life Ubuntu 16.04 behind a locked UEFI Secure Boot wall. This repo gives you **two hardware-verified ways** to bring them back to life:

1. **Track 1 — No-Tools Revival (`pivot_root`):** No programmer, no opening the case, zero brick risk. Boot into modern Alpine Linux (or other Linux userspaces like Debian, Devuan, or Void) from a microSD card or USB drive, and eject it anytime to revert.
2. **Track 2 — Full UEFI Secure Boot Unlock (Ubuntu 24.04 / Debian / Proxmox / Any x86-64 OS):** A 4-byte firmware patch wrapped in a 2-stage Python tool (`tools/deeplens_unlock.py`) using an ~$18 CH341A 1.8V SPI clip.

<p align="center">
  <img src="docs/images/02-deeplens-hardware-exterior.jpg" alt="AWS DeepLens hardware unit" width="640" />
</p>

---

## Why Amazon Locked It Down (And Why It's Abandoned Now)

When Amazon launched DeepLens, it was built as a closed, cloud-managed AWS IoT / Greengrass appliance rather than a general-purpose mini-PC. To keep the device tied to Amazon's software stack and AWS device certificates, Amazon put four layers of lockdown in place:

1. **Custom UEFI Secure Boot keys:** Stock firmware only trusts Amazon-signed bootloaders. Standard Ubuntu, Debian, or Microsoft-signed installers (`shimx64.efi` / `grubx64.efi`) are immediately blocked with *"has been blocked by the current security policy."*
2. **Stripped-down BIOS menu:** The InsydeH2O BIOS (`APL.1.0.3`) hides the Security, Secure Boot, and Boot configuration tabs, leaving only `Main` and `Exit`.
3. **Software flash locks:** Runtime SPI protections (`BIOS_CNTL` `BLE=1`, `SMM_BWP=1`, `FLOCKDN=1`) block `flashrom -p internal` from modifying the BIOS inside Linux.
4. **Per-device encrypted NVRAM (`AFSP`):** Secure Boot settings are stored in an encrypted SPI region sealed with each CPU's unique Intel TXE hardware key, so you cannot simply copy an unlocked BIOS dump from one DeepLens onto another.

In **January 2024**, Amazon officially retired the AWS DeepLens service and shut down its update servers (`awsdeep-update.us-east-1.amazonaws.com`). Every stock unit is now permanently stuck on **Ubuntu 16.04 LTS** (which lost standard security updates in 2021) with no official way to install a supported OS.

---

## Hardware Specs & Raspberry Pi Comparison

Think of a DeepLens as **an x86-64 mini-PC sitting between a Raspberry Pi 3B+ and a Raspberry Pi 4 on CPU speed, paired with Raspberry Pi 4 (8 GB) memory, built-in 16 GB eMMC, and Intel Quick Sync hardware transcoding — for ~$20–$35 all-in.**

| Feature | AWS DeepLens (~$20–$35 used) | Raspberry Pi 4 Model B (8 GB, ~$75+ bare) |
| :--- | :--- | :--- |
| **CPU** | Intel Atom x5-E3930 (Apollo Lake, 2C/2T up to 1.8 GHz, **x86-64**) | Broadcom BCM2711 (4C/4T @ 1.8 GHz, **ARM64**) |
| **Real-World CPU Feel** | Between a **Pi 3B+ and Pi 4** (2 x86 cores; runs standard `amd64` Docker images with zero ARM headaches) | Faster multi-core CPU than DeepLens |
| **RAM** | **8 GB LPDDR4** | 8 GB LPDDR4 |
| **Storage** | **16 GB internal eMMC** + microSD slot | microSD only (sold separately) |
| **Video Transcoding** | **Intel HD Graphics 500 with Quick Sync** (hardware H.264, HEVC 8/10-bit, and VP9 via VA-API — great for **Plex / Jellyfin**) | VideoCore VI (no Intel Quick Sync; limited hardware transcoding) |
| **Enclosure & Cooling** | Complete compact chassis + power supply included | Case, power supply, and cooling sold separately |
| **Networking** | Dual-band Wi-Fi 5 + Bluetooth *(add a ~$10 USB 3.0 Gigabit Ethernet adapter if wired)* | Gigabit Ethernet + Wi-Fi 5 + Bluetooth |
| **Ports** | 2x USB 3.0, 1x USB 2.0, Micro-HDMI, 3.5mm audio | 2x USB 3.0, 2x USB 2.0, 2x Micro-HDMI, GPIO |

**Great real-world uses:** Low-power **Plex or Jellyfin** server (using Intel Quick Sync `/dev/dri/renderD128` for hardware transcoding), Docker host, Pi-hole / AdGuard Home, Home Assistant, Tailscale subnet router, or an always-on Linux box that runs normal x86-64 packages out of the box.

---

## Track 1: Zero-Hardware Revival (5 Minutes, No Opening)

Keep stock Ubuntu 16.04 untouched and `pivot_root` straight into a modern Linux userspace on microSD or USB:

1. Plug a **2 GB+ microSD card or USB drive** into your DeepLens running stock Ubuntu 16.04.
2. Check your target drive with `lsblk` (internal eMMC `/dev/mmcblk0` is protected) and run:
   ```bash
   sudo bash install-alpine.sh --device /dev/mmcblk2
   sudo reboot
   ```
3. Want stock Ubuntu 16.04 back? Eject the card/USB and reboot (or run `sudo bash uninstall.sh`).

### What Other Operating Systems Work With Track 1?
The included script installs **Alpine Linux 3.25+** because its lightweight `musl` + OpenRC stack runs cleanly on top of Amazon's signed Linux 4.13 kernel. Because `pivot_root` swaps the userspace filesystem while keeping the stock 4.13 kernel, the same approach can also run other Linux userspaces that stay compatible with kernel 4.13:
* **Alpine Linux (included, easiest)** — modern packages, tiny footprint, no `systemd`/kernel-version friction.
* **Devuan / Debian (oldstable / bookworm chroot)** — familiar `apt` ecosystem; non-systemd init (Devuan/sysvinit) avoids newer `systemd` kernel requirements.
* **Void Linux (musl or glibc)** — rolling-release packages with `runit` init.
* **Ubuntu 20.04 / 22.04 rootfs** — works well as a container/chroot userspace if you need Ubuntu-specific packages without opening the case.

*(Need a modern Linux 6.8+ kernel for newer Docker features, WireGuard in-kernel, or modern `systemd` distros like Ubuntu 24.04 or Proxmox? Use Track 2 below.)*

---

## Track 2: Full Secure Boot Unlock (Run Ubuntu 24.04 / Debian / Proxmox)

With a cheap **CH341A USB programmer + 1.8V adapter** (do **not** skip the 1.8V adapter — the Macronix `MX25U6473F` chip is 1.8V only!), `tools/deeplens_unlock.py` unlocks Secure Boot while keeping your unit's unique Intel TXE `AFSP` keys intact.

### Why Does This Use 2 Quick Clips Instead of 1?
The `SecureBootEnforce` setting lives inside the **encrypted `AFSP` NVRAM region** (`0x6FF000`–`0x7FEFFF`), sealed by your specific CPU's Intel TXE hardware key. An offline PC script cannot decrypt or pre-flip that flag inside the dump.
* **Stage 1** applies a temporary 4-byte `OBB` patch that boots straight into the hidden **`Administer Secure Boot`** menu so the DeepLens's *own* firmware can legally disable Secure Boot inside encrypted `AFSP`.
* **Stage 2** restores your 100% stock `OBB` region (`0x386000`–`0x6FEFFF`) so normal booting resumes (instead of looping back into the Secure Boot menu on every startup), while `AFSP` permanently keeps Secure Boot disabled.

### What the Flashing Process Looks Like

| 1. The ~$18 CH341A + 1.8V Adapter Kit | 2. Locating the 1.8V `MX25U6473F` SPI Chip |
| :---: | :---: |
| <img src="docs/images/10-deeplens-ch341a-1v8-kit.jpg" alt="CH341A programmer with 1.8V adapter and SOIC8 clip" width="420" /> | <img src="docs/images/07-deeplens-spi-chip-mx25u6473f-location.jpg" alt="MX25U6473F SPI flash chip location on motherboard" width="420" /> |

| 3. SOIC8 Clip Clamped on the Chip (via 1.8V Adapter) | 4. Full Bench Setup Reading & Verifying the 8 MB Dump |
| :---: | :---: |
| <img src="docs/images/11-deeplens-soic8-clip-attached.jpg" alt="SOIC8 test clip attached to MX25U6473F chip" width="420" /> | <img src="docs/images/12-deeplens-flashing-bench-setup.jpg" alt="Full flashing bench setup with laptop and DeepLens board" width="420" /> |

| 5. The Payoff: `Administer Secure Boot` Unlocked | 6. Booting a Standard USB Installer (`Ubuntu 24.04`) |
| :---: | :---: |
| <img src="docs/images/08-deeplens-administer-secure-boot-unlocked.jpg" alt="Unlocked Administer Secure Boot menu" width="420" /> | <img src="docs/images/09-deeplens-boot-manager-usb.jpg" alt="UEFI Boot Manager showing USB installer" width="420" /> |

### The Unlock Flow

0. **Back up the 4MP camera firmware first (recommended before wiping eMMC):** On your running stock DeepLens (Ubuntu 16.04), copy the proprietary camera files onto a USB drive (or pull them later from a local `DeepLens_image_1.3.22.bin` with `--image`):
   ```bash
   bash tools/extract_camera_fw.sh --live --out /media/usb/deeplens_camera_fw
   ```
   *(Creates a portable `deeplens_camera_fw.tar.gz` and verifies SHA-256 checksums. Keep this backup private.)*
1. **Stage 1** (clip onto `MX25U6473F` with 1.8V adapter — double-dumps, patches your own `OBB`, flashes, and SHA-256 verifies):
   ```bash
   python3 tools/deeplens_unlock.py --stage 1 --workdir ./my_deeplens
   ```
2. **Flip the switch:** Unclip and power on. DeepLens boots straight into **`Administer Secure Boot`** — set **`Enforce Secure Boot`** to **`<Disabled>`**, hit **`F10`** to Save & Reset, and confirm **`Secure Boot Status: Disabled`**.
3. **Stage 2** (re-clip — restores only stock `OBB` `0x386000`–`0x6FEFFF` while preserving your unlocked `AFSP` setting):
   ```bash
   python3 tools/deeplens_unlock.py --stage 2 --workdir ./my_deeplens
   ```
4. **Install anything:** Unclip, plug in any **Ubuntu 24.04 / Debian / Proxmox** USB installer, open Boot Manager (`F2`/`Esc` or `sudo systemctl reboot --firmware-setup`), and install natively.

---

## 3 Quick Post-Install Fixes (Ubuntu 24.04 / Linux 6.8+)

Run these once after installing modern Linux to stop boot-time audio driver errors, prevent sleep hangs, and make reboots finish cleanly:

```bash
# 1. Stop boot-time audio driver crash from the onboard TI codec (i2c-10TI3100:00)
echo "blacklist snd_soc_tlv320aic31xx" | sudo tee /etc/modprobe.d/blacklist-deeplens-audio.conf
sudo update-initramfs -u

# 2. Disable sleep/suspend so the board does not hang (BIOS has no ACPI S3 deep sleep)
sudo systemctl mask sleep.target suspend.target hibernate.target hybrid-sleep.target

# 3. Fix reboot and shutdown stalls on Apollo Lake InsydeH2O 1.0.3
sudo sed -i 's/GRUB_CMDLINE_LINUX_DEFAULT="\([^"]*\)"/GRUB_CMDLINE_LINUX_DEFAULT="\1 reboot=pci"/' /etc/default/grub
sudo update-grub
```

> **4MP Camera Note:** Wi-Fi 5, Intel HD 500 Quick Sync (`/dev/dri/renderD128` for Plex/Jellyfin transcoding), eMMC, microSD, USB 3.0, and HDMI all work out of the box on Ubuntu 24.04. The built-in 4MP camera (`GEO Semi Condor 29fe:b00c`) does **not** stream natively on mainline Linux 6.x without its proprietary firmware + a `uvcvideo` patch for GEO Semi's `MUX` GUID. Use `tools/extract_camera_fw.sh` (Step 0 above) to back up your own copy of `/opt/awscam/camera/` before wiping eMMC, or extract it offline with `sudo bash tools/extract_camera_fw.sh --image DeepLens_image_1.3.22.bin`.

---

## Deep-Dive Docs & Tools

* **Full Walkthrough:** [docs/UNLOCK_GUIDE.md](docs/UNLOCK_GUIDE.md) — step-by-step guide, offsets, and flags
* **BIOS Deep Dive:** [docs/BIOS_DEEP_DIVE.md](docs/BIOS_DEEP_DIVE.md) — UEFI GUIDs, disassembly, and TXE/AFSP details
* **Firmware Map:** [docs/FIRMWARE_MAP.md](docs/FIRMWARE_MAP.md) — SPI layout and `MX25U6473F` `SR=0x40` (`QE=1`) warnings
* **Tools:** [tools/deeplens_unlock.py](tools/deeplens_unlock.py) (2-stage unlocker) · [tools/deeplens_obb_patcher.py](tools/deeplens_obb_patcher.py) (offline patcher) · [tools/extract_camera_fw.sh](tools/extract_camera_fw.sh) (camera firmware backup helper) · [install-alpine.sh](install-alpine.sh) / [uninstall.sh](uninstall.sh)
* **Blog Story:** [Reviving an Abandoned AWS DeepLens on Fergatron.org](https://fergatron.org/2026/12/23/reviving-aws-deeplens-4-byte-uefi-secure-boot-unlock/)