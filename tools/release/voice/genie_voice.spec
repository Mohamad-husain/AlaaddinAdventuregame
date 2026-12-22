# PyInstaller spec for the packaged voice runtime ("genie-voice"), one-directory mode.
# Built natively on each platform by build_voice_runtime.py (Windows x64 here; macOS arm64 and
# x86_64 on GitHub's macOS runners). Never cross-built.
# -*- mode: python -*-
import os
import sys
from pathlib import Path

from PyInstaller.utils.hooks import collect_data_files, collect_dynamic_libs, collect_submodules

ROOT = Path(SPECPATH).resolve().parents[2]
BACKEND = ROOT / "backend"

hidden = (
    ["stt", "model_store", "lifecycle"]
    + collect_submodules("uvicorn")
    + collect_submodules("faster_whisper")
)
datas = collect_data_files("faster_whisper") + collect_data_files("certifi")
binaries = collect_dynamic_libs("ctranslate2")

a = Analysis(
    [str(BACKEND / "main.py")],
    pathex=[str(BACKEND)],
    binaries=binaries,
    datas=datas,
    hiddenimports=hidden,
    excludes=["tkinter", "matplotlib", "IPython", "pytest", "torch", "tensorflow", "PIL", "pandas", "scipy",
              "transformers", "jupyter", "notebook", "hf_xet", "_pytest", "pygments"],
    noarchive=False,
)
pyz = PYZ(a.pure)
exe = EXE(
    pyz,
    a.scripts,
    [],
    exclude_binaries=True,
    name="genie-voice",
    console=True,  # the game starts it without a window (Windows: CREATE_NO_WINDOW)
    upx=False,
    strip=False,
    target_arch=None,  # the native architecture of the machine that builds it
    codesign_identity=None,  # macOS: signed later together with the whole .app
    entitlements_file=None,
)
coll = COLLECT(exe, a.binaries, a.datas, strip=False, upx=False, name="genie-voice")
