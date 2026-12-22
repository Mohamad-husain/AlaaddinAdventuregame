"""Assemble the macOS release ZIP (runs on macOS only: needs ditto, codesign, lipo, otool).

  python3 package_macos.py --project <root> --version 1.0.1 --godot-zip <Godot macOS export .zip>
         --runtime-arm64 <genie-voice dir> --runtime-x86_64 <genie-voice dir>
         --licenses-arm64 <dir> --licenses-x86_64 <dir> --out <dist>

1. Extracts Godot's universal export (ditto keeps permissions and symlinks).
2. Puts the two native voice runtimes (built on an Apple silicon and an Intel runner by
   voice/build_voice_runtime.py) into the app: Contents/Resources/voice/<arm64|x86_64>/genie-voice/.
   Every Mach-O file must contain the right architecture; Windows files are refused.
3. Raises the app's minimum macOS version if a runtime needs a newer one, so macOS itself
   refuses an unsupported system instead of voice failing later.
4. Signs (ad hoc, no Apple ID): every Mach-O of the runtimes, then the app with the microphone
   entitlement. It keeps the hardened-runtime flag if Godot's signature had it.
   Gatekeeper still asks the player to confirm the first launch (the app is not notarized);
   nothing here bypasses that or the microphone permission prompt.
5. Verifies the signature (codesign --verify --deep --strict) and Info.plist (microphone usage
   text, version), then writes <out>/Aladdin_Battle_of_Agrabah_macOS.zip with ditto.
"""
from __future__ import annotations

import argparse
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

APP_NAME = "Aladdin Battle of Agrabah.app"
ZIP_NAME = "Aladdin_Battle_of_Agrabah_macOS.zip"
ARCHES = ("arm64", "x86_64")


def run(cmd, **kw) -> str:
    print("+", " ".join(str(c) for c in cmd), flush=True)
    return subprocess.run([str(c) for c in cmd], check=True, capture_output=True, text=True, **kw).stdout


def is_macho(p: Path) -> bool:
    if p.is_symlink() or not p.is_file():
        return False
    with p.open("rb") as f:
        magic = f.read(4)
    return magic in (b"\xcf\xfa\xed\xfe", b"\xce\xfa\xed\xfe", b"\xca\xfe\xba\xbe", b"\xfe\xed\xfa\xcf", b"\xfe\xed\xfa\xce")


def parse_min_macos(otool_l: str) -> tuple[int, ...]:
    """Minimum macOS from `otool -l` output: LC_BUILD_VERSION minos / LC_VERSION_MIN_MACOSX version."""
    cmd = ""
    found: list[tuple[int, ...]] = []
    for line in otool_l.splitlines():
        line = line.strip()
        if line.startswith("cmd "):
            cmd = line.split()[1]
        elif (cmd == "LC_BUILD_VERSION" and line.startswith("minos ")) or \
                (cmd == "LC_VERSION_MIN_MACOSX" and line.startswith("version ")):
            found.append(tuple(int(x) for x in line.split()[1].split(".")))
    return max(found) if found else (0,)


def min_macos(p: Path, arch: str) -> tuple[int, ...]:
    return parse_min_macos(run(["otool", "-arch", arch, "-l", p]))


def vstr(v: tuple[int, ...]) -> str:
    return ".".join(str(x) for x in (v + (0, 0))[:2])


def main() -> int:
    if sys.platform != "darwin":
        raise SystemExit("package_macos.py must run on macOS (codesign, ditto, lipo).")
    ap = argparse.ArgumentParser()
    ap.add_argument("--project", required=True, type=Path)
    ap.add_argument("--version", required=True)
    ap.add_argument("--godot-zip", required=True, type=Path)
    for a in ARCHES:
        ap.add_argument(f"--runtime-{a}", required=True, type=Path)
        ap.add_argument(f"--licenses-{a}", required=True, type=Path)
    ap.add_argument("--out", required=True, type=Path)
    args = ap.parse_args()
    root = args.project.resolve()
    work = Path(tempfile.mkdtemp(prefix="aladdin-mac-"))
    stage = work / "stage"
    stage.mkdir()
    run(["ditto", "-x", "-k", args.godot_zip, work / "export"])
    apps = list((work / "export").glob("*.app"))
    if len(apps) != 1:
        raise SystemExit(f"expected one .app in {args.godot_zip}, found {apps}")
    app = stage / APP_NAME
    run(["ditto", apps[0], app])  # the outer folder name is not part of the signature

    info_path = app / "Contents/Info.plist"
    info = plistlib.loads(info_path.read_bytes())
    main_exe = app / "Contents/MacOS" / info["CFBundleExecutable"]
    if set(run(["lipo", "-archs", main_exe]).split()) != set(ARCHES):
        raise SystemExit(f"the game executable is not universal: {run(['lipo', '-archs', main_exe])}")
    if not info.get("NSMicrophoneUsageDescription"):
        raise SystemExit("Info.plist lacks NSMicrophoneUsageDescription")
    if info.get("CFBundleShortVersionString") != args.version:
        raise SystemExit(f"Info.plist version {info.get('CFBundleShortVersionString')} != {args.version}")

    # 2. native voice runtimes
    need_min: dict[str, tuple[int, ...]] = {}
    for arch in ARCHES:
        src = getattr(args, f"runtime_{arch}")
        exe = src / "genie-voice"
        if not exe.is_file():
            raise SystemExit(f"missing {exe}")
        dest = app / "Contents/Resources/voice" / arch / "genie-voice"
        dest.parent.mkdir(parents=True, exist_ok=True)
        run(["ditto", src, dest])
        bad = [p for p in dest.rglob("*") if p.suffix.lower() in (".exe", ".dll", ".pyd")]
        if bad:
            raise SystemExit(f"Windows files inside the {arch} runtime: {bad[:5]}")
        machos = [p for p in dest.rglob("*") if is_macho(p)]
        worst: tuple[int, ...] = (0,)
        for m in machos:
            archs = set(run(["lipo", "-archs", m]).split())
            if arch not in archs:
                raise SystemExit(f"{m} lacks {arch} (has {archs})")
            worst = max(worst, min_macos(m, arch))
        need_min[arch] = worst
        (dest / "genie-voice").chmod(0o755)
        print(f"{arch}: {len(machos)} Mach-O files, needs macOS {vstr(worst)}+")

    # 3. minimum macOS version
    by_arch = dict(info.get("LSMinimumSystemVersionByArchitecture", {}))
    changed = False
    for arch in ARCHES:
        cur = tuple(int(x) for x in str(by_arch.get(arch, info.get("LSMinimumSystemVersion", "10.13"))).split("."))
        if need_min[arch] > cur:
            by_arch[arch] = vstr(need_min[arch])
            changed = True
    if changed:
        info["LSMinimumSystemVersionByArchitecture"] = by_arch
        info["LSMinimumSystemVersion"] = min(by_arch.values(), key=lambda s: tuple(int(x) for x in s.split(".")))
        info_path.write_bytes(plistlib.dumps(info))
    print("minimum macOS:", info.get("LSMinimumSystemVersionByArchitecture", info.get("LSMinimumSystemVersion")))

    # 4. signing (ad hoc)
    before = subprocess.run(["codesign", "-d", "--verbose=2", app], capture_output=True, text=True).stderr
    hardened = "runtime" in (re.search(r"flags=0x[0-9a-f]+\(([^)]*)\)", before) or [None, ""])[1]
    for arch in ARCHES:
        dest = app / "Contents/Resources/voice" / arch / "genie-voice"
        machos = sorted((p for p in dest.rglob("*") if is_macho(p)), key=lambda p: p.name == "genie-voice")
        for m in machos:  # libraries first, the program last
            run(["codesign", "--force", "--sign", "-", "--timestamp=none", m])
    ent = work / "entitlements.plist"
    ent.write_bytes(plistlib.dumps({
        "com.apple.security.device.audio-input": True,
        "com.apple.security.cs.disable-library-validation": True,
    }))
    cmd = ["codesign", "--force", "--sign", "-", "--timestamp=none", "--entitlements", ent]
    if hardened:
        cmd += ["--options", "runtime"]
    run(cmd + [app])
    run(["codesign", "--verify", "--deep", "--strict", "--verbose=2", app])
    print(subprocess.run(["codesign", "-d", "--entitlements", "-", "--verbose=2", app], capture_output=True, text=True).stderr)

    # 5. README, licences, ZIP
    readme = (root / "tools/release/macos/README.txt").read_text(encoding="utf-8").replace("{VERSION}", args.version)
    (stage / "README.txt").write_text(readme, encoding="utf-8")
    lic = stage / "LICENSES"
    lic.mkdir()
    shutil.copyfile(root / "addons/nobodywho/LICENSE", lic / "NobodyWho-EUPL-1.2.txt")
    shutil.copyfile(root / "assets/fonts/OFL-Skranji.txt", lic / "Skranji-OFL.txt")
    shutil.copyfile(root / "docs/ASSET_CREDITS.md", lic / "THIRD_PARTY.txt")
    for arch in ARCHES:
        run(["ditto", getattr(args, f"licenses_{arch}"), lic / "voice-runtime" / arch])
    args.out.mkdir(parents=True, exist_ok=True)
    target = args.out / ZIP_NAME
    if target.exists():
        target.unlink()
    run(["ditto", "-c", "-k", "--sequesterRsrc", stage, target])
    print(f"{target} {target.stat().st_size} bytes")
    import hashlib
    import json

    h = hashlib.sha256()
    with target.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    final = plistlib.loads(info_path.read_bytes())
    mins = final.get("LSMinimumSystemVersionByArchitecture") or {a: final.get("LSMinimumSystemVersion") for a in ARCHES}
    (args.out / "macos-release-info.json").write_text(json.dumps({
        "file": ZIP_NAME, "bytes": target.stat().st_size, "sha256": h.hexdigest(), "version": args.version,
        "min_macos": {"arm64": mins.get("arm64"), "x86_64": mins.get("x86_64")},
        "runtime_needs": {a: vstr(need_min[a]) for a in ARCHES},
    }, indent=1), encoding="utf-8")
    shutil.rmtree(work, ignore_errors=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
