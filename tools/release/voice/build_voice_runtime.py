"""Builds the self-contained voice runtime (genie-voice) for the platform it runs on.

  python build_voice_runtime.py --python <CPython 3.12 executable> [--out build/voice-runtime]

1. creates an isolated virtual environment (never the system Python) and installs the exact
   versions from requirements-build.txt;
2. runs PyInstaller in one-directory mode (genie_voice.spec);
3. runs the built program's --self-test (every native library loads: CTranslate2, ONNX
   Runtime + the Silero VAD model, PyAV, tokenizers, TLS) and fails the build otherwise;
4. collects the third-party licence files of everything bundled into LICENSES/.

Output: <out>/dist/genie-voice/ (the program plus its _internal/ folder) and
<out>/dist/genie-voice-LICENSES/. Run it natively: Windows x64, macOS arm64, macOS x86_64.
"""

from __future__ import annotations

import argparse
import json
import os
import platform
import shutil
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]


def run(cmd, **kw):
    print("+", " ".join(str(c) for c in cmd), flush=True)
    subprocess.run([str(c) for c in cmd], check=True, **kw)


def venv_python(venv: Path) -> Path:
    return venv / ("Scripts/python.exe" if os.name == "nt" else "bin/python")


def bundled_modules(work: Path, app_dir: Path) -> set[str]:
    """Top-level module names PyInstaller actually put into the runtime."""
    import ast

    names: set[str] = set()
    for toc in work.rglob("PYZ-*.toc"):
        for entry in ast.literal_eval(toc.read_text(encoding="utf-8"))[1]:
            names.add(entry[0].split(".")[0])
    for p in (app_dir / "_internal").iterdir():
        base = p.name.split(".")[0]
        names.add(base[:-5] if base.endswith(".libs") else base)
    return names


def collect_licenses(py: Path, dest: Path, bundled: set[str]) -> list[str]:
    """Copies the licence files (dist-info) of every distribution that is bundled into dest/<dist>/."""
    code = r"""
import importlib.metadata as m, json, sys
bundled = set(json.loads(sys.stdin.read()))
owners = {}
for mod, dists in m.packages_distributions().items():
    for d in dists:
        owners.setdefault(d.lower().replace("_", "-"), set()).add(mod)
out = []
for d in m.distributions():
    name = d.metadata["Name"]
    if not (owners.get(name.lower().replace("_", "-"), set()) & bundled):
        continue
    files = [str(f) for f in (d.files or []) if any(k in f.name.upper() for k in ("LICENSE", "LICENCE", "COPYING", "NOTICE", "AUTHORS"))]
    out.append({"name": name, "version": d.version, "license": d.metadata.get("License-Expression") or d.metadata.get("License") or "",
                "files": [str(d.locate_file(f)) for f in files]})
json.dump(out, sys.stdout)
"""
    data = json.loads(subprocess.run([str(py), "-I", "-c", code], check=True, capture_output=True, text=True,
                                     input=json.dumps(sorted(bundled))).stdout)
    skip = {"pyinstaller", "pyinstaller-hooks-contrib", "pip", "setuptools", "altgraph", "pefile", "macholib",
            "pywin32-ctypes", "packaging"}
    dest.mkdir(parents=True, exist_ok=True)
    lines = []
    for d in sorted(data, key=lambda x: x["name"].lower()):
        if d["name"].lower() in skip:
            continue
        folder = dest / f"{d['name']}-{d['version']}"
        folder.mkdir(exist_ok=True)
        for f in d["files"]:
            p = Path(f)
            if p.is_file():
                shutil.copy2(p, folder / p.name)
        lic = (d["license"] or "").splitlines()[0][:80] if d["license"] else "see files"
        lines.append(f"{d['name']} {d['version']}: {lic}")
    lines.append(f"Python {platform.python_version()}: PSF-2.0 (see Python-LICENSE.txt)")
    base = Path(subprocess.run([str(py), "-I", "-c", "import sys; print(sys.base_prefix)"], check=True,
                               capture_output=True, text=True).stdout.strip())
    for cand in (base / "LICENSE.txt", base / "LICENSE", base / "lib" / f"python{sys.version_info[0]}.{sys.version_info[1]}" / "LICENSE.txt"):
        if cand.is_file():
            shutil.copy2(cand, dest / "Python-LICENSE.txt")
            break
    (dest / "README.txt").write_text(
        "Third-party software inside the voice runtime (genie-voice).\n"
        "PyAV bundles FFmpeg libraries (LGPL-2.1-or-later) as separate shared libraries;\n"
        "on Windows the Microsoft Visual C++ / Universal C runtime libraries are redistributed\n"
        "as shipped with Python under Microsoft's redistribution terms;\n"
        "their source code is available from https://ffmpeg.org and https://github.com/PyAV-Org/PyAV.\n"
        "The Whisper model is not bundled; it is downloaded on first use (MIT licence, OpenAI / Systran).\n\n"
        + "\n".join(lines) + "\n", encoding="utf-8")
    return lines


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--python", required=True, help="CPython 3.12 used to create the build environment")
    ap.add_argument("--out", default=str(ROOT / "build" / "voice-runtime"))
    ap.add_argument("--reuse-venv", action="store_true", help="keep an existing build environment")
    args = ap.parse_args()
    out = Path(args.out).resolve()
    out.mkdir(parents=True, exist_ok=True)
    (out.parent / ".gdignore").touch()  # keep Godot from importing build output
    venv = out / "venv"
    py = venv_python(venv)
    if not (args.reuse_venv and py.is_file()):
        if venv.exists():
            shutil.rmtree(venv)
        run([args.python, "-m", "venv", venv])
        run([py, "-m", "pip", "install", "--disable-pip-version-check", "--upgrade", "pip"])
        run([py, "-m", "pip", "install", "--disable-pip-version-check", "-r", HERE / "requirements-build.txt"])
    dist, work = out / "dist", out / "work"
    for d in (dist, work):
        if d.exists():
            shutil.rmtree(d)
    run([py, "-m", "PyInstaller", "--noconfirm", "--clean", "--distpath", dist, "--workpath", work,
         HERE / "genie_voice.spec"], cwd=str(ROOT))
    app = dist / "genie-voice" / ("genie-voice.exe" if os.name == "nt" else "genie-voice")
    if not app.is_file():
        raise SystemExit(f"PyInstaller produced no {app}")
    env = {k: v for k, v in os.environ.items() if not k.startswith(("PYTHON", "VIRTUAL_ENV", "CONDA"))}
    res = subprocess.run([str(app), "--self-test"], capture_output=True, text=True, env=env, timeout=300)
    print(res.stdout)
    if res.returncode != 0:
        print(res.stderr, file=sys.stderr)
        raise SystemExit("the packaged voice runtime failed its self-test")
    lic = dist / "genie-voice-LICENSES"
    names = collect_licenses(py, lic, bundled_modules(work, app.parent))
    print("bundled third-party packages:\n  " + "\n  ".join(names))
    size = sum(f.stat().st_size for f in (dist / "genie-voice").rglob("*") if f.is_file())
    print(f"voice runtime OK: {app} ({size / 1e6:.1f} MB, {platform.system()} {platform.machine()})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
