# AWS DeepLens Revival Kit

**Turn a $10–$35 abandoned AWS DeepLens into an 8 GB x86-64 Linux mini-PC with Intel Quick Sync video transcoding — no coding or hex-editing required.**

> **Download the latest ready-to-use kit:** Grab **`aws-deeplens-revival-kit-v1.0.0.zip`** from the **[Releases page](https://github.com/fergatronanator/aws-deeplens-revival/releases/latest)** — it includes all Windows, Mac, and Linux unlock scripts plus every plain-English guide.

<p align="center">
  <img src="docs/images/02-deeplens-hardware-exterior.jpg" alt="AWS DeepLens hardware unit" width="640" />
</p>

---

## Important: Why There Is No Pre-Made BIOS File to Download

**Every AWS DeepLens has its own unique hardware encryption key baked into its CPU.**

* Because of that key, **you cannot flash someone else's BIOS `.bin` file onto your DeepLens** — doing so will prevent your unit from booting.
* Instead, our scripts **read the BIOS directly off your specific DeepLens**, save a private backup unique to your unit (`stock_backup.bin`), and **build a custom patched BIOS tailored specifically to your DeepLens** by flipping just 4 bytes.
* That way your unique hardware key stays 100% intact, and your DeepLens unlocks cleanly without bricking.

---

## Why Amazon Locked It Down (And Why It's Abandoned Now)

Amazon originally sold the AWS DeepLens (~$249) as a closed, cloud-managed camera running Ubuntu 16.04. In **January 2024**, Amazon shut down the AWS DeepLens service and update servers, leaving thousands of capable Intel x86-64 mini-PCs stuck on outdated software behind a locked UEFI Secure Boot wall that blocks normal Ubuntu, Debian, or Proxmox USB installers.

This kit gives you **two hardware-verified ways** to bring any DeepLens back to life:

| Track | Best For | Extra Hardware Needed | Risk | What You Get |
| :--- | :--- | :--- | :--- | :--- |
| **Track 1: No-Tools Revival** | Fast setup without opening the case | Any **2 GB+ microSD card or USB stick** | **Zero** (eject card to revert) | Modern **Alpine Linux** (or Debian / Void / Devuan) running on top of stock Ubuntu 16.04 |
| **Track 2: Full Permanent Unlock** | Turning it into a real general-purpose Linux mini-PC | **CH341A USB programmer + 1.8V adapter + SOIC-8 clip** (~$15–$18) | Low (automatic double-backup & verification) | **Secure Boot permanently disabled** — install **Ubuntu 24.04, Debian, Proxmox**, or any x86-64 OS straight to the internal 16 GB storage |

---

## Hardware Specs & Raspberry Pi Comparison

Think of a DeepLens as an **x86-64 mini-PC between a Raspberry Pi 3B+ and a Pi 4 on CPU speed, with 8 GB of RAM, built-in 16 GB storage, and Intel Quick Sync hardware video transcoding** — all in a quiet fanless case with power supply included.

| Feature | AWS DeepLens (~$10–$35 used) | Raspberry Pi 4 Model B (8 GB, ~$75+ bare) |
| :--- | :--- | :--- |
| **CPU** | Intel Atom x5-E3930 (Apollo Lake, 2C/2T up to 1.8 GHz, **x86-64**) | Broadcom BCM2711 (4C/4T @ 1.8 GHz, **ARM64**) |
| **RAM** | **8 GB LPDDR4** | 8 GB LPDDR4 |
| **Storage** | **16 GB internal eMMC** + microSD slot | microSD only (sold separately) |
| **Video Transcoding** | **Intel HD Graphics 500 with Quick Sync** (hardware H.264, HEVC 8/10-bit, VP9 — great for **Plex / Jellyfin**) | VideoCore VI (no Intel Quick Sync) |
| **Networking** | Dual-band Wi-Fi 5 + Bluetooth *(no built-in Ethernet jack — add a ~$10 USB-to-Ethernet adapter if you want wired)* | Gigabit Ethernet + Wi-Fi 5 + Bluetooth |
| **Ports** | 2x USB 3.0, 1x USB 2.0, **Micro-HDMI** (smaller than full-size HDMI), 3.5mm audio | 2x USB 3.0, 2x USB 2.0, 2x Micro-HDMI, GPIO |

**Great real-world uses:** Low-power **Plex or Jellyfin** server (with Intel Quick Sync hardware transcoding), Docker host, Pi-hole / AdGuard Home, Home Assistant, Tailscale subnet router, or an always-on Linux box.

---

## Track 1: Zero-Hardware Revival (5 Minutes, No Opening)

Use this track if you do **not** want to open the case or buy a BIOS programmer. Your stock Ubuntu 16.04 stays untouched on internal storage.

* **Step 1:** Boot your DeepLens into its stock Ubuntu 16.04 and open a terminal (or SSH into it).
* **Step 2:** Plug in a **2 GB+ microSD card or USB flash drive**.
* **Step 3:** Download and unzip the kit on the DeepLens:
  ```bash
  wget -O revival.zip https://github.com/fergatronanator/aws-deeplens-revival/releases/latest/download/aws-deeplens-revival-kit-v1.0.0.zip
  unzip revival.zip && cd aws-deeplens-revival-kit-v1.0.0
  ```
* **Step 4:** Find your microSD/USB device name with `lsblk` (for example `/dev/mmcblk2` or `/dev/sda`; the script automatically protects internal eMMC `/dev/mmcblk0`).
* **Step 5:** Run the installer and reboot:
  ```bash
  sudo bash install-alpine.sh --device /dev/mmcblk2
  sudo reboot
  ```
* **Want stock Ubuntu 16.04 back later?** Just unplug the microSD card / USB drive and reboot (or run `sudo bash uninstall.sh`).

---

## Track 2: Full Permanent Unlock (Plain-English Step-by-Step)

This permanently disables Amazon's Secure Boot lock so you can install **Ubuntu 24.04, Debian, Proxmox**, or any standard x86-64 Linux OS straight onto the internal 16 GB storage.

### What You Need Before You Start

* **A Windows, Mac, or Linux computer** to run the unlock script.
* **CH341A USB SPI programmer + SOIC-8 test clip + 1.8V adapter** (~$15–$18 on Amazon/eBay).
  * **CRITICAL SAFETY WARNING:** The DeepLens BIOS chip (`MX25U6473F`) is a **1.8V chip**. You **MUST** use the **1.8V adapter** between the CH341A and the SOIC-8 clip. Plugging a 3.3V CH341A straight into the chip without the 1.8V adapter can permanently damage it.
* **Small Phillips screwdriver** (to open the DeepLens case).
* **Micro-HDMI to HDMI cable** (the DeepLens uses the small **Micro-HDMI** plug, not full-size HDMI).
* **Monitor/TV, USB keyboard, and a 4 GB+ USB flash drive** (for installing your new OS).
* *(Optional)* **USB-to-Ethernet adapter** (~$10) — handy because the DeepLens has Wi-Fi but no built-in Ethernet port.

### Visual Reference: What the Hardware Setup Looks Like

| 1. CH341A + 1.8V Adapter + SOIC-8 Clip | 2. Locating the `MX25U6473F` BIOS Chip |
| :---: | :---: |
| <img src="docs/images/10-deeplens-ch341a-1v8-kit.jpg" alt="CH341A programmer with 1.8V adapter and SOIC8 clip" width="420" /> | <img src="docs/images/07-deeplens-spi-chip-mx25u6473f-location.jpg" alt="MX25U6473F SPI flash chip location on motherboard" width="420" /> |

| 3. Clip Attached (Through 1.8V Adapter) | 4. Full Bench Setup Reading the Chip |
| :---: | :---: |
| <img src="docs/images/11-deeplens-soic8-clip-attached.jpg" alt="SOIC8 test clip attached to MX25U6473F chip" width="420" /> | <img src="docs/images/12-deeplens-flashing-bench-setup.jpg" alt="Full flashing bench setup with laptop and DeepLens board" width="420" /> |

| 5. Payoff: `Administer Secure Boot` Unlocked | 6. Booting a Standard Ubuntu 24.04 USB |
| :---: | :---: |
| <img src="docs/images/08-deeplens-administer-secure-boot-unlocked.jpg" alt="Unlocked Administer Secure Boot menu" width="420" /> | <img src="docs/images/09-deeplens-boot-manager-usb.jpg" alt="UEFI Boot Manager showing USB installer" width="420" /> |

---

### Step 0 (Optional): Back Up Your 4MP Camera Firmware First

If you want to keep a copy of the proprietary camera firmware before wiping the internal storage, run this on your stock DeepLens (Ubuntu 16.04) with a USB drive plugged in:

```bash
bash tools/extract_camera_fw.sh --live --out /media/usb/deeplens_camera_fw
```

---

### Step 1: Download & Unzip the Revival Kit on Your Computer

* Go to the **[Latest Release](https://github.com/fergatronanator/aws-deeplens-revival/releases/latest)** and download **`aws-deeplens-revival-kit-v1.0.0.zip`**.
* Unzip it to an easy folder (like your Desktop or Downloads).

---

### Step 2: Unplug the DeepLens, Open It, and Clip On the 1.8V Programmer

* **UNPLUG the wall power cable** from the DeepLens (and unplug HDMI/USB cables). **Never clip onto a powered-on board.**
* Open the DeepLens case with a small Phillips screwdriver and locate the 8-pin **`MX25U6473F`** BIOS chip (see Photo 2 above).
* **Assemble the programmer in this exact order:**
  * Put the **1.8V adapter** into the **25XX** half of the CH341A green ZIF socket (NOT the 24XX side), with Pin 1 toward the locking lever, and lock the lever down.
  * Attach the SOIC-8 clip ribbon cable to the 1.8V adapter (red wire on Pin 1).
* **Clip onto the BIOS chip:** Clamp the SOIC-8 clip squarely onto the `MX25U6473F` chip with the **red wire on Pin 1** (the corner next to the thick white `L` marking on the board — see Photo 3).
* **Plug the CH341A into a direct USB port** on your computer (avoid unpowered USB hubs).

---

### Step 3: Run First-Time Setup & Test Your Clip Connection

#### On Windows (Guided Menu — Easiest)
* Open the unzipped kit folder -> open **`tools`** -> double-click **`Unlock-DeepLens-Windows.bat`**.
* Choose **`1`** (**First-Time Setup**) — this automatically installs Python 3 and downloads `flashrom.exe` and `Zadig` into `toolsin\`.
* Choose **`2`** (**Open Zadig**) — if this is your first time using a CH341A on Windows:
  * Click **Options -> List All Devices**.
  * Select the CH341A (`USB ID: 1A86 5512`).
  * Pick **`WinUSB`** (or **`libusbK`** if you see USB stall/timeout errors on an AMD PC) and click **Install Driver / Replace Driver**. Close Zadig.
* Choose **`3`** (**Test CH341A Clip Connection**) — safe read-only check.
  * Look for: `Found Macronix flash chip "MX25U6435E/F" (8192 kB, SPI)`.
  * If it does not detect the chip, gently reseat the clip (red wire on Pin 1) and test Option `3` again before moving on.

#### On macOS or Linux (Guided Menu)
* Open Terminal, `cd` into your unzipped kit folder, and run:
  ```bash
  bash tools/unlock-deeplens.sh
  ```
* Choose **`1`** (**First-Time Setup**) to install `python3` and `flashrom`.
* Choose **`2`** (**Test CH341A Clip Connection**) and confirm you see: `Found Macronix flash chip "MX25U6435E/F" (8192 kB, SPI)`.

*(Advanced / Direct CLI users can also run `flashrom -p ch341a_spi -c "MX25U6435E/F"` directly.)*

---

### Step 4: Run Stage 1 (Reads Your Chip & Builds Your Custom Patched BIOS)

**Keep the clip still for ~3 minutes while Stage 1 runs.**

* **Windows:** Choose **`4`** (**Run Stage 1**) in `Unlock-DeepLens-Windows.bat`.
* **macOS / Linux:** Choose **`3`** (**Run Stage 1**) in `unlock-deeplens.sh`.
* *(Or direct CLI: `python3 tools/deeplens_unlock.py --stage 1 --workdir ./my_deeplens_backup`)*

**What Stage 1 automatically does for you:**
* Reads your DeepLens BIOS chip **twice** and checks that both reads match 100% (proving a clean clip connection).
* Saves your unit's unique untouched backup to **`my_deeplens_backup/stock_backup.bin`**.
* Patches **4 bytes** inside *your* backup to create a **custom Stage 1 BIOS specifically for your DeepLens** (leaving your CPU's unique encrypted NVRAM region untouched).
* Flashes your custom Stage 1 BIOS to the chip and reads it back to verify every single byte matches.
* Wait until you see **`STAGE 1 COMPLETE!`**.

---

### Step 5: UNPLUG & UNCLIP Everything, Then Turn Off Secure Boot

* **1. UNPLUG the CH341A programmer** from your computer's USB port.
* **2. COMPLETELY UNCLIP the SOIC-8 test clip** from the DeepLens motherboard. (Never power on the DeepLens while the clip is still attached!)
* **3. PLUG IN** your **Micro-HDMI cable** (to a monitor), **USB keyboard**, and **wall power cable** to the DeepLens.
* Power it on. Thanks to your custom Stage 1 BIOS, it will boot straight into the previously hidden **`Administer Secure Boot`** screen (see Photo 5).
* Use the keyboard arrow keys to change **`Enforce Secure Boot`** from `<Enabled>` to **`<Disabled>`**.
* Press **`F10`** to Save & Reset (`Operation is completed. System will reset!!`).
* Wait for the DeepLens to reboot back to that same screen and **verify the top line says: `Secure Boot Status: Disabled`**.

---

### Step 6: UNPLUG Power, RE-CLIP the Programmer, RE-PLUG USB, and Run Stage 2

Right now, Stage 1 makes the DeepLens open the Secure Boot menu every time it turns on. **Stage 2 puts your original stock startup code back** while leaving your new `Secure Boot Status: Disabled` setting permanently saved inside your DeepLens.

* **1. UNPLUG wall power** from the DeepLens (and unplug HDMI/keyboard if they are in the way).
* **2. RE-CLIP the SOIC-8 clip** (through the **1.8V adapter**) back onto the `MX25U6473F` chip with the **red wire on Pin 1**.
* **3. RE-PLUG the CH341A** into your computer's USB port.
* Run **Stage 2**:
  * **Windows:** Choose **`5`** (**Run Stage 2**) in `Unlock-DeepLens-Windows.bat`.
  * **macOS / Linux:** Choose **`4`** (**Run Stage 2**) in `unlock-deeplens.sh`.
  * *(Or direct CLI: `python3 tools/deeplens_unlock.py --stage 2 --workdir ./my_deeplens_backup`)*
* Wait (~1 minute) until you see **`ALL DONE!`**.

---

### Step 7: UNPLUG & UNCLIP for the Last Time, Close the Case, and Install Any OS

* **1. UNPLUG the CH341A** from your computer.
* **2. UNCLIP the SOIC-8 clip** from the DeepLens board.
* **3. Put the DeepLens case back together.**
* **4. Save your backup forever:** Copy **`my_deeplens_backup/stock_backup.bin`** somewhere safe (like Google Drive or a NAS) — it is unique to your DeepLens.
* **5. Install your new OS:**
  * Flash **Ubuntu 24.04 LTS Server**, **Debian 12**, or **Proxmox** onto a 4 GB+ USB drive using [Rufus](https://rufus.ie/) (Windows) or [BalenaEtcher](https://etcher.balena.io/) (Mac/Linux).
  * Plug the USB installer, Micro-HDMI, keyboard, and wall power into your DeepLens.
  * Repeatedly tap **`F2`** or **`Esc`** right after plugging in power to open the **UEFI Boot Manager** (see Photo 6), choose your USB drive, and install straight to the internal **16 GB eMMC** (`/dev/mmcblk0`).

---

### Step 8: 3 Quick Post-Install Fixes (Ubuntu 24.04 / Linux 6.8+)

After your new Linux OS boots for the first time, run these three commands once so audio errors, sleep hangs, and reboot stalls never bother you:

```bash
# 1. Stop boot-time audio driver crash from the onboard TI codec
echo "blacklist snd_soc_tlv320aic31xx" | sudo tee /etc/modprobe.d/blacklist-deeplens-audio.conf
sudo update-initramfs -u

# 2. Disable sleep/suspend so the board never hangs
sudo systemctl mask sleep.target suspend.target hibernate.target hybrid-sleep.target

# 3. Make reboots and shutdowns finish cleanly on Apollo Lake
sudo sed -i 's/GRUB_CMDLINE_LINUX_DEFAULT="\([^"]*\)"/GRUB_CMDLINE_LINUX_DEFAULT="\1 reboot=pci"/' /etc/default/grub
sudo update-grub
```

> **4MP Camera Note:** Wi-Fi 5, Intel HD 500 Quick Sync (`/dev/dri/renderD128` for Plex/Jellyfin transcoding), 16 GB eMMC, microSD, USB 3.0, and Micro-HDMI all work out of the box on Ubuntu 24.04. The built-in 4MP camera (`GEO Semi Condor 29fe:b00c`) does not stream natively on mainline Linux 6.x without its proprietary firmware and a custom `uvcvideo` patch.

---

## Need an AI Assistant to Walk You Through It Live?

This repo includes **[AGENTS.md](AGENTS.md)** — a built-in safety playbook for AI coding assistants (like **OpenCode**, Claude Code, or OpenBot). Open the unzipped folder in your AI coding tool and say:

> *"Read AGENTS.md and walk me step-by-step through unlocking my AWS DeepLens on this computer."*

---

## More Guides & Technical Docs

* **Full Beginner Walkthrough & Troubleshooting:** [docs/BEGINNER_GUIDE.md](docs/BEGINNER_GUIDE.md)
* **Technical Unlock Guide (Offsets & Flags):** [docs/UNLOCK_GUIDE.md](docs/UNLOCK_GUIDE.md)
* **BIOS Deep Dive (UEFI GUIDs, Disassembly & TXE/AFSP):** [docs/BIOS_DEEP_DIVE.md](docs/BIOS_DEEP_DIVE.md)
* **Firmware & SPI Chip Map (`MX25U6473F`):** [docs/FIRMWARE_MAP.md](docs/FIRMWARE_MAP.md)
* **Scripts:** [tools/Unlock-DeepLens-Windows.bat](tools/Unlock-DeepLens-Windows.bat) · [tools/unlock-deeplens.sh](tools/unlock-deeplens.sh) · [tools/deeplens_unlock.py](tools/deeplens_unlock.py) · [tools/deeplens_obb_patcher.py](tools/deeplens_obb_patcher.py) · [tools/extract_camera_fw.sh](tools/extract_camera_fw.sh) · [install-alpine.sh](install-alpine.sh) · [uninstall.sh](uninstall.sh)
* **Full Story on the Blog:** [Reviving an Abandoned AWS DeepLens on Fergatron.org](https://fergatron.org/2026/12/23/reviving-aws-deeplens-4-byte-uefi-secure-boot-unlock/)
