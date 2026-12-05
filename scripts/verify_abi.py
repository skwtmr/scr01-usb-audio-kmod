#!/usr/bin/env python3
"""Compare kernel genksyms CRCs from compiled kernel against SCR01 device Module.symvers."""

import struct
import sys
from pathlib import Path


def parse_symvers(path: Path) -> dict[str, int]:
    out: dict[str, int] = {}
    if not path.exists():
        return out
    for line in path.read_text(encoding="utf-8", errors="replace").splitlines():
        parts = line.strip().split("\t")
        if len(parts) >= 2:
            out[parts[1]] = int(parts[0], 16)
    return out


def parse_ko_versions(ko_path: Path) -> list[str]:
    data = ko_path.read_bytes()
    e_shoff = struct.unpack_from("<Q", data, 40)[0]
    e_shentsize, e_shnum, e_shstrndx = struct.unpack_from("<HHH", data, 58)
    shstr_off, shstr_size = struct.unpack_from(
        "<QQ", data, e_shoff + e_shstrndx * e_shentsize + 24
    )
    shstr = data[shstr_off : shstr_off + shstr_size]
    syms = []
    for i in range(e_shnum):
        sh_name, _, _, _, sh_offset, sh_size = struct.unpack_from("<IIQQQQ", data, e_shoff + i * e_shentsize)
        name = shstr[sh_name : shstr.find(b"\x00", sh_name)].decode("ascii", "replace")
        if name == "__versions":
            for off in range(0, sh_size, 64):
                _, sym = struct.unpack_from("<Q56s", data, sh_offset + off)
                s = sym.split(b"\x00", 1)[0].decode("ascii", "replace")
                if s:
                    syms.append(s)
    return syms


def main() -> int:
    if len(sys.argv) < 5:
        print("usage: verify_abi.py <device.Module.symvers> <compiled.Module.symvers> <intermod.Module.symvers> <ko1> [ko2...]")
        return 2
    dev = parse_symvers(Path(sys.argv[1]))
    comp = parse_symvers(Path(sys.argv[2]))
    intermod = parse_symvers(Path(sys.argv[3]))

    imported = sorted({s for ko in sys.argv[4:] for s in parse_ko_versions(Path(ko))})
    matched = []
    mismatched = []
    missing_comp = []
    missing_dev = []
    intermod_syms = []

    for sym in imported:
        if sym in intermod:
            intermod_syms.append(sym)
        elif sym not in dev:
            missing_dev.append(sym)
        elif sym not in comp:
            missing_comp.append(sym)
        elif dev[sym] == comp[sym]:
            matched.append(sym)
        else:
            mismatched.append((sym, hex(dev[sym]), hex(comp[sym])))

    print(f"Imported symbols across modules: {len(imported)}")
    print(f"  ABI CRC MATCHED:        {len(matched)}")
    print(f"  ABI CRC MISMATCHED:     {len(mismatched)}")
    print(f"  Inter-module symbols:   {len(intermod_syms)}")
    print(f"  Not in compiled subset: {len(missing_comp)}")
    print(f"  Missing in device:      {len(missing_dev)}")
    if mismatched:
        print("\nMismatched symbols (device CRC vs compiled CRC):")
        for sym, dc, cc in mismatched:
            print(f"  {sym}: device={dc} compiled={cc}")
    if missing_dev:
        print("\nMissing in device Module.symvers:")
        for sym in missing_dev:
            print(f"  {sym}")

    return 1 if (mismatched or missing_dev) else 0


if __name__ == "__main__":
    raise SystemExit(main())
