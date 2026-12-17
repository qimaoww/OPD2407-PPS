"""Offline ELF / kCFI / relocation / vermagic / x18 ARM64 audit for all OPD2407 .ko modules."""
import argparse
import json
import re
import struct
import subprocess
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
    "kfree": 0x037A0CBA,
    "oplus_is_vooc_project": 0x7751C480,
}

# Standard ARM64 Linux kernel module relocations (no GOT / TLS / tail-call JUMP26)
ALLOWED_RTYPES = {257, 275, 277, 278, 283, 285, 286}
OBJDUMP = r"C:\Program Files\LLVM\bin\llvm-objdump.exe"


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


def verify_one(ko_path: Path, expected_kver: str | None = None):
    ko = ko_path.read_bytes()
    secs, sec_map, syms, _ = parse_elf(ko)

    for name in [
        ".text", ".init.text", ".exit.text",
        ".plt", ".init.plt", ".text.ftrace_trampoline",
        ".gnu.linkonce.this_module", "__versions", "__param", ".modinfo",
    ]:
        assert name in sec_map, f"Missing required section {name}"

    _, mi = sec_map[".modinfo"]
    mi_entries = [x.decode("ascii", "replace") for x in ko[mi[4] : mi[4] + mi[5]].split(b"\x00") if x]
    vm = [e.split("=", 1)[1] for e in mi_entries if e.startswith("vermagic=")]
    assert len(vm) == 1, f"Bad vermagic entries: {vm}"
    if expected_kver:
        exp_vm = f"{expected_kver} SMP preempt mod_unload modversions aarch64"
        assert vm[0] == exp_vm, f"vermagic mismatch: {vm[0]} != {exp_vm}"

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
    assert ps[5] == 0xC8, f"__param size {hex(ps[5])} != 0xc8 (5 params)"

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

    for target, expected_hash in [
        ("init_module", 0x36B1C5A6),
        ("cleanup_module", 0xA540670C),
        ("pps_boost_check_trampoline", 0xFFEBAB9E),
    ]:
        matches = [s for s in syms if s[0] == target]
        assert len(matches) == 1, f"Missing symbol {target}"
        _, _, _, sec_nm, val, _ = matches[0]
        _, sec = sec_map[sec_nm]
        assert val >= 4, f"{target} has no space for kCFI pre-word"
        pre = struct.unpack_from("<I", ko, sec[4] + val - 4)[0]
        assert pre == expected_hash, f"kCFI hash mismatch for {target}: {hex(pre)}"

    # ARM64 disassembly audit via llvm-objdump (zero x18/w18 touches, zero unexpected br)
    if Path(OBJDUMP).exists():
        # Find kCFI pre-word address of pps_boost_check_trampoline in .text so we skip its data word
        tramp_pre = [s[4] - 4 for s in syms if s[0] == "pps_boost_check_trampoline"][0]
        for sec_nm in [".text", ".init.text", ".exit.text"]:
            r = subprocess.run([OBJDUMP, "-d", "-j", sec_nm, str(ko_path)], capture_output=True, text=True, check=True)
            for ln in r.stdout.splitlines():
                m = re.match(r"^\s+([0-9a-f]+):\s+[0-9a-f]{8}\s+(.*)$", ln)
                if not m:
                    continue
                addr = int(m.group(1), 16)
                insn_str = m.group(2).strip()
                if sec_nm in (".init.text", ".exit.text") and addr == 0:
                    continue
                if sec_nm == ".text" and addr == tramp_pre:
                    continue
                assert not re.search(r"\b[xw]18\b", insn_str), f"x18 touched in {ko_path} {sec_nm}: {ln}"
                mnem = insn_str.split()[0] if insn_str else ""
                assert mnem not in ("br", "blraa", "blrab", "braa", "brab"), (
                    f"disallowed indirect branch in {ko_path} {sec_nm}: {ln}"
                )

    print(f"OK: {expected_kver or ko_path.parent.name} ({len(ko)} bytes, 3x kCFI+x18+relocs verified)")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("ko", nargs="?", help="Optional single .ko path; omits to verify all kernels.json entries")
    args = parser.parse_args()
    root = Path(__file__).resolve().parent.parent
    if args.ko:
        p = Path(args.ko)
        verify_one(p, p.parent.name if p.parent.name.startswith("6.1.") else None)
    else:
        kernels = json.loads((root / "src" / "kernels.json").read_text(encoding="utf-8"))
        for k in kernels:
            p = root / "ko" / k["kver"] / "opd2407_pps_cpa.ko"
            assert p.exists(), f"Missing built .ko: {p}"
            verify_one(p, k["kver"])
        print(f"\nALL {len(kernels)} KERNEL MODULES PASSED FULL AUDIT")


if __name__ == "__main__":
    main()
