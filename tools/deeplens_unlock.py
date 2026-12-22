#!/usr/bin/env python3
"""
AWS DeepLens 1-Command Interactive Secure Boot Unlocker (Track 2)
Wraps flashrom + deeplens_obb_patcher.py into a safe, guided 2-stage flow:
  Stage 1: Double-dumps your own unit's 8 MB MX25U6473F chip (verifies matching SHA-256
           and Status Register 0x40), patches ONLY OBB (4 bytes total across BdsDxe +
           VariableRuntimeDxe), flashes & SHA-256 verifies it.
  Stage 2: After you disable Enforce Secure Boot in UEFI and reset, restores ONLY the
           stock OBB region (0x386000-0x6fefff) while leaving AFSP (0x6ff000-0x7fefff)
           100% untouched so Secure Boot stays Disabled permanently and normal boot works.
"""
import argparse
import hashlib
import pathlib
import shutil
import subprocess
import sys

SCRIPT_DIR = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(SCRIPT_DIR))
import deeplens_obb_patcher as patcher

CHIP = "MX25U6435E/F"
PROG = "ch341a_spi"


def sha256_file(p: pathlib.Path) -> str:
    return hashlib.sha256(p.read_bytes()).hexdigest()


def run_fr(flashrom_bin: str, args: list[str], check: bool = True) -> subprocess.CompletedProcess:
    cmd = [flashrom_bin, "-p", PROG, "-c", CHIP] + args
    print(f"  > {' '.join(cmd)}")
    return subprocess.run(cmd, check=check)


def probe_chip(flashrom_bin: str) -> None:
    print("\n[Probe] Checking CH341A + 1.8V adapter + MX25U6473F (0xC2 0x2537)...")
    res = subprocess.run([flashrom_bin, "-p", PROG, "-c", CHIP, "-VV"], capture_output=True, text=True)
    out = res.stdout + "\n" + res.stderr
    if "Found Macronix flash chip" not in out:
        print("ERROR: Chip not detected cleanly. Check 1.8V adapter (25XX slot) and SOIC-8 pin 1 dot.")
        sys.exit(1)
    for line in out.splitlines():
        if "Chip status register is" in line or "Found Macronix" in line:
            print(" ", line.strip())
    if "Chip status register is 0x40" not in out:
        print("WARNING: Status Register is NOT 0x40 (QE=1). Do not proceed until QE=1 is confirmed.")


def stage1(flashrom_bin: str, workdir: pathlib.Path) -> None:
    workdir.mkdir(parents=True, exist_ok=True)
    b1 = workdir / "stock_backup.bin"
    b2 = workdir / "stock_backup_check.bin"
    patched = workdir / "unlocked_stage1.bin"
    ver = workdir / "stage1_verify.bin"

    probe_chip(flashrom_bin)

    print("\n[Stage 1.1] Reading your DeepLens SPI chip twice to verify a noise-free connection...")
    run_fr(flashrom_bin, ["-r", str(b1)])
    run_fr(flashrom_bin, ["-r", str(b2)])
    h1, h2 = sha256_file(b1), sha256_file(b2)
    print(f"  Read 1 SHA-256: {h1}")
    print(f"  Read 2 SHA-256: {h2}")
    if h1 != h2:
        sys.exit("ERROR: Back-to-back reads did not match! Reseat the SOIC-8 clip and retry.")
    b2.unlink(missing_ok=True)
    print("  Clean match! Stock backup saved to:", b1)

    print("\n[Stage 1.2] Patching OBB (4 bytes: BdsDxe+0x24ff8 & VariableRuntimeDxe+0x79e3)...")
    patcher.patch_bios(b1, patched)

    print("\n[Stage 1.3] Flashing patched BIOS and running independent SHA-256 readback...")
    run_fr(flashrom_bin, ["-w", str(patched)])
    run_fr(flashrom_bin, ["-r", str(ver)])
    if sha256_file(patched) != sha256_file(ver):
        sys.exit("ERROR: Post-flash SHA-256 mismatch! Keep the clip steady and re-run Stage 1.")
    ver.unlink(missing_ok=True)

    print("\n" + "=" * 72)
    print("STAGE 1 COMPLETE! Next steps on your DeepLens:")
    print("  1. Unclip the SOIC-8 clip completely.")
    print("  2. Plug in HDMI, USB keyboard, and power.")
    print("  3. It will boot directly into 'Administer Secure Boot'.")
    print("  4. Change 'Enforce Secure Boot' from <Enabled> to <Disabled>.")
    print("  5. Press F10 to Save & Reset. Confirm 'Secure Boot Status: Disabled'.")
    print("  6. Unplug power, clip back on, and run Stage 2:")
    print(f"       python3 {pathlib.Path(__file__).name} --stage 2 --workdir \"{workdir}\"")
    print("=" * 72)


def stage2(flashrom_bin: str, workdir: pathlib.Path) -> None:
    stock = workdir / "stock_backup.bin"
    if not stock.exists():
        sys.exit(f"ERROR: Missing {stock}. Run --stage 1 first.")

    probe_chip(flashrom_bin)

    layout = workdir / "obb_only.txt"
    layout.write_bytes(b"00386000:006fefff obb\n")

    print("\n[Stage 2] Restoring ONLY stock OBB (0x386000-0x6fefff) while keeping AFSP untouched...")
    run_fr(flashrom_bin, ["-l", str(layout), "-i", "obb", "-w", str(stock)])

    print("\n" + "=" * 72)
    print("ALL DONE! Your AWS DeepLens is now permanently unlocked:")
    print("  - Stock UEFI boot flow restored (no more Administer Secure Boot loop)")
    print("  - Secure Boot Status remains Disabled in live AFSP NVRAM")
    print("  - Unclip, plug in any Ubuntu 24.04 / Debian / Proxmox USB, and boot!")
    print("=" * 72)


def main() -> None:
    ap = argparse.ArgumentParser(description="AWS DeepLens 2-Stage Secure Boot Unlocker (CH341A + 1.8V)")
    ap.add_argument("--stage", type=int, choices=[1, 2], required=True, help="1 = backup+patch+flash, 2 = restore stock OBB")
    ap.add_argument("--workdir", type=pathlib.Path, default=pathlib.Path("./deeplens_work"), help="Folder for backups and temp files")
    ap.add_argument("--flashrom", default=shutil.which("flashrom") or "flashrom", help="Path to flashrom binary")
    args = ap.parse_args()

    if args.stage == 1:
        stage1(args.flashrom, args.workdir)
    else:
        stage2(args.flashrom, args.workdir)


if __name__ == "__main__":
    main()
