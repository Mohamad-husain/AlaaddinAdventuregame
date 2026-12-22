"""Assemble the downloadable release ZIPs from Godot's exported builds.

Windows: <win-dir> (Godot export folder) + launcher, voice service sources, README, licenses.
macOS:   <mac-zip> (Godot's own .zip export, which keeps Unix permissions) + launcher, README,
         voice service sources, licenses. Existing entries are copied with their original
         permission bits; the .command launcher is added as 0755.

Usage: python -I package_release.py --project <root> --version 1.0.0 --win-dir <dir> --mac-zip <zip> --out <dist>
"""
from __future__ import annotations

import argparse
import hashlib
import stat
import time
import zipfile
from pathlib import Path

WIN_NAME = "Aladdin_Battle_of_Agrabah_Windows_x64"
MAC_NAME = "Aladdin_Battle_of_Agrabah_macOS"
APP_NAME = "Aladdin Battle of Agrabah.app"
WIN_GAME_FILES = (
    "AladdinBattleOfAgrabah.exe",
    "AladdinBattleOfAgrabah.pck",
    "libnobodywho-godot-x86_64-pc-windows-msvc-release.dll",
)
SERVICE_FILES = ("main.py", "stt.py", "requirements.txt")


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


def add_common(z: zipfile.ZipFile, root: Path, prefix: str, windows: bool) -> None:
    conv = crlf if windows else lf
    for name in SERVICE_FILES:
        add_bytes(z, f"{prefix}voice/service/{name}", conv((root / "backend" / name).read_text(encoding="utf-8")))
    add_bytes(z, f"{prefix}LICENSES/NobodyWho-EUPL-1.2.txt", conv((root / "addons/nobodywho/LICENSE").read_text(encoding="utf-8")))
    add_bytes(z, f"{prefix}LICENSES/Skranji-OFL.txt", conv((root / "assets/fonts/OFL-Skranji.txt").read_text(encoding="utf-8")))
    add_bytes(z, f"{prefix}LICENSES/THIRD_PARTY.txt", conv((root / "docs/ASSET_CREDITS.md").read_text(encoding="utf-8")))


def build_windows(root: Path, version: str, win_dir: Path, out: Path) -> Path:
    target = out / f"{WIN_NAME}.zip"
    rel = root / "tools/release/windows"
    prefix = f"{WIN_NAME}/"
    with zipfile.ZipFile(target, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as z:
        for name in WIN_GAME_FILES:
            path = win_dir / name
            if not path.is_file():
                raise SystemExit(f"missing exported file: {path}")
            add_bytes(z, prefix + name, path.read_bytes(), 0o755 if name.endswith((".exe", ".dll")) else 0o644)
        extra = sorted(p.name for p in win_dir.iterdir() if p.name not in WIN_GAME_FILES)
        if extra:
            raise SystemExit(f"unexpected files in the Windows export folder, check them first: {extra}")
        add_bytes(z, prefix + "Play_With_Voice.bat", crlf((rel / "Play_With_Voice.bat").read_text(encoding="utf-8")))
        add_bytes(z, prefix + "voice/start_with_voice.ps1", crlf((rel / "voice/start_with_voice.ps1").read_text(encoding="utf-8")))
        add_bytes(z, prefix + "README.txt", crlf((rel / "README.txt").read_text(encoding="utf-8").replace("{VERSION}", version)))
        add_common(z, root, prefix, windows=True)
    return target


def build_macos(root: Path, version: str, mac_zip: Path, out: Path) -> Path:
    target = out / f"{MAC_NAME}.zip"
    rel = root / "tools/release/macos"
    with zipfile.ZipFile(mac_zip) as src, zipfile.ZipFile(target, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as z:
        apps = {n.split("/")[0] for n in src.namelist() if n.split("/")[0].endswith(".app")}
        if len(apps) != 1:
            raise SystemExit(f"expected one .app in {mac_zip}, found {apps}")
        # Godot names the bundle after the project ("Aladdin- Battle of Agrabah.app", the colon
        # made filesystem-safe). Renaming the outer folder does not affect the code signature.
        old_app = apps.pop()
        for info in src.infolist():
            name = APP_NAME + info.filename[len(old_app):] if info.filename.startswith(old_app) else info.filename
            new = zipfile.ZipInfo(name, date_time=info.date_time)
            new.create_system = 3
            new.external_attr = info.external_attr
            new.compress_type = zipfile.ZIP_STORED if info.is_dir() else zipfile.ZIP_DEFLATED
            z.writestr(new, b"" if info.is_dir() else src.read(info))
        add_bytes(z, "Start with Voice.command", lf((rel / "Start with Voice.command").read_text(encoding="utf-8")), 0o755)
        add_bytes(z, "README.txt", lf((rel / "README.txt").read_text(encoding="utf-8").replace("{VERSION}", version)))
        add_common(z, root, "", windows=False)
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
    ap.add_argument("--mac-zip", type=Path)
    ap.add_argument("--out", required=True, type=Path)
    a = ap.parse_args()
    a.out.mkdir(parents=True, exist_ok=True)
    built = []
    if a.win_dir:
        built.append(build_windows(a.project, a.version, a.win_dir, a.out))
    if a.mac_zip:
        built.append(build_macos(a.project, a.version, a.mac_zip, a.out))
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
