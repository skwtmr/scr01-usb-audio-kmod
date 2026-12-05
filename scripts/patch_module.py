#!/usr/bin/env python3
"""Verify compiled SCR01 kernel module metadata, struct module layout, and symbol CRCs."""

import struct
import sys
from pathlib import Path

EXPECTED_VERMAGIC = "4.14.186-24165939 SMP preempt mod_unload modversions aarch64"
EXPECTED_MODULE_SIZE = 768
EXPECTED_INIT_OFF = 0x158
EXPECTED_EXIT_OFF = 0x2E8


def parse_symvers(path: Path) -> dict[str, int]:
    symvers: dict[str, int] = {}
    for line in path.read_text(encoding="utf-8", errors="replace").splitlines():
        parts = line.strip().split("\t")
        if len(parts) >= 2:
            symvers[parts[1]] = int(parts[0], 16)
    return symvers


def inspect_ko(ko_path: Path, device_symvers: dict[str, int], extra_exports: dict[str, int]) -> bool:
    data = ko_path.read_bytes()
    e_shoff = struct.unpack_from("<Q", data, 40)[0]
    e_shentsize, e_shnum, e_shstrndx = struct.unpack_from("<HHH", data, 58)
    shstr_off, shstr_size = struct.unpack_from(
        "<QQ", data, e_shoff + e_shstrndx * e_shentsize + 24
    )
    shstr = data[shstr_off : shstr_off + shstr_size]

    secs = []
    for i in range(e_shnum):
        vals = struct.unpack_from("<IIQQQQIIQQ", data, e_shoff + i * e_shentsize)
        name = shstr[vals[0] : shstr.find(b"\x00", vals[0])].decode("ascii", "replace")
        secs.append((i, name, vals))

    ok = True
    modinfo = next((s for s in secs if s[1] == ".modinfo"), None)
    if modinfo is None:
        print(f"[FAIL] {ko_path.name}: missing .modinfo")
        return False
    minfo_bytes = data[modinfo[2][4] : modinfo[2][4] + modinfo[2][5]]
    entries = [x.decode("utf-8", "replace") for x in minfo_bytes.split(b"\x00") if x]
    vermagic = next((e.split("=", 1)[1] for e in entries if e.startswith("vermagic=")), "")
    print(f"=== {ko_path.name} ===")
    print(f"  vermagic: {vermagic}")
    if vermagic != EXPECTED_VERMAGIC:
        print(f"  [FAIL] expected vermagic: {EXPECTED_VERMAGIC}")
        ok = False

    this_mod = next((s for s in secs if s[1] == ".gnu.linkonce.this_module"), None)
    if this_mod is None:
        print("  [FAIL] missing .gnu.linkonce.this_module")
        return False
    mod_idx, _, mod_vals = this_mod
    print(f"  struct module size: {mod_vals[5]} (expected {EXPECTED_MODULE_SIZE})")
    if mod_vals[5] != EXPECTED_MODULE_SIZE:
        print("  [FAIL] struct module size mismatch!")
        ok = False

    symtab = next(s for s in secs if s[1] == ".symtab")
    strtab = secs[symtab[2][6]]
    sym_off, sym_entsize = symtab[2][4], symtab[2][9]
    str_off = strtab[2][4]

    relas = {}
    for _, _, vals in secs:
        if vals[1] == 4 and vals[7] == mod_idx:
            roff, rsize = vals[4], vals[5]
            for off in range(roff, roff + rsize, 24):
                r_offset, r_info, _ = struct.unpack_from("<QQq", data, off)
                sym_idx = r_info >> 32
                st_name = struct.unpack_from("<I", data, sym_off + sym_idx * sym_entsize)[0]
                sname = data[str_off + st_name : data.find(b"\x00", str_off + st_name)].decode()
                relas[sname] = r_offset

    print(f"  init_module offset: {hex(relas.get('init_module', -1))} (expected {hex(EXPECTED_INIT_OFF)})")
    if relas.get("init_module") != EXPECTED_INIT_OFF:
        print("  [FAIL] init_module offset mismatch!")
        ok = False
    if "cleanup_module" in relas:
        print(f"  cleanup_module offset: {hex(relas['cleanup_module'])} (expected {hex(EXPECTED_EXIT_OFF)})")
        if relas["cleanup_module"] != EXPECTED_EXIT_OFF:
            print("  [FAIL] cleanup_module offset mismatch!")
            ok = False

    versions = next((s for s in secs if s[1] == "__versions"), None)
    if versions is None:
        print("  [FAIL] missing __versions section")
        return False
    v_off, v_size = versions[2][4], versions[2][5]
    missing = []
    mismatched = []
    total_syms = 0
    for off in range(0, v_size, 64):
        crc, sym = struct.unpack_from("<Q56s", data, v_off + off)
        sym = sym.split(b"\x00", 1)[0].decode("ascii", "replace")
        if not sym:
            continue
        total_syms += 1
        expected = device_symvers.get(sym, extra_exports.get(sym))
        if expected is None:
            missing.append(sym)
        elif expected != crc:
            mismatched.append((sym, hex(crc), hex(expected)))

    print(f"  __versions symbols: {total_syms}, missing: {len(missing)}, mismatched: {len(mismatched)}")
    if missing:
        print("  [FAIL] missing in Module.symvers:", missing[:15])
        ok = False
    if mismatched:
        print("  [FAIL] CRC mismatched:", mismatched[:15])
        ok = False
    return ok


def main() -> int:
    if len(sys.argv) < 4:
        print("usage: patch_module.py <device.Module.symvers> <extra.Module.symvers_or_none> <ko1> [ko2...]")
        return 2
    dev_symvers = parse_symvers(Path(sys.argv[1]))
    extra_path = Path(sys.argv[2])
    extra_exports = parse_symvers(extra_path) if sys.argv[2] != "none" and extra_path.exists() else {}
    all_ok = True
    for p in sys.argv[3:]:
        if not inspect_ko(Path(p), dev_symvers, extra_exports):
            all_ok = False
    return 0 if all_ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
