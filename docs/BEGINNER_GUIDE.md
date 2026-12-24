# The Complete Beginner's Guide to Reviving an AWS DeepLens

**Turn an $8–$35 abandoned AWS DeepLens into an 8 GB x86-64 Linux mini-PC, even if you have never installed Python or touched a BIOS programmer before.**

![AWS DeepLens Hardware](images/02-deeplens-hardware-exterior.jpg)

---

## What Even Is an AWS DeepLens?

Before we dive in, here is what this little box actually was: Amazon launched the **AWS DeepLens** for ~$249 as a developer camera for running live computer-vision AI models at the edge (using AWS Greengrass and SageMaker). Underneath the camera lens, Amazon packed a surprisingly capable **fanless x86-64 mini-PC** (Intel Atom x5, **8 GB RAM**, 16 GB internal storage, Intel Quick Sync video transcoding, dual-band Wi-Fi, 3 USB ports, and a Micro-HDMI port—note there is **no built-in Ethernet jack**, so grab a cheap ~$10 **USB-to-Ethernet adapter** if you want wired networking without messing with Wi-Fi).

When Amazon shut down the DeepLens cloud service in **January 2024**, thousands of these cameras ended up in thrift stores and on eBay for **$8–$35**—stuck on end-of-life Ubuntu 16.04 behind a locked BIOS.

---

## 1. The Story: From an $8 Thrift Store Find to a 4-Byte Breakthrough

In **April**, I spotted an AWS DeepLens sitting on a shelf at a **Deseret Industries thrift store for $8**. Inside that compact fanless box was an Intel Atom x5 x86-64 CPU, **8 GB of RAM**, 16 GB of internal storage, dual-band Wi-Fi, three USB ports, micro-HDMI, and Intel Quick Sync hardware video transcoding. In an economy where a bare 8 GB Raspberry Pi kit easily costs $90–$120+, this looked like an unbeatable homelab bargain.

Then I turned it on and hit the wall:
* Amazon retired the AWS DeepLens cloud service in **January 2024**, leaving every device stranded on **Ubuntu 16.04** (end-of-life since 2021).
* The UEFI Secure Boot menu was hidden and locked to **Amazon's own signing keys**. Plugging in a normal Ubuntu or Debian USB installer immediately failed with *"blocked by the current security policy."*
* People online had been asking Amazon for an official unlock for years and got ignored, with only vague hints that early prototype units had been unlocked.

### The First Attempts (And the Brick)
Early on, I tried using web-based AI chat tools, BIOS map utilities, and manually hex-editing the AWS signing certificate out of the BIOS dump. I flashed that modified file back to the chip—and **bricked Unit #1 completely**.

I bought a second DeepLens (**Unit #2**) and tried copying Unit #2's working BIOS straight onto Unit #1. **It still refused to boot.** Rather than risk losing a second board, I flashed Unit #2 back to stock and shelved the project.

### December: Cracking It Together with Better AI
Fast forward to **December**. With stronger AI coding and reverse-engineering models, we sat down and actually disassembled the firmware instead of guessing:

1. **Why copying Unit #2's BIOS onto Unit #1 failed:** Every DeepLens has a 1 MB encrypted NVRAM region (`AFSP`, at `0x6FF000`–`0x7FEFFF`) sealed with that specific CPU's unique **Intel TXE hardware key**. Cross-flashing another unit's BIOS makes Intel TXE reject the boot (`0x0049` fault). Every unit must keep its own `AFSP`!
2. **Why a software-only unlock is a dead end:** We tested every possible no-hardware shortcut on a live stock DeepLens:
   * Internal BIOS flashing (`flashrom -p internal`) is locked in silicon (`BLE=1`, `SMM_BWP=1`, `FLOCKDN=1`).
   * Writing `SecureBootEnforce` from Linux (`efivarfs`) is refused by the firmware (`EPERM`).
   * UEFI capsule updates require Amazon's private signing key.
   * Even classic Linux 4.13 kernel eBPF exploits (`CVE-2017-16995`) were blocked by Amazon's hardened BPF verifier.
   * **Verdict:** The cheap ~$15 CH341A + 1.8V BIOS clip is the only reliable way to permanently unlock Secure Boot.
3. **The 4-Byte Breakthrough:** Intel Boot Guard on Apollo Lake verifies the early boot block (`IBB`), **but does not block patching the compressed main UEFI driver volume (`OBB`, `0x386000`–`0x6FEFFF`)**. Inside `OBB`, InsydeH2O hides the Secure Boot menu behind just **two 2-byte checks** (`BdsDxe+0x24ff8` and `VariableRuntimeDxe+0x79e3`). Flipping those **4 bytes** (`8a c3` -> `b0 01`) boots the DeepLens straight into the hidden **`Administer Secure Boot`** screen so the DeepLens's *own* firmware can legally disable Secure Boot inside its encrypted `AFSP`. Then a quick Stage 2 restores your 100% stock `OBB` while keeping Secure Boot permanently off.

---

## 2. Why Bother? DeepLens vs. Raspberry Pi in Today's Economy

| Feature | AWS DeepLens (~$8–$35 used) | Raspberry Pi 4 / 5 (8 GB, ~$90–$120+ kit) |
| :--- | :--- | :--- |
| **Architecture** | **x86-64** (runs every normal PC Linux app & Docker image) | ARM64 |
| **RAM** | **8 GB LPDDR4** | 8 GB LPDDR4X |
| **Built-In Storage** | **16 GB internal eMMC** + microSD slot | None included (buy SD/NVMe separately) |
| **Video Transcoding** | **Intel Quick Sync** (H.264 / HEVC / VP9 for Plex & Jellyfin) | Limited hardware transcoding |
| **Case & Power Supply** | **Included** (fanless metal/plastic chassis + 5V PSU) | Sold separately |
| **Best Uses** | Plex/Jellyfin, Docker, Pi-hole, Home Assistant, Tailscale | General SBC & GPIO projects |

---

## 3. Pick Your Track (10 Minutes vs. 15 Minutes)

```mermaid
flowchart TD
    A["Got an AWS DeepLens ($8-$35)"] --> B{"Want to open the case & buy a ~$15 USB clip?"}
    B -->|"No (Zero tools, zero risk)"| C["Track 1: Alpine Linux via microSD/USB (10 min)"]
    B -->|"Yes (Full Ubuntu 24.04 / Debian / Proxmox)"| D["Track 2: CH341A + 1.8V Clip Unlock (15 min)"]
    C --> E["Modern Linux userspace; pull SD card anytime to revert"]
    D --> F["Stage 1: Backup + 4-byte patch -> Disable Secure Boot"]
    F --> G["Stage 2: Restore stock OBB -> Install ANY x86-64 OS"]
```

| Feature | Track 1: Zero-Hardware (`pivot_root`) | Track 2: Full BIOS Unlock (CH341A + 1.8V) |
| :--- | :---: | :---: |
| **Extra hardware to buy** | None (any 2 GB+ microSD or USB stick) | CH341A + **1.8V adapter** + SOIC-8 clip (~$12–$18) |
| **Open the case?** | No | Yes (4 screws) |
| **Brick risk** | Zero (unplug card to revert) | Very low (script double-backs up & verifies everything) |
| **OS you can run** | Alpine Linux 3.25+, Devuan, Void | **Ubuntu 24.04 LTS, Debian 12/13, Proxmox, Arch, Windows** |
| **Linux kernel** | Stock 4.13 | **Modern Linux 6.8+** |

---

## 4. Track 1: Zero-Tools Revival (No Programmer, Zero Risk)

Want to try your DeepLens tonight without buying anything or opening the case?

### What You Need
* Your DeepLens + power cable
* A **micro-HDMI to HDMI** cable/adapter + monitor
* A USB keyboard and mouse
* Any **2 GB+ microSD card** or USB flash drive (will be erased)

### Steps
1. **Boot stock DeepLens:** Plug in HDMI, keyboard, mouse, and power. Let it boot to the stock Ubuntu 16.04 desktop.
2. **Connect to Wi-Fi:** Click the Wi-Fi icon in the top-right corner and join your home network.
3. **Open a Terminal:** Press `Ctrl + Alt + T`.
4. **Download this kit:**
   ```bash
   wget -O revival.zip https://github.com/fergatronanator/aws-deeplens-revival/archive/refs/heads/main.zip
   unzip revival.zip && cd aws-deeplens-revival-main
   ```
5. **Plug in your microSD card** (into the DeepLens microSD slot) and check its device name (`lsblk` — usually `/dev/mmcblk2` for microSD or `/dev/sda` for USB).
6. **Install Alpine Linux onto the card:**
   ```bash
   sudo bash install-alpine.sh --device /dev/mmcblk2
   sudo reboot
   ```
7. **Done!** Your DeepLens now boots straight into modern Alpine Linux. Pull the microSD card out anytime to fall right back to stock Ubuntu 16.04.

---

## 5. Track 2: Full Secure Boot Unlock (Beginner Step-by-Step)

**No Python, no Git, and no command-line experience required.** Our guided launcher scripts handle installing tools, double-checking your backup, patching the exact 4 bytes, and verifying the flash automatically.

### Step 1: What to Buy (~$12–$18 Total)
Search Amazon, AliExpress, or eBay for **"CH341A programmer kit with 1.8V adapter and SOIC8 clip"**.

> **CRITICAL SAFETY RULE: YOU MUST USE THE 1.8V ADAPTER.**
> The DeepLens BIOS chip (`MX25U6473F`) is strictly **1.8 volts**. Clipping a bare 3.3V/5V CH341A onto it without the 1.8V adapter can permanently damage the chip or motherboard!

![CH341A programmer with 1.8V adapter and SOIC-8 clip](images/10-deeplens-ch341a-1v8-kit.jpg)

You will also need:
* A **Windows, Mac, or Linux** computer (to run the unlock script)
* A **Micro-HDMI to HDMI** cable/adapter (note: the DeepLens uses the smaller Micro-HDMI port, not full-size HDMI—double-check the connector before ordering!) + monitor + USB keyboard
* *(Optional but recommended)* A cheap **USB-to-Ethernet adapter** (~$10) — the DeepLens has no built-in Ethernet jack, so a USB dongle lets you plug straight into wired networking without setting up Wi-Fi
* A **4 GB+ USB thumb drive** (for installing Ubuntu 24.04 / Debian / Proxmox afterward)

---

### Step 2: Open the DeepLens & Locate the BIOS Chip
1. **Unplug wall power** from the DeepLens completely (never clip on while powered!).
2. Remove the screws on the bottom/back of the DeepLens case and lift the cover off.
3. Find the 8-pin **Macronix `MX25U6473F`** SPI flash chip on the motherboard (right beside the thick white **`L`** silkscreen marking Pin 1):

![MX25U6473F SPI flash chip location](images/07-deeplens-spi-chip-mx25u6473f-location.jpg)

4. **Assemble the programmer in this exact order:**
   * Seat the **1.8V adapter** into the **25XX half** of the CH341A ZIF socket (NOT the 24XX half), with Pin 1 facing the metal lever, and lock the lever down.
   * Plug the **SOIC-8 clip ribbon** onto the 1.8V adapter with the **red wire on Pin 1**.
   * Clamp the SOIC-8 clip squarely onto the `MX25U6473F` chip with the **red wire aligned to Pin 1** (the dot / thick white `L` silkscreen).

| Clamping the SOIC-8 Clip | Full Bench Setup |
| :---: | :---: |
| ![SOIC-8 clip attached](images/11-deeplens-soic8-clip-attached.jpg) | ![Full bench setup](images/12-deeplens-flashing-bench-setup.jpg) |

---

### Step 3: Download the Revival Kit (No Git Needed)
1. On your Windows, Mac, or Linux computer, go to **[github.com/fergatronanator/aws-deeplens-revival](https://github.com/fergatronanator/aws-deeplens-revival)**.
2. Click the green **Code** button -> **Download ZIP**.
3. **Unzip** the folder somewhere easy to find (like your Desktop or Downloads).

---

### Step 4A: Run the Guided Unlocker on **Windows** (Double-Click!)
You do **not** need Python, `flashrom`, or Zadig installed beforehand.

1. Open the unzipped `aws-deeplens-revival-main` folder, open **`tools`**, and double-click **`Unlock-DeepLens-Windows.bat`**.
2. Choose **`1` (First-Time Setup)**:
   * Automatically installs Python 3 via `winget` if missing.
   * Automatically downloads Windows `flashrom.exe` and `zadig-2.9.exe` into `tools\bin\`.
   * *(If Python was freshly installed, close and double-click the `.bat` file once more so Windows refreshes PATH.)*
3. Plug your CH341A into a **direct motherboard USB port** (avoid unpowered USB hubs).
4. Choose **`2` (Open Zadig)** to install the USB driver (first time only):
   * In Zadig, click **Options -> List All Devices**.
   * Pick **`USB UART-LPT`** or **`CH341A`** (check that USB ID says **`1A86 5512`**).
   * Select **`WinUSB`** (or **`libusbK`** if you later see USB timeout/stall errors on an AMD PC) and click **Install Driver / Replace Driver**. Close Zadig.
5. Choose **`3` (Test CH341A Clip Connection)**:
   * Wait ~2 seconds and confirm it prints: `Found Macronix flash chip "MX25U6435E/F" (8192 kB, SPI)`.
   * If not, see the Troubleshooting table below before moving on!
6. Choose **`4` (Run Stage 1)**:
   * Keep the clip completely still (~3 minutes).
   * The script reads your chip **twice** to prove a noise-free backup (`my_deeplens_backup\stock_backup.bin`), patches only the 4 bytes in `OBB`, flashes it, and reads it back to verify SHA-256!

---

### Step 4B: Run the Guided Unlocker on **macOS or Linux**
1. Open **Terminal**, `cd` into your unzipped `aws-deeplens-revival-main` folder, and run:
   ```bash
   bash tools/unlock-deeplens.sh
   ```
2. Choose **`1` (First-Time Setup)** to install `python3` and `flashrom` automatically (uses Homebrew on macOS, or `apt`/`dnf`/`pacman`/`zypper` on Linux).
3. Plug your CH341A into a direct USB port and choose **`2` (Test CH341A Clip Connection)** until it prints `Found Macronix flash chip "MX25U6435E/F" (8192 kB, SPI)`.
4. Choose **`3` (Run Stage 1)** and keep the clip still (~3 minutes) until Stage 1 finishes and verifies.

---

### Step 5: Flip Secure Boot Off Inside the DeepLens BIOS
1. **Unplug the CH341A from your PC** and **completely remove the SOIC-8 clip** from the DeepLens motherboard.
2. Plug **micro-HDMI**, a **USB keyboard**, and **wall power** into your DeepLens.
3. It will boot straight into the previously hidden **`Administer Secure Boot`** screen:

![Administer Secure Boot Unlocked](images/08-deeplens-administer-secure-boot-unlocked.jpg)

4. Use the arrow keys to change **`Enforce Secure Boot`** from `<Enabled>` to **`<Disabled>`**.
5. Press **`F10`** to Save & Reset (`Operation is completed. System will reset!!`).
6. Wait for it to reboot back to that screen and confirm the top line says **`Secure Boot Status: Disabled`**.

---

### Step 6: Run Stage 2 (Restore Normal Boot Forever)
Right now, Stage 1's 4-byte patch makes the DeepLens open `Administer Secure Boot` on every boot. Stage 2 restores your 100% stock `OBB` while leaving `AFSP` untouched so Secure Boot stays **Disabled permanently**.

1. **Unplug wall power** from the DeepLens and clamp the 1.8V SOIC-8 clip back onto `MX25U6473F`.
2. Plug the CH341A back into your PC and run **Stage 2**:
   * **Windows:** Choose **`5` (Run Stage 2)** in `Unlock-DeepLens-Windows.bat`.
   * **macOS / Linux:** Choose **`4` (Run Stage 2)** in `unlock-deeplens.sh`.
3. Once Stage 2 says **`ALL DONE!`**, unplug the CH341A, remove the clip, and close the case!
4. **Keep `my_deeplens_backup/stock_backup.bin` safe forever** (copy it to Google Drive or another folder — it is unique to your unit's CPU!).

---

### Step 7: Install Any Modern OS (Ubuntu 24.04 / Debian / Proxmox)
1. Download **Ubuntu 24.04 LTS Server** (or Debian 12 / Proxmox) ISO on your PC.
2. Flash it to a 4 GB+ USB stick using **[Rufus](https://rufus.ie/)** (Windows) or **[BalenaEtcher](https://etcher.balena.io/)** (Mac/Linux).
3. Plug the USB stick, HDMI, keyboard, and power into your DeepLens and repeatedly tap **`F2`** or **`Esc`** at power-on to open the **UEFI Boot Manager**:

![UEFI Boot Manager with USB Installer](images/09-deeplens-boot-manager-usb.jpg)

4. Pick your USB drive and install directly to the internal **16 GB eMMC** (`/dev/mmcblk0`)!

### Step 8: 3 Quick Post-Install Fixes (Ubuntu 24.04 / Linux 6.8+)
Run these once after your new OS boots to prevent an onboard audio driver crash, sleep hangs, and reboot stalls:
```bash
# 1. Stop boot-time audio codec Oops
echo "blacklist snd_soc_tlv320aic31xx" | sudo tee /etc/modprobe.d/blacklist-deeplens-audio.conf
sudo update-initramfs -u

# 2. Prevent s2idle suspend hangs
sudo systemctl mask sleep.target suspend.target hibernate.target hybrid-sleep.target

# 3. Make reboots finish cleanly
sudo sed -i 's/GRUB_CMDLINE_LINUX_DEFAULT="\([^"]*\)"/GRUB_CMDLINE_LINUX_DEFAULT="\1 reboot=pci"/' /etc/default/grub
sudo update-grub
```

---

## 6. Beginner Troubleshooting Cheat Sheet

| Symptom | Most Likely Cause | Quick Fix |
| :--- | :--- | :--- |
| **`LIBUSB_TRANSFER_STALL` or `TIMED_OUT`** | Clip/1.8V adapter shorting VCC, USB hub issue, or `WinUSB` quirk on AMD | Unplug CH341A, reseat 1.8V adapter in **25XX** slot + clip on Pin 1, plug into a **direct motherboard USB port**, or switch `WinUSB` -> **`libusbK`** in Zadig. |
| **`No EEPROM/flash device found` or `0x00, 0x00`** | Clip not touching all 8 pins squarely or backwards | Check red wire is on **Pin 1** (white `L` silkscreen), gently wiggle/re-clamp clip, and make sure DeepLens wall power is unplugged. |
| **Back-to-back read SHA-256 mismatch** | Loose clip contact | Do **not** flash! Re-clamp the clip cleanly and re-run Stage 1 until both reads match 100%. |
| **`python` opens Microsoft Store on Windows** | Windows Store app execution alias | Use `Unlock-DeepLens-Windows.bat` (Option 1), which skips the Store stub and installs real Python 3 via `winget`. |
| **DeepLens won't boot after flashing someone else's `.bin`** | Cross-flashed `AFSP` region | Never flash another unit's backup! Always patch your own `stock_backup.bin`. |
---

## 7. Want an AI Agent (OpenCode / Big Pickle) to Guide You Live?

If you use **[OpenCode](https://opencode.ai/)** (even with free models like **Big Pickle**), Claude Code, or OpenBot, this repo includes a built-in **[AGENTS.md](../AGENTS.md)** safety playbook!

1. Open the unzipped `aws-deeplens-revival` folder in OpenCode.
2. Paste this prompt:
   > *"Read AGENTS.md and walk me step-by-step through unlocking my AWS DeepLens on this computer. Check my OS, help me install flashrom/Python if needed, probe my CH341A 1.8V clip first, and pause between Stage 1 and Stage 2."*
3. The agent will follow every safety check automatically (1.8V warning, double-dump SHA-256 verification, and never skipping the Secure Boot Status: Disabled confirmation).