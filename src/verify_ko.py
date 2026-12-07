"""Standalone offline ELF / kCFI / relocation / ABI verifier for opd2407_pps_cpa.ko."""
import argparse
import re
import struct
import sys
from pathlib import Path

EXPECTED_VERSIONS = {
    "module_layout": 0xEA759D7F,
    "of_find_node_opts_by_path": 0x748C8EC0,
    "of_find_device_by_node": 0x00C0A572,
    "put_device": 0xC0052169,
    "mutex_lock": 0xD5977BFB,
    "mutex_unlock": 0xED55CABD,
    "_printk": 0x92997ED8,
    "param_ops_int": 0xA3B1EB1D,
}

# Standard ARM64 Linux kernel module relocations (no GOT / TLS relocations)
ALLOWED_RTYPES = {257, 275, 277, 278, 283, 285, 286}


def parse_elf(data: bytes):
    assert data[:4] == b"\x7fELF", "Not an ELF"
    assert data[4] == 2 and data[5] == 1, "Not ELF64 little-endian"
    e_type, e_machine = struct.unpack_from("<HH", data, 16)
    assert e_type == 1, f"Expected ET_REL(1), got {e_type}"
    assert e_machine == 183, f"Expected EM_AARCH64(183), got {e_machine}"
    e_shoff = struct.unpack_from("<Q", data, 40)[0]
    e_shentsize, e_shnum, e_shstrndx = struct.unpack_from("<HHH", data, 58)
    secs = [
        struct.unpack_from("<IIQQQQIIQQ", data, e_shoff + i * e_shentsize)
        for i in range(e_shnum)
    ]
    shstr = data[secs[e_shstrndx][4] : secs[e_shstrndx][4] + secs[e_shstrndx][5]]

    def sname(idx):
        return shstr[idx : shstr.find(b"\x00", idx)].decode("ascii", "replace")

    sec_map = {sname(s[0]): (i, s) for i, s in enumerate(secs)}
    symtab = [s for s in secs if s[1] == 2][0]
    strtab = data[secs[symtab[6]][4] : secs[symtab[6]][4] + secs[symtab[6]][5]]
    syms = []
    for j in range(symtab[5] // symtab[9]):
        st_name, st_info, st_other, st_shndx, st_value, st_size = struct.unpack_from(
            "<IBBHQQ", data, symtab[4] + j * symtab[9]
        )
        nm = strtab[st_name : strtab.find(b"\x00", st_name)].decode("ascii", "replace")
        sec_nm = sname(secs[st_shndx][0]) if st_shndx < len(secs) else f"SHN_{st_shndx}"
        syms.append((nm, st_info, st_shndx, sec_nm, st_value, st_size))
    return secs, sec_map, syms, sname


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "ko",
        nargs="?",
        default=str(
            Path(__file__).resolve().parent.parent
            / "ko"
            / "6.1.157-android14-11-o-ga55e23467c6c"
            / "opd2407_pps_cpa.ko"
        ),
    )
    args = parser.parse_args()
    ko_path = Path(args.ko)
    ko = ko_path.read_bytes()
    secs, sec_map, syms, _ = parse_elf(ko)

    for name in [
        ".text", ".init.text", ".exit.text",
        ".plt", ".init.plt", ".text.ftrace_trampoline",
        ".gnu.linkonce.this_module", "__versions", "__param", ".modinfo",
    ]:
        assert name in sec_map, f"Missing required section {name}"

    _, tm = sec_map[".gnu.linkonce.this_module"]
    assert tm[5] == 0x440, f"this_module size {hex(tm[5])} != 0x440"
    tm_name = ko[tm[4] + 0x18 : tm[4] + 0x50].split(b"\x00", 1)[0].decode("ascii")
    assert tm_name == "opd2407_pps_cpa", f"Unexpected module name {tm_name}"

    _, rtm = sec_map[".rela.gnu.linkonce.this_module"]
    rtm_entries = {}
    for j in range(rtm[5] // rtm[9]):
        r_off, r_info, r_addend = struct.unpack_from("<QQq", ko, rtm[4] + j * rtm[9])
        rtm_entries[r_off] = (syms[r_info >> 32][0], r_info & 0xFFFFFFFF, r_addend)
    assert rtm_entries.get(0x170) == ("init_module", 257, 0)
    assert rtm_entries.get(0x3D8) == ("cleanup_module", 257, 0)

    _, ps = sec_map["__param"]
    assert ps[5] == 0x50, f"__param size {hex(ps[5])} != 0x50"

    _, vs = sec_map["__versions"]
    assert vs[5] % 64 == 0
    my_vers = {}
    for i in range(vs[5] // 64):
        crc = struct.unpack_from("<Q", ko, vs[4] + i * 64)[0]
        nm = ko[vs[4] + i * 64 + 8 : vs[4] + (i + 1) * 64].split(b"\x00", 1)[0].decode("ascii")
        my_vers[nm] = crc
    assert my_vers == EXPECTED_VERSIONS, f"__versions mismatch: {my_vers}"

    undefs = [nm for nm, _, shndx, _, _, _ in syms if shndx == 0 and nm]
    for u in undefs:
        assert u in my_vers, f"Undefined symbol {u} missing from __versions"

    my_rtypes = set()
    for s in secs:
        if s[1] == 4:
            for j in range(s[5] // s[9]):
                _, r_info, _ = struct.unpack_from("<QQq", ko, s[4] + j * s[9])
                my_rtypes.add(r_info & 0xFFFFFFFF)
    extra = my_rtypes - ALLOWED_RTYPES
    assert not extra, f"Unexpected relocation types: {extra}"

    for target, expected_hash in [("init_module", 0x36B1C5A6), ("cleanup_module", 0xA540670C)]:
        matches = [s for s in syms if s[0] == target]
        assert len(matches) == 1
        _, _, _, sec_nm, val, _ = matches[0]
        _, sec = sec_map[sec_nm]
        pre = struct.unpack_from("<I", ko, sec[4] + val - 4)[0]
        assert pre == expected_hash, f"kCFI hash mismatch for {target}: {hex(pre)}"

    # Optional disassembly audit if capstone is installed
    try:
        from capstone import Cs, CS_ARCH_ARM64, CS_MODE_ARM

        md = Cs(CS_ARCH_ARM64, CS_MODE_ARM)
        for sec_nm in [".init.text", ".exit.text", ".text"]:
            _, sec = sec_map[sec_nm]
            data = ko[sec[4] : sec[4] + sec[5]]
            start_off = 4 if sec_nm in (".init.text", ".exit.text") else 0
            for insn in md.disasm(data[start_off:], start_off):
                assert not re.search(r"\b[xw]18\b", insn.op_str), (
                    f"x18 touched at {sec_nm}+0x{insn.address:x}: {insn.mnemonic} {insn.op_str}"
                )
                assert insn.mnemonic not in ("blr", "br", "blraa", "blrab", "braa", "brab"), (
                    f"indirect branch at {sec_nm}+0x{insn.address:x}"
                )
        print("OK: capstone ARM64 disassembly audit passed")
    except ImportError:
        print("NOTE: capstone not installed; skipped optional disassembly audit")

    print(f"ALL CHECKS PASSED: {ko_path} ({len(ko)} bytes)")


if __name__ == "__main__":
    main()
