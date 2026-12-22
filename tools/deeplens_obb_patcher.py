#!/usr/bin/env python3
"""
AWS DeepLens OBB Patcher (Hardware-Verified Track 2)
Patches ONLY two 2-byte return instructions inside the owner's own 8 MB SPI dump:
  1. BdsDxe+0x24ff8:             8a c3 (mov al, bl) -> b0 01 (mov al, 1)  [unhides Administer Secure Boot UI]
  2. VariableRuntimeDxe+0x79e3:  8a c3 (mov al, bl) -> b0 01 (mov al, 1)  [allows saving Enforce Secure Boot = Disabled]
Preserves per-unit Intel TXE AFSP keys and fixes all UEFI FFS/section headers and checksums.
"""
import argparse
import hashlib
import lzma
import pathlib
import struct
import sys

SPI_SIZE = 8 * 1024 * 1024
FFS_OFF = 0x386078
LZMA_SEC_OFF = 0x3860A8
LZMA_DATA_OFF = 0x3860C0
AFSP_START = 0x6FF000
LZMA_GUID = bytes.fromhex("98584eee143959429d6edc7bd79403cf")

PATCHES = [
    (
        "BdsDxe+0x24ff8 (unhide Administer Secure Boot UI)",
        bytes.fromhex("40387c24400fb6db0f44df8ac3488b5c24504883c4305fc3"),
        bytes.fromhex("40387c24400fb6db0f44dfb001488b5c24504883c4305fc3"),
        11,
    ),
    (
        "VariableRuntimeDxe+0x79e3 (allow saving SecureBootEnforce)",
        bytes.fromhex("ba010000000fb6c33aca0f44c28ad88ac34883c4605bc3"),
        bytes.fromhex("ba010000000fb6c33aca0f44c28ad8b0014883c4605bc3"),
        15,
    ),
]


def ffs_header_checksum(hdr24: bytes) -> int:
    return (-sum(hdr24[0:16]) - sum(hdr24[18:23])) & 0xFF


def patch_bios(in_path: pathlib.Path, out_path: pathlib.Path) -> None:
    raw = bytearray(in_path.read_bytes())
    if len(raw) != SPI_SIZE:
        sys.exit(f"Error: Expected 8 MB (8,388,608 bytes), got {len(raw)} bytes.")

    if raw[0x10:0x14] != b"\x5a\xa5\xf0\x0f":
        sys.exit("Error: Missing Intel Flash Descriptor signature at 0x10.")

    if raw[LZMA_SEC_OFF + 4 : LZMA_SEC_OFF + 20] != LZMA_GUID:
        sys.exit(f"Error: Expected LZMA Guided Section GUID at 0x{LZMA_SEC_OFF:x}.")

    old_sec_size = int.from_bytes(raw[LZMA_SEC_OFF : LZMA_SEC_OFF + 3], "little")
    old_ffs_size = int.from_bytes(raw[FFS_OFF + 20 : FFS_OFF + 23], "little")
    old_lzma = bytes(raw[LZMA_DATA_OFF : LZMA_SEC_OFF + old_sec_size])

    print(f"[1/5] Input SHA-256:  {hashlib.sha256(raw).hexdigest()}")
    print(f"[2/5] Decompressing OBB LZMA ({len(old_lzma)} bytes)...")
    decomp = bytearray(lzma.decompress(old_lzma))
    print(f"      Decompressed size: {len(decomp)} bytes")

    applied = []
    print("[3/5] Applying 2-byte OBB patches...")
    for label, pat_before, pat_after, rel_off in PATCHES:
        count = decomp.count(pat_before)
        if count != 1:
            sys.exit(f"Error: Expected 1 match for {label}, found {count}.")
        pos = decomp.find(pat_before)
        patch_off = pos + rel_off
        decomp[pos : pos + len(pat_before)] = pat_after
        applied.append((label, patch_off))
        print(f"      Patched {label} at decomp+0x{patch_off:06x}: 8a c3 -> b0 01")

    print("[4/5] Recompressing OBB with standard UEFI LZMA1 (props=0x5d, dict=16MB)...")
    filters = [{"id": lzma.FILTER_LZMA1, "dict_size": 0x1000000, "lc": 3, "lp": 0, "pb": 2}]
    alone = lzma.compress(bytes(decomp), format=lzma.FORMAT_ALONE, filters=filters)
    new_lzma = alone[:5] + struct.pack("<Q", len(decomp)) + alone[13:]

    new_sec_size = 0x18 + len(new_lzma)
    new_ffs_size = (LZMA_SEC_OFF - FFS_OFF) + new_sec_size
    new_ffs_end = FFS_OFF + new_ffs_size

    if new_ffs_end > AFSP_START:
        sys.exit(f"Error: Recompressed OBB (end 0x{new_ffs_end:x}) overlaps AFSP at 0x{AFSP_START:x}!")

    print(f"      Old LZMA: {len(old_lzma)} bytes | New LZMA: {len(new_lzma)} bytes | End: 0x{new_ffs_end:06x}")

    old_ffs_end = FFS_OFF + old_ffs_size
    clear_end = max(old_ffs_end, new_ffs_end)
    raw[LZMA_DATA_OFF:clear_end] = b"\xff" * (clear_end - LZMA_DATA_OFF)
    raw[LZMA_DATA_OFF : LZMA_DATA_OFF + len(new_lzma)] = new_lzma

    raw[LZMA_SEC_OFF : LZMA_SEC_OFF + 3] = new_sec_size.to_bytes(3, "little")
    raw[FFS_OFF + 20 : FFS_OFF + 23] = new_ffs_size.to_bytes(3, "little")
    raw[FFS_OFF + 16] = ffs_header_checksum(bytes(raw[FFS_OFF : FFS_OFF + 24]))

    print("[5/5] Self-verifying patched image...")
    verify_lzma = bytes(raw[LZMA_DATA_OFF : LZMA_SEC_OFF + new_sec_size])
    assert verify_lzma[:5] == b"\x5d\x00\x00\x00\x01", "Unexpected LZMA props/dict header!"
    assert struct.unpack("<Q", verify_lzma[5:13])[0] == len(decomp), "Header uncompressed size mismatch!"
    verify_decomp = lzma.decompress(verify_lzma[:5] + b"\xff" * 8 + verify_lzma[13:])
    assert verify_decomp == bytes(decomp), "Decompressed content mismatch!"
    for label, patch_off in applied:
        assert verify_decomp[patch_off : patch_off + 2] == b"\xb0\x01", f"Missing patch for {label}!"
    assert raw[FFS_OFF + 16] == ffs_header_checksum(bytes(raw[FFS_OFF : FFS_OFF + 24])), "FFS checksum mismatch!"

    out_path.write_bytes(raw)
    print(f"      Output SHA-256: {hashlib.sha256(raw).hexdigest()}")
    print(f"      Saved verified patched BIOS to: {out_path}")


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description="Patch AWS DeepLens OBB to unlock Administer Secure Boot.")
    ap.add_argument("input_bin", type=pathlib.Path, help="Your own 8 MB DeepLens stock BIOS backup")
    ap.add_argument("output_bin", type=pathlib.Path, help="Output path for patched 8 MB BIOS")
    args = ap.parse_args()
    patch_bios(args.input_bin, args.output_bin)
