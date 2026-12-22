"""Local preview server for the game website (standard library only).

Serves the site/ folder plus exactly three release files from dist/, so the download buttons can
be tested before the GitHub release exists. Nothing else in the repository is reachable: no
dotfiles, no .git, no backend, no directory listings. It listens on 127.0.0.1 only.

    python tools/preview/serve_site.py --open          # http://127.0.0.1:8080/
    python tools/preview/serve_site.py --port 8090

The page asks for /local-release.json; when it exists (only here), main.js points the download
links at /downloads/<file>. The public site keeps its GitHub Releases links.
"""
from __future__ import annotations

import argparse
import errno
import hashlib
import json
import mimetypes
import os
import posixpath
import socket
import sys
import threading
import webbrowser
from http import HTTPStatus
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import unquote, urlsplit

ROOT = Path(__file__).resolve().parents[2]
SITE = ROOT / "site"
def newest_dist() -> Path:
    """dist/v<version>/ with the highest version (release builds since v1.0.1), else dist/."""
    base = ROOT / "dist"
    def key(p: Path):
        try:
            return tuple(int(x) for x in p.name[1:].split("."))
        except ValueError:
            return None
    found = [p for p in base.glob("v*") if p.is_dir() and key(p) is not None]
    return max(found, key=key) if found else base


DIST = newest_dist()
HOST = "127.0.0.1"
RELEASE_ASSETS = (
    "Aladdin_Battle_of_Agrabah_Windows_x64.zip",
    "Aladdin_Battle_of_Agrabah_macOS.zip",
    "SHA256SUMS.txt",
)
TYPES = {
    ".html": "text/html; charset=utf-8", ".css": "text/css; charset=utf-8",
    ".js": "text/javascript; charset=utf-8", ".json": "application/json; charset=utf-8",
    ".svg": "image/svg+xml", ".webp": "image/webp", ".png": "image/png", ".jpg": "image/jpeg",
    ".mp4": "video/mp4", ".ttf": "font/ttf", ".txt": "text/plain; charset=utf-8",
    ".zip": "application/zip",
}
CHUNK = 1024 * 1024


def sha256_of(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(CHUNK), b""):
            h.update(block)
    return h.hexdigest()


def build_manifest() -> dict:
    """Describes the local release files and checks them against dist/SHA256SUMS.txt."""
    listed = {}
    sums = DIST / "SHA256SUMS.txt"
    if sums.is_file():
        for line in sums.read_text(encoding="utf-8").splitlines():
            parts = line.split()
            if len(parts) == 2:
                listed[parts[1].lstrip("*")] = parts[0].lower()
    assets = {}
    for name in RELEASE_ASSETS:
        path = DIST / name
        if not path.is_file():
            continue
        digest = sha256_of(path)
        if name in listed and listed[name] != digest:
            print(f"  WARNING: {name} does not match SHA256SUMS.txt; rebuild the release.")
        assets[name] = {"url": "downloads/" + name, "size": path.stat().st_size, "sha256": digest}
    return {"source": DIST.relative_to(ROOT).as_posix() + "/", "assets": assets}


_manifest_lock = threading.Lock()
_manifest_cache: tuple = (None, {})


def dist_signature() -> tuple:
    """Size and modification time of every release file, so a rebuild is noticed."""
    sig = []
    for name in RELEASE_ASSETS:
        path = DIST / name
        st = path.stat() if path.is_file() else None
        sig.append((name, st.st_size, st.st_mtime_ns) if st else (name, None, None))
    return tuple(sig)


def current_manifest() -> dict:
    """The manifest for the files in dist/ right now (recomputed only after they change)."""
    global _manifest_cache
    with _manifest_lock:
        sig = dist_signature()
        if _manifest_cache[0] != sig:
            _manifest_cache = (sig, build_manifest())
        return _manifest_cache[1]


class Handler(BaseHTTPRequestHandler):
    server_version = "AgrabahPreview"
    sys_version = ""

    def log_message(self, fmt, *args):  # quiet: one line per request is enough
        sys.stdout.write("  %s %s\n" % (self.command, self.path.split("?")[0]))

    def do_HEAD(self):
        self._serve(head=True)

    def do_GET(self):
        self._serve(head=False)

    # -- routing -------------------------------------------------------------------------------
    def _serve(self, head: bool) -> None:
        path = unquote(urlsplit(self.path).path)
        if path == "/local-release.json":
            body = json.dumps(current_manifest(), indent=2).encode("utf-8")
            return self._send_bytes(body, TYPES[".json"], head)
        if path.startswith("/downloads/"):
            name = path[len("/downloads/"):]
            if name in current_manifest().get("assets", {}):
                return self._send_file(DIST / name, head, attachment=name)
            return self._error(HTTPStatus.NOT_FOUND)
        target = self._site_path(path)
        if target is None:
            return self._error(HTTPStatus.NOT_FOUND)
        return self._send_file(target, head)

    def _site_path(self, url_path: str) -> Path | None:
        clean = posixpath.normpath(url_path)
        parts = [p for p in clean.split("/") if p]
        if any(p.startswith(".") or p in ("..",) for p in parts):
            return None  # dotfiles (.gdignore, .git...) and traversal are never served
        target = SITE.joinpath(*parts) if parts else SITE
        try:
            target = target.resolve()
            target.relative_to(SITE.resolve())
        except (ValueError, OSError):
            return None
        if target.is_dir():
            target = target / "index.html"
        return target if target.is_file() else None

    # -- responses -----------------------------------------------------------------------------
    def _error(self, status: HTTPStatus) -> None:
        body = f"{status.value} {status.phrase}".encode()
        self.send_response(status)
        self.send_header("Content-Type", "text/plain; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(body)

    def _common_headers(self, ctype: str) -> None:
        self.send_header("Content-Type", ctype)
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Cache-Control", "no-cache")

    def _send_bytes(self, body: bytes, ctype: str, head: bool) -> None:
        self.send_response(HTTPStatus.OK)
        self._common_headers(ctype)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        if not head:
            self.wfile.write(body)

    def _send_file(self, path: Path, head: bool, attachment: str | None = None) -> None:
        size = path.stat().st_size
        ctype = TYPES.get(path.suffix.lower()) or mimetypes.guess_type(path.name)[0] or "application/octet-stream"
        start, end = 0, size - 1
        rng = self.headers.get("Range", "")
        partial = False
        if rng.startswith("bytes=") and "," not in rng and size > 0:
            a, _, b = rng[6:].strip().partition("-")
            try:
                if a == "":
                    start = max(0, size - int(b))
                else:
                    start = int(a)
                    end = min(int(b), size - 1) if b else size - 1
            except ValueError:
                start, end = 0, size - 1
            if start > end or start >= size:
                self.send_response(HTTPStatus.REQUESTED_RANGE_NOT_SATISFIABLE)
                self.send_header("Content-Range", f"bytes */{size}")
                self.send_header("Content-Length", "0")
                self.end_headers()
                return
            partial = True
        self.send_response(HTTPStatus.PARTIAL_CONTENT if partial else HTTPStatus.OK)
        self._common_headers(ctype)
        self.send_header("Accept-Ranges", "bytes")
        self.send_header("Content-Length", str(end - start + 1))
        if partial:
            self.send_header("Content-Range", f"bytes {start}-{end}/{size}")
        if attachment:
            self.send_header("Content-Disposition", f'attachment; filename="{attachment}"')
        self.end_headers()
        if head:
            return
        try:
            with path.open("rb") as f:
                f.seek(start)
                left = end - start + 1
                while left > 0:
                    block = f.read(min(CHUNK, left))
                    if not block:
                        break
                    self.wfile.write(block)
                    left -= len(block)
        except (BrokenPipeError, ConnectionResetError, ConnectionAbortedError):
            pass  # the browser cancelled (normal when a video seeks)


def free_port(preferred: int) -> int:
    for port in range(preferred, preferred + 20):
        with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
            try:
                s.bind((HOST, port))
                return port
            except OSError as e:
                if e.errno not in (errno.EADDRINUSE, getattr(errno, "WSAEADDRINUSE", 10048), 10013):
                    raise
    raise SystemExit(f"No free port between {preferred} and {preferred + 19}.")


def main() -> int:
    ap = argparse.ArgumentParser(description="Preview the game website locally.")
    ap.add_argument("--port", type=int, default=8080, help="preferred port (default 8080)")
    ap.add_argument("--open", action="store_true", help="open the preview in the default browser")
    args = ap.parse_args()
    if not (SITE / "index.html").is_file():
        print(f"site/index.html not found under {ROOT}")
        return 1

    print("Checking the release files in dist/ ...")
    manifest = current_manifest()
    for name, info in manifest["assets"].items():
        print(f"  {name}  {info['size']:,} bytes  sha256 {info['sha256'][:16]}...")
    missing = [n for n in RELEASE_ASSETS if n not in manifest["assets"]]
    if missing:
        print("  Not built yet (those buttons keep their GitHub links): " + ", ".join(missing))

    port = free_port(args.port)
    httpd = ThreadingHTTPServer((HOST, port), Handler)
    httpd.daemon_threads = True
    url = f"http://{HOST}:{port}/"
    print(f"\nWebsite preview: {url}\nPress Ctrl+C to stop.\n")
    if args.open:
        threading.Timer(0.6, lambda: webbrowser.open(url)).start()
    try:
        httpd.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        httpd.server_close()
    return 0


if __name__ == "__main__":
    sys.exit(main())
