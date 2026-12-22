"""Writes the real release values into the landing page and the release notes.

  python -I update_site_release.py --version 1.0.1 --dist dist/v1.0.1
         [--mac-info dist/v1.0.1/macos-release-info.json] [--allow-mac-pending]

Reads the ZIPs in --dist (sizes and SHA-256 computed here, never typed by hand) and, for
macOS, the macos-release-info.json the macOS CI job writes (minimum macOS per CPU). Updates:
  * site/index.html: version, download size, checksum, macOS minimum (data-rel="..."),
    and every release download link (releases/download/v<version>/...)
  * tools/release/RELEASE_NOTES_v<version>.md: the block between the release-assets markers

Without the macOS ZIP it stops, unless --allow-mac-pending is given: then the macOS fields
say "pending" and the script prints RELEASE_READY=no. The site must not be published then.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
WIN = "Aladdin_Battle_of_Agrabah_Windows_x64.zip"
MAC = "Aladdin_Battle_of_Agrabah_macOS.zip"
PENDING = "pending"


def sha256(p: Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def mb(n: int) -> str:
    return f"{round(n / 1e6)} MB"


def set_rel(html: str, key: str, value: str) -> str:
    """Replaces the text of the element carrying data-rel="key" (one per key)."""
    pat = re.compile(r'(<(\w+)[^>]*\bdata-rel="' + re.escape(key) + r'"[^>]*>)(.*?)(</\2>)', re.S)
    if len(pat.findall(html)) != 1:
        raise SystemExit(f'site: expected one element with data-rel="{key}"')
    return pat.sub(lambda m: m.group(1) + value + m.group(4), html)


def set_copy(html: str, key: str, value: str) -> str:
    pat = re.compile(r'(<button[^>]*\bdata-rel="' + re.escape(key) + r'"[^>]*\bdata-copy=")[^"]*(")')
    if len(pat.findall(html)) != 1:
        raise SystemExit(f'site: expected one copy button data-rel="{key}"')
    return pat.sub(lambda m: m.group(1) + value + m.group(2), html)


def mac_min_text(mins: dict) -> str:
    def fmt(v: str) -> str:
        major, _, minor = str(v).partition(".")
        return f"macOS {major}" if minor in ("", "0") else f"macOS {major}.{minor}"
    if fmt(mins["arm64"]) == fmt(mins["x86_64"]):
        return f"{fmt(mins['arm64'])} or later, on Apple silicon or Intel"
    return f"{fmt(mins['arm64'])} or later on Apple silicon, {fmt(mins['x86_64'])} or later on Intel"


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--version", required=True)
    ap.add_argument("--dist", required=True, type=Path)
    ap.add_argument("--mac-info", type=Path)
    ap.add_argument("--allow-mac-pending", action="store_true")
    a = ap.parse_args()
    win = a.dist / WIN
    if not win.is_file():
        raise SystemExit(f"missing {win}")
    mac = a.dist / MAC
    mac_ready = mac.is_file() and a.mac_info is not None and a.mac_info.is_file()
    if not mac_ready and not a.allow_mac_pending:
        raise SystemExit("the validated macOS ZIP and macos-release-info.json are required (or pass --allow-mac-pending)")
    info = json.loads(a.mac_info.read_text(encoding="utf-8")) if mac_ready else {}
    if mac_ready and (info.get("sha256") != sha256(mac) or info.get("version") != a.version):
        raise SystemExit("macos-release-info.json does not describe this macOS ZIP")

    v = {"win-version": a.version, "win-size": mb(win.stat().st_size), "win-sha": sha256(win)}
    if mac_ready:
        v.update({"mac-version": a.version, "mac-size": mb(mac.stat().st_size), "mac-sha": info["sha256"],
                  "mac-min": mac_min_text(info["min_macos"])})
    else:
        v.update({"mac-version": a.version, "mac-size": PENDING, "mac-sha": PENDING,
                  "mac-min": "Apple silicon or Intel; minimum version pending the validated macOS build"})

    site = ROOT / "site/index.html"
    html = site.read_text(encoding="utf-8")
    for key in ("win-version", "win-size", "win-sha", "mac-version", "mac-size", "mac-sha", "mac-min"):
        html = set_rel(html, key, v[key])
    html = set_copy(html, "win-sha-copy", v["win-sha"])
    html = set_copy(html, "mac-sha-copy", v["mac-sha"])
    html, n = re.subn(r"(github\.com/Mohamad-husain/AlaaddinAdventuregame/releases/download/)v[0-9.]+/", rf"\g<1>v{a.version}/", html)
    site.write_text(html, encoding="utf-8", newline="\n")
    print(f"site: {n} download links point to v{a.version}")

    notes = ROOT / f"tools/release/RELEASE_NOTES_v{a.version}.md"
    if notes.is_file():
        text = notes.read_text(encoding="utf-8")
        start, end = "<!-- release-assets:start -->", "<!-- release-assets:end -->"
        if start in text and end in text:
            rows = ["| File | Download size | SHA-256 |", "|---|---|---|",
                    f"| `{WIN}` | {win.stat().st_size:,} bytes ({v['win-size']}) | `{v['win-sha']}` |"]
            if mac_ready:
                rows.append(f"| `{MAC}` | {mac.stat().st_size:,} bytes ({v['mac-size']}) | `{v['mac-sha']}` |")
            else:
                rows.append(f"| `{MAC}` | pending | pending (macOS CI build not yet validated) |")
            block = start + "\n" + "\n".join(rows) + "\n" + end
            text = text[:text.index(start)] + block + text[text.index(end) + len(end):]
            notes.write_text(text, encoding="utf-8", newline="\n")
            print(f"notes: {notes.name} updated")
    for k in ("win-version", "win-size", "win-sha", "mac-version", "mac-size", "mac-sha", "mac-min"):
        print(f"  {k}: {v[k]}")
    print("RELEASE_READY=" + ("yes" if mac_ready else "no (macOS pending)"))
    return 0


if __name__ == "__main__":
    sys.exit(main())
