"""Package OPD2407-PPS KernelSU module ZIP with strict LF endings and permissions."""
import hashlib
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DIST = ROOT / "dist"

TEXT_FILES = [
    "module.prop",
    "config.sh",
    "customize.sh",
    "service.sh",
    "action.sh",
    "uninstall.sh",
    "ctl.sh",
    "bin/onepps_bridge.sh",
    "sepolicy.rule",
    "ko.sha256",
    "README.md",
    "LICENSE",
    "LICENSES/GPL-2.0-only.txt",
]

BIN_EXEC_FILES = [
    "bin/onepps_ctld",
]

EMPTY_FILES = [
    "skip_mount",
]

EXEC_FILES = {
    "customize.sh",
    "service.sh",
    "action.sh",
    "uninstall.sh",
    "ctl.sh",
    "bin/onepps_bridge.sh",
}

WEB_TEXT_SUFFIXES = {".html", ".css", ".js", ".svg", ".json"}


def read_version() -> str:
    for line in (ROOT / "module.prop").read_text(encoding="utf-8").splitlines():
        if line.startswith("version="):
            return line.split("=", 1)[1].strip()
    raise RuntimeError("version= not found in module.prop")


def add_bytes(zf: zipfile.ZipFile, arcname: str, data: bytes, mode: int):
    zi = zipfile.ZipInfo(arcname, date_time=(2026, 12, 7, 16, 15, 0))
    zi.compress_type = zipfile.ZIP_DEFLATED
    zi.create_system = 3  # Unix
    zi.external_attr = (mode & 0xFFFF) << 16
    zf.writestr(zi, data)


def main():
    DIST.mkdir(parents=True, exist_ok=True)
    version = read_version()
    out_zip = DIST / f"OPD2407-PPS-{version}.zip"

    ko_files = sorted((ROOT / "ko").rglob("*.ko"))
    assert ko_files, "No .ko files found under ko/"

    lib_files = sorted(p for p in (ROOT / "lib").rglob("*.sh") if p.is_file())
    assert lib_files, "No lib/*.sh files found under lib/"

    web_files = sorted(p for p in (ROOT / "webroot").rglob("*") if p.is_file())
    assert web_files, "No webroot files found under webroot/"

    with zipfile.ZipFile(out_zip, "w", compression=zipfile.ZIP_DEFLATED) as zf:
        for rel in TEXT_FILES:
            p = ROOT / rel
            raw = p.read_bytes().replace(b"\r\n", b"\n")
            assert b"\r" not in raw, f"CR found in {rel}"
            mode = 0o100755 if rel in EXEC_FILES else 0o100644
            add_bytes(zf, rel, raw, mode)

        for lf in lib_files:
            rel = lf.relative_to(ROOT).as_posix()
            raw = lf.read_bytes().replace(b"\r\n", b"\n")
            assert b"\r" not in raw, f"CR found in {rel}"
            add_bytes(zf, rel, raw, 0o100644)

        for rel in EMPTY_FILES:
            add_bytes(zf, rel, b"", 0o100644)

        for rel in BIN_EXEC_FILES:
            p = ROOT / rel
            assert p.is_file(), f"Missing required binary: {rel}"
            add_bytes(zf, rel, p.read_bytes(), 0o100755)

        for wf in web_files:
            rel = wf.relative_to(ROOT).as_posix()
            raw = wf.read_bytes()
            if wf.suffix.lower() in WEB_TEXT_SUFFIXES:
                raw = raw.replace(b"\r\n", b"\n")
                assert b"\r" not in raw, f"CR found in {rel}"
            add_bytes(zf, rel, raw, 0o100644)

        for ko in ko_files:
            rel = ko.relative_to(ROOT).as_posix()
            add_bytes(zf, rel, ko.read_bytes(), 0o100644)

    sha256 = hashlib.sha256(out_zip.read_bytes()).hexdigest()
    print(f"Packaged: {out_zip} ({out_zip.stat().st_size} bytes)")
    print(f"SHA256:   {sha256}")

    # Verify ZIP entries
    with zipfile.ZipFile(out_zip, "r") as zf:
        for info in zf.infolist():
            mode = (info.external_attr >> 16) & 0o777
            print(f"  0o{mode:03o}  {info.file_size:6d}  {info.filename}")
            if info.filename.endswith((".sh", ".html", ".css", ".js")) or info.filename == "module.prop":
                data = zf.read(info.filename)
                assert b"\r" not in data, f"CRLF in ZIP entry {info.filename}"


if __name__ == "__main__":
    main()
