"""Downloads and verifies the Whisper speech model for the local voice service.

The model files are public, pinned to one repository commit, and checked against SHA-256
values recorded from that commit (they match Hugging Face's own LFS / git hashes). Files
are stored in a per-user folder chosen by the game, never next to the game files and never
in the repository.

Download behaviour
  * one file at a time, streamed into "<name>.part" next to its final location
  * an interrupted download resumes with an HTTP Range request (also after a restart)
  * every finished file is hashed; a mismatch deletes the partial file and counts as a
    failed attempt (the next attempt starts that file again from zero)
  * transient errors (offline, timeouts, 5xx, 429, dropped connections) are retried with a
    growing delay; permanent ones (404, 403, disk full) stop at once
  * a finished file is renamed into place atomically; "installed.json" is written last, so a
    model counts as installed only when every file was verified
  * a later launch only compares file sizes with installed.json: it needs no network and
    does not re-hash 480 MB on every start

Only the public model files are requested; no audio, text or identifiers are ever sent.
"""

from __future__ import annotations

import hashlib
import json
import logging
import os
import shutil
import socket
import ssl
import threading
import time
import urllib.error
import urllib.request
from dataclasses import dataclass, field
from pathlib import Path
from typing import Callable

log = logging.getLogger("genie.models")

USER_AGENT = "AladdinBattleOfAgrabah-VoiceSetup/1.0"
CHUNK = 256 * 1024
MARKER = "installed.json"
TRANSIENT_HTTP = {408, 425, 429, 500, 502, 503, 504}


@dataclass(frozen=True)
class FileSpec:
    name: str
    size: int
    sha256: str


@dataclass(frozen=True)
class ModelSpec:
    key: str
    repo: str
    revision: str
    files: tuple[FileSpec, ...]
    base_url: str = "https://huggingface.co"
    licence: str = "MIT"

    @property
    def total_bytes(self) -> int:
        return sum(f.size for f in self.files)

    def url(self, f: FileSpec) -> str:
        return f"{self.base_url}/{self.repo}/resolve/{self.revision}/{f.name}"

    @property
    def folder_name(self) -> str:
        return f"{self.repo.split('/')[-1]}-{self.revision[:12]}"


# Systran/faster-whisper-small at a fixed commit (CTranslate2 conversion of OpenAI Whisper
# "small", MIT licence). Sizes and SHA-256 recorded from that commit.
WHISPER_SMALL = ModelSpec(
    key="small",
    repo="Systran/faster-whisper-small",
    revision="536b0662742c02347bc0e980a01041f333bce120",
    files=(
        FileSpec("config.json", 2370, "b55496ac7940a7ae47d2c01eab40edfd8701feec1229d9cce3b40014383fb828"),
        FileSpec("vocabulary.txt", 459861, "34ce3fe1c5041027b3f8d42912270993f986dbc4bb34cf27f951e34a1e453913"),
        FileSpec("tokenizer.json", 2203239, "fb7b63191e9bb045082c79fd742a3106a12c99513ab30df4a0d47fa6cb6fd0ab"),
        FileSpec("model.bin", 483546902, "3e305921506d8872816023e4c273e75d2419fb89b24da97b4fe7bce14170d671"),
    ),
)
SPECS = {"small": WHISPER_SMALL}


class DownloadError(Exception):
    """code: offline | download_failed | integrity_failed | disk_full | cancelled."""

    def __init__(self, code: str, transient: bool, detail: str = "") -> None:
        super().__init__(f"{code}: {detail}" if detail else code)
        self.code = code
        self.transient = transient
        self.detail = detail


@dataclass
class Progress:
    downloaded: int = 0
    total: int = 0
    speed_bps: float = 0.0
    phase: str = "idle"  # idle | downloading | verifying | waiting_retry | done
    attempt: int = 0
    retry_in_sec: float = 0.0
    file: str = ""
    _samples: list = field(default_factory=list)

    def snapshot(self) -> dict:
        eta = (self.total - self.downloaded) / self.speed_bps if self.speed_bps > 1 else -1.0
        return {"downloaded_bytes": self.downloaded, "total_bytes": self.total, "speed_bps": round(self.speed_bps),
                "eta_sec": round(eta, 1), "phase": self.phase, "attempt": self.attempt,
                "retry_in_sec": round(self.retry_in_sec, 1)}


def _ssl_context() -> ssl.SSLContext:
    # The system's trust store (Windows certificate store, corporate proxies included), plus the
    # bundled Mozilla roots for platforms where Python's OpenSSL has no system store (macOS).
    ctx = ssl.create_default_context()
    try:
        import certifi

        ctx.load_verify_locations(certifi.where())
    except Exception:  # certifi missing: the system store alone
        pass
    return ctx


class ModelStore:
    """One pinned model in one folder: <root>/<repo-name>-<revision[:12]>/."""

    def __init__(self, root: str | os.PathLike, spec: ModelSpec = WHISPER_SMALL, *,
                 retry_delays: tuple[float, ...] = (3.0, 10.0, 30.0, 60.0), timeout: float = 30.0,
                 opener: urllib.request.OpenerDirector | None = None) -> None:
        self.root = Path(root)
        self.spec = spec
        self.dir = self.root / spec.folder_name
        self.retry_delays = retry_delays
        self.timeout = timeout
        self.progress = Progress(total=spec.total_bytes)
        self._lock = threading.Lock()
        self._opener = opener

    # --- state on disk -------------------------------------------------------------

    def is_installed(self) -> bool:
        """True when installed.json matches this revision and every file has its pinned size."""
        try:
            marker = json.loads((self.dir / MARKER).read_text(encoding="utf-8"))
        except (OSError, ValueError):
            return False
        if marker.get("revision") != self.spec.revision:
            return False
        for f in self.spec.files:
            p = self.dir / f.name
            if not p.is_file() or p.stat().st_size != f.size:
                return False
        return True

    def path(self) -> str:
        return str(self.dir)

    def bytes_on_disk(self) -> int:
        """Bytes already present (finished files + partial downloads), for progress after a restart."""
        total = 0
        for f in self.spec.files:
            final, part = self.dir / f.name, self.dir / (f.name + ".part")
            if final.is_file() and final.stat().st_size == f.size:
                total += f.size
            elif part.is_file():
                total += min(part.stat().st_size, f.size)
        return total

    # --- download ------------------------------------------------------------------

    def install(self, cancel: threading.Event | None = None, sleep: Callable[[float], None] | None = None) -> str:
        """Downloads whatever is missing (resuming), verifies every file, writes the marker.

        Blocking; run it on a worker thread. Returns the model folder or raises DownloadError.
        """
        cancel = cancel or threading.Event()
        if self.is_installed():
            self.progress.phase = "done"
            self.progress.downloaded = self.spec.total_bytes
            return self.path()
        self.dir.mkdir(parents=True, exist_ok=True)
        need = self.spec.total_bytes - self.bytes_on_disk()
        free = shutil.disk_usage(self.dir).free
        if free < need + 64 * 1024 * 1024:
            raise DownloadError("disk_full", False, f"need {need} bytes, {free} free")
        attempt = 0
        while True:
            attempt += 1
            self.progress.attempt = attempt
            try:
                for f in self.spec.files:
                    self._ensure_file(f, cancel)
                break
            except DownloadError as e:
                if e.code == "cancelled" or not e.transient or attempt > len(self.retry_delays):
                    self.progress.phase = "idle"
                    raise
                delay = self.retry_delays[attempt - 1]
                log.warning("voice model download attempt %d failed (%s); retrying in %.0f s", attempt, e.code, delay)
                self.progress.phase = "waiting_retry"
                self.progress.retry_in_sec = delay
                if self._wait(cancel, delay, sleep):
                    self.progress.phase = "idle"
                    raise DownloadError("cancelled", False)
                self.progress.retry_in_sec = 0.0
        marker = {"repo": self.spec.repo, "revision": self.spec.revision,
                  "files": {f.name: {"size": f.size, "sha256": f.sha256} for f in self.spec.files},
                  "verified_at": int(time.time())}
        tmp = self.dir / (MARKER + ".tmp")
        tmp.write_text(json.dumps(marker, indent=1), encoding="utf-8")
        os.replace(tmp, self.dir / MARKER)
        self.progress.phase = "done"
        self.progress.downloaded = self.spec.total_bytes
        return self.path()

    @staticmethod
    def _wait(cancel: threading.Event, seconds: float, sleep) -> bool:
        if sleep is not None:
            sleep(seconds)
            return cancel.is_set()
        return cancel.wait(seconds)

    def _ensure_file(self, f: FileSpec, cancel: threading.Event) -> None:
        final = self.dir / f.name
        part = self.dir / (f.name + ".part")
        if final.is_file():
            if final.stat().st_size == f.size and _sha256_file(final, cancel) == f.sha256:
                self._recount()
                return
            final.unlink()  # wrong size or content: fetch it again
        self.progress.file = f.name
        offset = part.stat().st_size if part.is_file() else 0
        if offset > f.size:
            part.unlink()
            offset = 0
        if offset < f.size:
            self._fetch(f, part, offset, cancel)
        self.progress.phase = "verifying"
        if _sha256_file(part, cancel) != f.sha256:
            part.unlink(missing_ok=True)
            self._recount()
            # Transient: a corrupted transfer is retried from zero; a second mismatch fails too.
            raise DownloadError("integrity_failed", True, f.name)
        os.replace(part, final)
        self._recount()

    def _recount(self) -> None:
        self.progress.downloaded = self.bytes_on_disk()

    def _open(self, req: urllib.request.Request):
        if self._opener is not None:
            return self._opener.open(req, timeout=self.timeout)
        return urllib.request.urlopen(req, timeout=self.timeout, context=_ssl_context())

    def _fetch(self, f: FileSpec, part: Path, offset: int, cancel: threading.Event) -> None:
        req = urllib.request.Request(self.spec.url(f), headers={"User-Agent": USER_AGENT, "Accept-Encoding": "identity"})
        if offset > 0:
            req.add_header("Range", f"bytes={offset}-")
        self.progress.phase = "downloading"
        try:
            resp = self._open(req)
        except urllib.error.HTTPError as e:
            if e.code == 416 and offset > 0:  # range past the end: start the file again
                part.unlink(missing_ok=True)
                raise DownloadError("download_failed", True, "http_416")
            raise DownloadError("download_failed", e.code in TRANSIENT_HTTP, f"http_{e.code}")
        except (urllib.error.URLError, socket.timeout, TimeoutError, ConnectionError, ssl.SSLError, OSError) as e:
            raise DownloadError("offline", True, type(e).__name__)
        with resp:
            status = resp.status
            if offset > 0 and status == 200:
                offset = 0  # the server ignored Range: start over
            elif offset > 0 and status != 206:
                raise DownloadError("download_failed", True, f"http_{status}")
            mode = "ab" if offset > 0 else "wb"
            done_before = self.bytes_on_disk() - (part.stat().st_size if part.is_file() else 0)
            written = offset
            last_t, last_b = time.monotonic(), written
            try:
                with open(part, mode) as out:
                    while True:
                        if cancel.is_set():
                            raise DownloadError("cancelled", False)
                        chunk = resp.read(CHUNK)
                        if not chunk:
                            break
                        out.write(chunk)
                        written += len(chunk)
                        if written > f.size:
                            raise DownloadError("integrity_failed", True, f"{f.name} larger than expected")
                        now = time.monotonic()
                        self.progress.downloaded = done_before + written
                        if now - last_t >= 0.5:
                            rate = (written - last_b) / (now - last_t)
                            self.progress.speed_bps = rate if self.progress.speed_bps <= 0 else 0.7 * self.progress.speed_bps + 0.3 * rate
                            last_t, last_b = now, written
            except DownloadError:
                raise
            except OSError as e:
                if getattr(e, "errno", None) == 28 or "No space" in str(e):
                    raise DownloadError("disk_full", False, type(e).__name__)
                raise DownloadError("offline", True, type(e).__name__)
        if written < f.size:
            raise DownloadError("offline", True, f"connection closed at {written}/{f.size}")


def _sha256_file(path: Path, cancel: threading.Event | None = None) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        while True:
            if cancel is not None and cancel.is_set():
                raise DownloadError("cancelled", False)
            block = fh.read(4 * 1024 * 1024)
            if not block:
                break
            h.update(block)
    return h.hexdigest()
