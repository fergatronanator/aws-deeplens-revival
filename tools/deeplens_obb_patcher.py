#!/usr/bin/env python3
"""
AWS DeepLens OBB Patcher (Experimental Track 2)
Patches ONLY BdsDxe+0x24ff8 (8a c3 -> b0 01) inside the owner's own 8 MB SPI dump
to unhide the 'Administer Secure Boot' menu in UEFI Front Page, while preserving
per-unit Intel TXE AFSP keys and fixing all UEFI FFS/section headers and checksums.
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

# Exact instruction context around BdsDxe+0x24ff8 (mov al, bl -> mov al, 1)
PATTERN_BEFORE = bytes.fromhex("40387c24400fb6db0f44df8ac3488b5c24504883c4305fc3")
PATTERN_AFTER  = bytes.fromhex("40387c24400fb6db0f44dfb001488b5c24504883c4305fc3")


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

    count = decomp.count(PATTERN_BEFORE)
    if count != 1:
        sys.exit(f"Error: Expected exactly 1 match for BdsDxe AdministerSecureBoot check, found {count}.")

    pos = decomp.find(PATTERN_BEFORE)
    patch_off = pos + 11  # offset of 8a c3
    print(f"[3/5] Patching BdsDxe at decomp+0x{patch_off:06x}: 8a c3 (mov al, bl) -> b0 01 (mov al, 1)")
    decomp[pos : pos + len(PATTERN_BEFORE)] = PATTERN_AFTER

    print("[4/5] Recompressing OBB with standard UEFI LZMA1 (props=0x5d, dict=16MB)...")
    filters = [{"id": lzma.FILTER_LZMA1, "dict_size": 0x1000000, "lc": 3, "lp": 0, "pb": 2}]
    alone = lzma.compress(bytes(decomp), format=lzma.FORMAT_ALONE, filters=filters)
    # Write exact uncompressed size in 13-byte UEFI LZMA1 header (required by EDK2 LzmaDecompress GetInfo)
    new_lzma = alone[:5] + struct.pack("<Q", len(decomp)) + alone[13:]

    new_sec_size = 0x18 + len(new_lzma)
    new_ffs_size = (LZMA_SEC_OFF - FFS_OFF) + new_sec_size
    new_ffs_end = FFS_OFF + new_ffs_size

    if new_ffs_end > AFSP_START:
        sys.exit(f"Error: Recompressed OBB (end 0x{new_ffs_end:x}) overlaps AFSP at 0x{AFSP_START:x}!")

    print(f"      Old LZMA: {len(old_lzma)} bytes | New LZMA: {len(new_lzma)} bytes | End: 0x{new_ffs_end:06x}")

    # Clear old FFS body up to max(old_end, new_end) with 0xFF
    old_ffs_end = FFS_OFF + old_ffs_size
    clear_end = max(old_ffs_end, new_ffs_end)
    raw[LZMA_DATA_OFF:clear_end] = b"\xff" * (clear_end - LZMA_DATA_OFF)

    # Write new LZMA stream
    raw[LZMA_DATA_OFF : LZMA_DATA_OFF + len(new_lzma)] = new_lzma

    # Update LZMA Guided Section 3-byte size
    raw[LZMA_SEC_OFF : LZMA_SEC_OFF + 3] = new_sec_size.to_bytes(3, "little")

    # Update FFS 3-byte size and recompute FFS header checksum (data_chk remains 0xAA)
    raw[FFS_OFF + 20 : FFS_OFF + 23] = new_ffs_size.to_bytes(3, "little")
    raw[FFS_OFF + 16] = ffs_header_checksum(bytes(raw[FFS_OFF : FFS_OFF + 24]))

    # Self-verify before writing
    print("[5/5] Self-verifying patched image...")
    verify_lzma = bytes(raw[LZMA_DATA_OFF : LZMA_SEC_OFF + new_sec_size])
    assert verify_lzma[:5] == b"\x5d\x00\x00\x00\x01", "Unexpected LZMA props/dict header!"
    assert struct.unpack("<Q", verify_lzma[5:13])[0] == len(decomp), "Header uncompressed size mismatch!"
    verify_decomp = lzma.decompress(verify_lzma[:5] + b"\xff" * 8 + verify_lzma[13:])
    assert len(verify_decomp) == len(decomp), "Decompressed length mismatch!"
    assert verify_decomp == bytes(decomp), "Decompressed content mismatch!"
    assert verify_decomp[patch_off : patch_off + 2] == b"\xb0\x01", "Patch bytes missing!"
    assert raw[FFS_OFF + 16] == ffs_header_checksum(bytes(raw[FFS_OFF : FFS_OFF + 24])), "FFS checksum mismatch!"

    out_path.write_bytes(raw)
    print(f"      Output SHA-256: {hashlib.sha256(raw).hexdigest()}")
    print(f"      Saved verified patched BIOS to: {out_path}")


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description="Patch AWS DeepLens OBB to unhide Administer Secure Boot.")
    ap.add_argument("input_bin", type=pathlib.Path, help="Your own 8 MB DeepLens stock BIOS backup")
    ap.add_argument("output_bin", type=pathlib.Path, help="Output path for patched 8 MB BIOS")
    args = ap.parse_args()
    patch_bios(args.input_bin, args.output_bin)
