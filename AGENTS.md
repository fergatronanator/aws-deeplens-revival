# AGENTS.md — AI Agent Playbook for AWS DeepLens Revival

This file is written for AI coding agents (**OpenCode / Big Pickle**, Claude Code, Codex, Pi, OpenBot, etc.) helping a beginner revive an **AWS DeepLens** (`DEEPCAM-MB REV:2.0`, Intel Atom x5 Apollo Lake, 8 GB RAM, 16 GB eMMC, Macronix `MX25U6473F` 1.8V 8 MB SPI).

---

## Non-Negotiable Safety Rules

1. **1.8V Adapter Required:** Before running any `flashrom` command, ask the user to confirm:
   - DeepLens wall power is **UNPLUGGED**.
   - The **1.8V adapter** is installed in the **25XX** half of the CH341A ZIF socket (NOT 24XX), Pin 1 toward the lever.
   - The SOIC-8 clip's **red wire is on Pin 1** (next to the thick white `L` silkscreen on `MX25U6473F`).
2. **Never Cross-Flash Another Unit's Dump:** Each DeepLens seals its `AFSP` NVRAM (`0x6FF000`–`0x7FEFFF`) with a CPU-unique Intel TXE key. Always dump, patch, and flash the user's **own** unit via `tools/deeplens_unlock.py`.
3. **Never Skip Double-Dump or Status Register Check:** Always require two identical back-to-back reads (matching SHA-256) and `Chip status register is 0x40` (`QE=1`) before writing. `tools/deeplens_unlock.py --stage 1` enforces this automatically.
4. **Never Run Stage 2 Prematurely:** Only run `--stage 2` **after** the user has unclipped, booted into `Administer Secure Boot`, changed `Enforce Secure Boot` to `<Disabled>`, pressed `F10`, and confirmed `Secure Boot Status: Disabled` on screen.
5. **Do Not Waste Time on Software-Only BIOS Exploits:** Already verified dead ends on stock `4.13.0-1007-deeplens`:
   - `flashrom -p internal` is blocked in hardware (`BLE=1`, `SMM_BWP=1`, `FLOCKDN=1`).
   - `efivarfs` writes to `SecureBootEnforce` / `AdministerSecureBoot` fail with `EPERM`.
   - UEFI capsules require Amazon's private key.
   - `CVE-2017-16995` eBPF PoCs are rejected by Amazon's hardened BPF verifier.
   - Use **Track 1** (`install-alpine.sh`, no hardware) or **Track 2** (`CH341A + 1.8V`, full unlock).

---

## Guided Agent Workflow

### Step 1: Ask Track & Check Cables
Ask the user:
1. Do they want **Track 1** (no tools, Alpine Linux on microSD/USB in 10 min) or **Track 2** (CH341A + 1.8V clip, full Ubuntu 24.04 / Debian / Proxmox unlock)?
2. Confirm they have a **Micro-HDMI** cable (not full-size HDMI), USB keyboard, and optionally a **USB-to-Ethernet adapter** (DeepLens has no built-in Ethernet jack).

### Step 2: Check & Install Host Dependencies (Track 2)
Detect the user's OS and ensure `python3` (3.8+, stdlib `lzma` only, no pip packages) and `flashrom` are available:
* **Windows:** Run `tools\Unlock-DeepLens-Windows.bat` (Option 1 installs Python via `winget` and downloads `flashrom.exe` + `zadig-2.9.exe` into `tools\bin\`). Have the user bind `VID 1A86 / PID 5512` to `WinUSB` (or `libusbK` if USB stalls on AMD) in Zadig.
* **macOS:** `brew install python3 flashrom` (or run `bash tools/unlock-deeplens.sh`).
* **Linux:** `sudo apt install -y python3 flashrom` (or `dnf`/`pacman`, or run `bash tools/unlock-deeplens.sh`).

### Step 3: Read-Only Chip Probe
Run:
```bash
flashrom -p ch341a_spi -c "MX25U6435E/F"
```
(Use `sudo` on Linux, or `"tools\bin\flashrom.exe"` on Windows.)
* **Success looks like:** `Found Macronix flash chip "MX25U6435E/F" (8192 kB, SPI) on ch341a_spi.`
* **Troubleshooting:**
  * `LIBUSB_TRANSFER_STALL` / `TIMED_OUT`: Have the user unplug CH341A, verify 1.8V adapter is in `25XX` and not shorting, plug into a direct motherboard USB port (not a hub), or switch `WinUSB` -> `libusbK` in Zadig.
  * `No EEPROM/flash device found` or `0x00, 0x00`: Clip misaligned or backwards — verify red wire is on Pin 1 (white `L` silkscreen) and DeepLens power is unplugged.

### Step 4: Stage 1 (Backup + 4-Byte OBB Patch + Flash + Verify)
Once probe succeeds, run:
```bash
python3 tools/deeplens_unlock.py --stage 1 --workdir ./my_deeplens_backup --flashrom <path-to-flashrom>
```
Wait for `STAGE 1 COMPLETE!`, then pause and instruct the user:
1. Unplug CH341A from PC and remove the SOIC-8 clip from the DeepLens.
2. Connect Micro-HDMI, USB keyboard, and wall power.
3. Wait for **`Administer Secure Boot`** -> set **`Enforce Secure Boot`** to **`<Disabled>`** -> press **`F10`**.
4. Confirm the top status line now says **`Secure Boot Status: Disabled`**, then tell you to continue.

### Step 5: Stage 2 (Restore Normal Boot, Keep AFSP Unlocked)
Have the user unplug DeepLens power, re-clip the 1.8V SOIC-8 clip, and confirm. Then run:
```bash
python3 tools/deeplens_unlock.py --stage 2 --workdir ./my_deeplens_backup --flashrom <path-to-flashrom>
```
Remind the user to back up `./my_deeplens_backup/stock_backup.bin` permanently.

### Step 6: Post-Install Linux 6.8+ Fixes (Ubuntu 24.04 / Debian)
After the user installs their modern OS from USB (`F2`/`Esc` -> UEFI Boot Manager), give them these 3 one-liners:
```bash
echo "blacklist snd_soc_tlv320aic31xx" | sudo tee /etc/modprobe.d/blacklist-deeplens-audio.conf && sudo update-initramfs -u
sudo systemctl mask sleep.target suspend.target hibernate.target hybrid-sleep.target
sudo sed -i 's/GRUB_CMDLINE_LINUX_DEFAULT="\([^"]*\)"/GRUB_CMDLINE_LINUX_DEFAULT="\1 reboot=pci"/' /etc/default/grub && sudo update-grub
```