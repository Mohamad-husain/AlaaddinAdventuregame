"""Local voice service for "Aladdin: Battle of Agrabah" (speech-to-text for the Genie).

Runs on this computer only and listens on a loopback address (127.0.0.1 by default; any
other host is refused). The game sends a short recording, faster-whisper transcribes it
here, and the text goes back to the game for the player to check. Nothing is sent to any
cloud service, no account or API key exists, and no .env file is read.

The only network access this process may make is the one-time download of the public
Whisper model files from Hugging Face when they are not cached yet (pinned revision).

Endpoints
  GET  /health       -> {"status": "ok", "service": "genie-voice", "version", "stt": {...}}
  POST /stt          -> {"text", "language", "language_probability", "duration_sec", ...}
  POST /stt/prepare  -> starts the model download / load in the background, returns stt status

Run (normally done by Run_Game.bat):
  python main.py --port 8000 --prepare          (from backend/)
"""

from __future__ import annotations

import argparse
import asyncio
import ipaddress
import logging
import os
import sys
import time
from collections import defaultdict, deque

from fastapi import FastAPI, Request
from fastapi.responses import JSONResponse

import stt

VERSION = "2.0.0"
SERVICE_NAME = "genie-voice"
LOOPBACK_NAMES = {"127.0.0.1", "::1", "localhost"}


def _env_int(name: str, default: int) -> int:
    try:
        return int(os.environ.get(name, default))
    except ValueError:
        return default


def _env_float(name: str, default: float) -> float:
    try:
        return float(os.environ.get(name, default))
    except ValueError:
        return default


class Settings:
    """Safe built-in defaults; optional overrides come from GENIE_STT_* environment variables."""

    def __init__(self) -> None:
        # 15 s of 16 kHz mono 16-bit audio is ~480 KB (~640 KB as base64).
        self.stt_max_body_bytes = _env_int("GENIE_STT_MAX_BODY_BYTES", 1_000_000)
        self.max_body_bytes = 16_384  # every other route
        self.stt_max_audio_sec = _env_float("GENIE_STT_MAX_AUDIO_SEC", stt.MAX_AUDIO_SEC)
        self.stt_timeout = _env_float("GENIE_STT_TIMEOUT_SEC", 60.0)
        self.stt_rate_limit = _env_int("GENIE_STT_RATE_LIMIT_PER_MINUTE", 12)


def is_loopback_host(host: str) -> bool:
    if host in LOOPBACK_NAMES:
        return True
    try:
        return ipaddress.ip_address(host.strip("[]")).is_loopback
    except ValueError:
        return False


class SlidingWindowLimiter:
    def __init__(self, limit: int, window_sec: float = 60.0) -> None:
        self.limit = limit
        self.window = window_sec
        self._hits: dict[str, deque] = defaultdict(deque)

    def check(self, key: str, now: float | None = None) -> float:
        """Returns 0 when allowed (and records the hit), else seconds to wait."""
        now = time.monotonic() if now is None else now
        q = self._hits[key]
        while q and now - q[0] >= self.window:
            q.popleft()
        if len(q) >= self.limit:
            return max(0.1, self.window - (now - q[0]))
        q.append(now)
        return 0.0


_DEFAULT = object()


def create_app(settings: Settings | None = None, transcriber=_DEFAULT, prepare: bool = False) -> FastAPI:
    settings = settings or Settings()
    log = logging.getLogger("genie.voice")
    app = FastAPI(title="Genie local voice service", version=VERSION, docs_url=None, redoc_url=None, openapi_url=None)
    app.state.settings = settings
    app.state.transcriber = stt.make_transcriber() if transcriber is _DEFAULT else transcriber
    app.state.stt_limiter = SlidingWindowLimiter(settings.stt_rate_limit)
    app.state.stt_lock = asyncio.Lock()

    if prepare and app.state.transcriber is not None:
        app.state.transcriber.prepare_async()

    @app.middleware("http")
    async def local_only_and_small(request: Request, call_next):
        # Defence in depth: the server binds to loopback, and refuses any other peer too.
        # ("testclient" is the in-process test transport, never a network peer address.)
        client = request.client.host if request.client else ""
        if client != "testclient" and not is_loopback_host(client):
            return JSONResponse({"error": "forbidden_non_local_client"}, status_code=403)
        limit = settings.stt_max_body_bytes if request.url.path == "/stt" else settings.max_body_bytes
        length = request.headers.get("content-length")
        if length is not None:
            try:
                too_big = int(length) > limit
            except ValueError:
                return JSONResponse({"error": "invalid_content_length"}, status_code=400)
            if too_big:
                return JSONResponse({"error": "request_too_large"}, status_code=413)
        elif request.method == "POST":
            body = await request.body()
            if len(body) > limit:
                return JSONResponse({"error": "request_too_large"}, status_code=413)
        return await call_next(request)

    def stt_status() -> dict:
        t = app.state.transcriber
        if t is None:
            return {"available": False, "state": "unavailable", "provider": "", "model": "",
                    "error": "faster_whisper_not_installed"}
        return t.status()

    @app.get("/health")
    async def health():
        return {"status": "ok", "service": SERVICE_NAME, "version": VERSION, "stt": stt_status()}

    @app.post("/stt/prepare")
    async def stt_prepare():
        t = app.state.transcriber
        if t is not None:
            t.prepare_async()
        return stt_status()

    @app.post("/stt")
    async def speech_to_text(req: stt.SttRequest, request: Request):
        t = app.state.transcriber
        if t is None:
            return JSONResponse({"error": "stt_unavailable"}, status_code=501)
        state = t.status()["state"]
        if state in ("missing", "downloading"):
            t.prepare_async()
            return JSONResponse({"error": "stt_model_downloading"}, status_code=503, headers={"Retry-After": "5"})
        if state == "error":
            t.prepare_async()  # e.g. was offline at startup: try again
            return JSONResponse({"error": "stt_model_missing"}, status_code=503)
        client = request.client.host if request.client else "unknown"
        wait = app.state.stt_limiter.check(client)
        if wait > 0:
            return JSONResponse({"error": "rate_limited"}, status_code=429,
                                headers={"Retry-After": str(int(wait) + 1)})
        try:
            pcm, seconds = stt.decode_wav(req.audio_wav_base64, settings.stt_max_audio_sec)
        except stt.SttError as e:
            return JSONResponse({"error": e.code}, status_code=e.status)
        if app.state.stt_lock.locked():
            return JSONResponse({"error": "stt_busy"}, status_code=429, headers={"Retry-After": "2"})
        started = time.monotonic()
        async with app.state.stt_lock:
            try:
                out = await asyncio.wait_for(asyncio.to_thread(t.transcribe, pcm, req.language), settings.stt_timeout)
            except asyncio.TimeoutError:
                log.warning("stt timeout rid=%s", req.client_request_id)
                return JSONResponse({"error": "stt_timeout"}, status_code=504)
            except Exception as e:  # model load failure, decoding bug, ...
                log.error("stt error type=%s rid=%s", type(e).__name__, req.client_request_id)
                return JSONResponse({"error": "stt_failed"}, status_code=500)
        # Metadata only: never the audio or the recognized text.
        log.info("stt ok lang=%s audio_sec=%.1f chars=%d ms=%d rid=%s", out.get("language"), seconds,
                 len(out.get("text", "")), int((time.monotonic() - started) * 1000), req.client_request_id)
        return {
            "text": out.get("text", ""),
            "language": out.get("language", "en"),
            "language_probability": out.get("language_probability", 0.0),
            "duration_sec": round(seconds, 2),
            "provider": t.name,
            "model": t.model_name,
        }

    return app


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Genie local voice service (loopback only)")
    parser.add_argument("--host", default="127.0.0.1", help="loopback address to bind (default 127.0.0.1)")
    parser.add_argument("--port", type=int, default=8000)
    parser.add_argument("--prepare", action="store_true", help="download/load the Whisper model at startup")
    parser.add_argument("--log-level", default=os.environ.get("GENIE_LOG_LEVEL", "info"))
    parser.add_argument("--log-file", default="", help="write logs (and errors) to this file instead of the console")
    args = parser.parse_args(argv)
    if not is_loopback_host(args.host):
        print(f"Refusing to listen on non-loopback address {args.host!r}: this service is local only.", file=sys.stderr)
        return 2
    fmt = "%(asctime)s %(levelname)s %(name)s: %(message)s"
    if args.log_file:
        # Started hidden by the launcher: log to a file (metadata only, never audio or text).
        stream = open(args.log_file, "a", encoding="utf-8", buffering=1)
        sys.stdout = sys.stderr = stream
        logging.basicConfig(level=args.log_level.upper(), format=fmt, stream=stream)
    else:
        logging.basicConfig(level=args.log_level.upper(), format=fmt)
    import uvicorn

    uvicorn.run(create_app(prepare=args.prepare), host=args.host, port=args.port,
                log_level=args.log_level.lower(), access_log=False, log_config=None)
    return 0


if __name__ == "__main__":
    sys.exit(main())
