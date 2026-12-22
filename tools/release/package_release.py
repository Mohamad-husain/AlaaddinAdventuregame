"""Assemble the downloadable release ZIPs and SHA256SUMS.txt.

Windows: <win-dir> (Godot export folder) + the packaged voice runtime (<win-voice>, built by
         voice/build_voice_runtime.py) in voice/genie-voice/, README, licenses. Players start
         only AladdinBattleOfAgrabah.exe; the game starts the voice runtime itself.
macOS:   assembled, signed and validated on macOS by macos/package_macos.py (GitHub Actions,
         .github/workflows/macos-release.yml). Pass the finished ZIP with --mac-package to add
         it to dist/ and SHA256SUMS.txt unchanged.

Usage: python -I package_release.py --project <root> --version 1.0.1 --win-dir <dir> --win-voice <dir> [--mac-package <zip>] --out <dist>
"""
from __future__ import annotations

import argparse
import hashlib
import shutil
import stat
import time
import zipfile
from pathlib import Path

WIN_NAME = "Aladdin_Battle_of_Agrabah_Windows_x64"
MAC_NAME = "Aladdin_Battle_of_Agrabah_macOS"
WIN_GAME_FILES = (
    "AladdinBattleOfAgrabah.exe",
    "AladdinBattleOfAgrabah.pck",
    "libnobodywho-godot-x86_64-pc-windows-msvc-release.dll",
)


def crlf(text: str) -> bytes:
    return text.replace("\r\n", "\n").replace("\n", "\r\n").encode("utf-8")


def lf(text: str) -> bytes:
    return text.replace("\r\n", "\n").encode("utf-8")


def add_bytes(z: zipfile.ZipFile, name: str, data: bytes, mode: int = 0o644) -> None:
    info = zipfile.ZipInfo(name, date_time=time.localtime()[:6])
    info.create_system = 3  # Unix, so external_attr permission bits are honoured
    info.external_attr = (stat.S_IFREG | mode) << 16
    info.compress_type = zipfile.ZIP_DEFLATED
    z.writestr(info, data)


def add_licenses(z: zipfile.ZipFile, root: Path, prefix: str, conv) -> None:
    add_bytes(z, f"{prefix}LICENSES/NobodyWho-EUPL-1.2.txt", conv((root / "addons/nobodywho/LICENSE").read_text(encoding="utf-8")))
    add_bytes(z, f"{prefix}LICENSES/Skranji-OFL.txt", conv((root / "assets/fonts/OFL-Skranji.txt").read_text(encoding="utf-8")))
    add_bytes(z, f"{prefix}LICENSES/THIRD_PARTY.txt", conv((root / "docs/ASSET_CREDITS.md").read_text(encoding="utf-8")))


def add_tree(z: zipfile.ZipFile, src: Path, dest_prefix: str) -> int:
    count = 0
    for path in sorted(src.rglob("*")):
        if path.is_file():
            rel = path.relative_to(src).as_posix()
            mode = 0o755 if path.suffix.lower() in (".exe", ".dll", ".pyd") else 0o644
            add_bytes(z, dest_prefix + rel, path.read_bytes(), mode)
            count += 1
    return count


def build_windows(root: Path, version: str, win_dir: Path, voice_dir: Path, out: Path) -> Path:
    target = out / f"{WIN_NAME}.zip"
    rel = root / "tools/release/windows"
    prefix = f"{WIN_NAME}/"
    runtime = voice_dir / "genie-voice.exe"
    if not runtime.is_file() or not (voice_dir / "_internal").is_dir():
        raise SystemExit(f"missing packaged voice runtime in {voice_dir} (run voice/build_voice_runtime.py)")
    licenses = voice_dir.parent / "genie-voice-LICENSES"
    if not licenses.is_dir():
        raise SystemExit(f"missing voice runtime licences in {licenses}")
    with zipfile.ZipFile(target, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as z:
        for name in WIN_GAME_FILES:
            path = win_dir / name
            if not path.is_file():
                raise SystemExit(f"missing exported file: {path}")
            add_bytes(z, prefix + name, path.read_bytes(), 0o755 if name.endswith((".exe", ".dll")) else 0o644)
        extra = sorted(p.name for p in win_dir.iterdir() if p.name not in WIN_GAME_FILES)
        if extra:
            raise SystemExit(f"unexpected files in the Windows export folder, check them first: {extra}")
        n = add_tree(z, voice_dir, prefix + "voice/genie-voice/")
        add_tree(z, licenses, prefix + "LICENSES/voice-runtime/")
        add_bytes(z, prefix + "README.txt", crlf((rel / "README.txt").read_text(encoding="utf-8").replace("{VERSION}", version)))
        add_licenses(z, root, prefix, crlf)
    print(f"Windows: {n} voice runtime files bundled")
    return target


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--project", required=True, type=Path)
    ap.add_argument("--version", required=True)
    ap.add_argument("--win-dir", type=Path)
    ap.add_argument("--win-voice", type=Path, help="build/voice-runtime/dist/genie-voice")
    ap.add_argument("--mac-package", type=Path, help="finished macOS ZIP from macos/package_macos.py (CI)")
    ap.add_argument("--out", required=True, type=Path)
    a = ap.parse_args()
    a.out.mkdir(parents=True, exist_ok=True)
    built = []
    if a.win_dir:
        if not a.win_voice:
            raise SystemExit("--win-voice is required: the Windows package must include the voice runtime")
        built.append(build_windows(a.project, a.version, a.win_dir, a.win_voice, a.out))
    if a.mac_package:
        with zipfile.ZipFile(a.mac_package) as z:
            names = z.namelist()
        if not any("/Contents/Resources/voice/arm64/genie-voice/genie-voice" in n for n in names) or \
                not any("/Contents/Resources/voice/x86_64/genie-voice/genie-voice" in n for n in names):
            raise SystemExit("the macOS package lacks a native voice runtime for arm64 and x86_64")
        target = a.out / f"{MAC_NAME}.zip"
        if a.mac_package.resolve() != target.resolve():
            shutil.copyfile(a.mac_package, target)
        built.append(target)
    sums = a.out / "SHA256SUMS.txt"
    existing = {}
    if sums.exists():
        for line in sums.read_text(encoding="utf-8").splitlines():
            if line.strip():
                digest, name = line.split(None, 1)
                existing[name.strip()] = digest
    for path in built:
        existing[path.name] = sha256(path)
    sums.write_text("".join(f"{d}  {n}\n" for n, d in sorted(existing.items()) if (a.out / n).exists()), encoding="utf-8", newline="\n")
    for path in built:
        print(f"{path.name}  {path.stat().st_size} bytes  sha256 {existing[path.name]}")


if __name__ == "__main__":
    main()
