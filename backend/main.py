"""Local voice service for "Aladdin: Battle of Agrabah" (speech-to-text for the Genie).

Runs on this computer only and listens on a loopback address (127.0.0.1 by default; any
other host is refused). The game sends a short recording, faster-whisper transcribes it
here, and the text goes back to the game for the player to check. Nothing is sent to any
cloud service, no account or API key exists, and no .env file is read.

The only network access this process may make is the one-time download of the public
Whisper model files from Hugging Face when they are not cached yet (pinned revision).

Endpoints
  GET  /health          -> {"status": "ok", "service": "genie-voice", "version", "instance", "stt": {...}}
  POST /stt             -> {"text", "language", "language_probability", "duration_sec", ...}
  POST /stt/prepare     -> starts the model download / load in the background, returns stt status
  POST /clients/attach  -> {"pid"}: another game window uses this service too   (managed mode)
  POST /clients/detach  -> {"pid"}: a game window is closing                     (managed mode)
  POST /shutdown        -> stops the service                                      (managed mode)

Run from source (done by Run_Game.bat):
  python main.py --port 8000 --prepare          (from backend/)

Managed mode (the game starts the packaged runtime itself, see lifecycle.py):
  genie-voice --data-dir <user folder> --port 0 --parent-pid <game pid> --instance-id <id>
  The operating system picks a free loopback port. When the server accepts connections it
  writes <data-dir>/voice-service.json (port, pid, instance id, session key); every request
  except GET /health must then carry that key in the X-Genie-Session header. The service
  exits by itself when no game process uses it any more.
"""

from __future__ import annotations

import argparse
import asyncio
import hmac
import ipaddress
import logging
import os
import secrets
import socket
import sys
import threading
import time
from collections import defaultdict, deque
from pathlib import Path

from fastapi import FastAPI, Request
from fastapi.responses import JSONResponse

import stt

VERSION = "2.1.0"
SERVICE_NAME = "genie-voice"
LOOPBACK_NAMES = {"127.0.0.1", "::1", "localhost"}
SESSION_HEADER = "x-genie-session"
# Host headers a local client sends. Anything else (e.g. a web page that rebound its own
# domain name to 127.0.0.1) is refused. "testserver" is the in-process test transport.
ALLOWED_HOSTS = {"127.0.0.1", "localhost", "[::1]", "::1", "testserver"}
EXIT_ALREADY_RUNNING = 3
EXIT_BIND_FAILED = 4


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


def host_allowed(host_header: str) -> bool:
    host = host_header.strip().lower()
    if host.startswith("["):
        host = host[: host.find("]") + 1] if "]" in host else host
    elif host.count(":") == 1:
        host = host.split(":", 1)[0]
    return host in ALLOWED_HOSTS


class Session:
    """Managed-mode state: who we are, the request key, and how to stop."""

    def __init__(self, instance: str = "", key: str = "", watcher=None, on_shutdown=None) -> None:
        self.instance = instance
        self.key = key
        self.watcher = watcher
        self.on_shutdown = on_shutdown or (lambda reason: None)


_DEFAULT = object()


def create_app(settings: Settings | None = None, transcriber=_DEFAULT, prepare: bool = False,
               session: Session | None = None, model_root: str | None = None) -> FastAPI:
    settings = settings or Settings()
    session = session or Session()
    log = logging.getLogger("genie.voice")
    app = FastAPI(title="Genie local voice service", version=VERSION, docs_url=None, redoc_url=None, openapi_url=None)
    app.state.settings = settings
    app.state.session = session
    app.state.transcriber = stt.make_transcriber(model_root) if transcriber is _DEFAULT else transcriber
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
        if not host_allowed(request.headers.get("host", "")):
            return JSONResponse({"error": "forbidden_host"}, status_code=403)
        if session.key and not (request.method == "GET" and request.url.path == "/health"):
            given = request.headers.get(SESSION_HEADER, "")
            if not hmac.compare_digest(given.encode(), session.key.encode()):
                return JSONResponse({"error": "session_required"}, status_code=401)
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
        return {"status": "ok", "service": SERVICE_NAME, "version": VERSION, "instance": session.instance,
                "pid": os.getpid(), "packaged": stt.FROZEN, "stt": stt_status()}

    def _pid(body) -> int:
        try:
            return int(body.get("pid", 0)) if isinstance(body, dict) else 0
        except (TypeError, ValueError):
            return 0

    @app.post("/clients/attach")
    async def clients_attach(request: Request):
        if session.watcher is None:
            return JSONResponse({"error": "not_managed"}, status_code=404)
        pid = _pid(await _json(request))
        if not session.watcher.add(pid):
            return JSONResponse({"error": "invalid_pid"}, status_code=422)
        return {"clients": session.watcher.count()}

    @app.post("/clients/detach")
    async def clients_detach(request: Request):
        if session.watcher is None:
            return JSONResponse({"error": "not_managed"}, status_code=404)
        return {"clients": session.watcher.remove(_pid(await _json(request)))}

    @app.post("/shutdown")
    async def shutdown():
        if session.watcher is None:
            return JSONResponse({"error": "not_managed"}, status_code=404)
        session.on_shutdown("shutdown requested by the game")
        return {"stopping": True}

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
        if state in ("missing", "downloading", "verifying"):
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


async def _json(request: Request):
    try:
        return await request.json()
    except ValueError:
        return None


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Genie local voice service (loopback only)")
    parser.add_argument("--host", default="127.0.0.1", help="loopback address to bind (default 127.0.0.1)")
    parser.add_argument("--port", type=int, default=8000, help="0 = let the operating system pick a free port")
    parser.add_argument("--prepare", action="store_true", help="download/load the Whisper model at startup")
    parser.add_argument("--log-level", default=os.environ.get("GENIE_LOG_LEVEL", "info"))
    parser.add_argument("--log-file", default="", help="write logs (and errors) to this file instead of the console")
    parser.add_argument("--data-dir", default="", help="managed mode: per-user folder for the model, registry and log")
    parser.add_argument("--parent-pid", type=int, default=0, help="managed mode: the game process that started us")
    parser.add_argument("--instance-id", default="", help="managed mode: id chosen by the game to recognise us")
    parser.add_argument("--self-test", action="store_true",
                        help="check that every bundled component loads (and transcribe --self-test-wav), print JSON, exit")
    parser.add_argument("--self-test-wav", action="append", default=[], help="16 kHz mono WAV to transcribe in --self-test")
    parser.add_argument("--download-model", action="store_true",
                        help="download and verify the Whisper model into --data-dir, then exit (release checks)")
    args = parser.parse_args(argv)
    if args.self_test:
        return self_test(args)
    if args.download_model:
        return download_model_cli(args)
    if not is_loopback_host(args.host):
        print(f"Refusing to listen on non-loopback address {args.host!r}: this service is local only.", file=sys.stderr)
        return 2
    data_dir = Path(args.data_dir) if args.data_dir else None
    if data_dir is not None:
        data_dir.mkdir(parents=True, exist_ok=True)
        if not args.log_file:
            args.log_file = str(data_dir / "voice-service.log")
    fmt = "%(asctime)s %(levelname)s %(name)s: %(message)s"
    if args.log_file:
        # Started hidden: log to a file (metadata only, never audio or text). Keep it small.
        log_path = Path(args.log_file)
        try:
            if log_path.is_file() and log_path.stat().st_size > 1_000_000:
                os.replace(log_path, log_path.with_name(log_path.name + ".old"))
        except OSError:
            pass
        stream = open(log_path, "a", encoding="utf-8", buffering=1)
        sys.stdout = sys.stderr = stream
        logging.basicConfig(level=args.log_level.upper(), format=fmt, stream=stream, force=True)
    else:
        logging.basicConfig(level=args.log_level.upper(), format=fmt)
    if data_dir is None:
        import uvicorn

        uvicorn.run(create_app(prepare=args.prepare), host=args.host, port=args.port,
                    log_level=args.log_level.lower(), access_log=False, log_config=None)
        return 0
    return run_managed(args, data_dir)


def download_model_cli(args) -> int:
    import model_store

    if not args.data_dir:
        print("--download-model needs --data-dir", file=sys.stderr)
        return 2
    logging.basicConfig(level="INFO", format="%(asctime)s %(levelname)s %(name)s: %(message)s")
    store = model_store.ModelStore(Path(args.data_dir) / "models")
    done = threading.Event()

    def report():
        while not done.wait(5.0):
            p = store.progress.snapshot()
            print(f"  {p['phase']}: {p['downloaded_bytes'] / 1e6:.1f} / {p['total_bytes'] / 1e6:.1f} MB", flush=True)

    threading.Thread(target=report, daemon=True).start()
    started = time.monotonic()
    try:
        path = store.install()
    except model_store.DownloadError as e:
        print(f"DOWNLOAD_FAILED {e.code} {e.detail}", flush=True)
        return 1
    finally:
        done.set()
    print(f"MODEL_READY {path} ({time.monotonic() - started:.0f} s)", flush=True)
    return 0


def self_test(args) -> int:
    """Used by the release build and CI: proves the packaged runtime is complete on this OS/CPU."""
    import json
    import platform

    out: dict = {"service": SERVICE_NAME, "version": VERSION, "packaged": stt.FROZEN,
                 "python": platform.python_version(), "machine": platform.machine(), "system": platform.system()}
    ok = True
    for mod in ("numpy", "ctranslate2", "onnxruntime", "av", "tokenizers", "faster_whisper", "uvicorn", "fastapi",
                "certifi", "lifecycle", "model_store"):
        try:
            m = __import__(mod)
            out[mod] = getattr(m, "__version__", "ok")
        except Exception as e:  # report every missing piece, not just the first
            out[mod] = f"FAILED: {type(e).__name__}: {e}"
            ok = False
    try:
        import faster_whisper.vad as vad

        vad.get_vad_model()  # the bundled Silero VAD model (onnxruntime)
        out["vad"] = "ok"
    except Exception as e:
        out["vad"] = f"FAILED: {type(e).__name__}: {e}"
        ok = False
    try:
        import ssl

        import model_store

        model_store._ssl_context()
        out["tls"] = ssl.OPENSSL_VERSION
    except Exception as e:
        out["tls"] = f"FAILED: {type(e).__name__}: {e}"
        ok = False
    if args.self_test_wav:
        root = Path(args.data_dir) / "models" if args.data_dir else None
        t = stt.WhisperTranscriber(root)
        if t.find_local_model() is None:
            out["transcripts"] = "FAILED: no verified Whisper model in --data-dir"
            ok = False
        else:
            out["transcripts"] = {}
            for wav in args.self_test_wav:
                import base64

                pcm, _ = stt.decode_wav(base64.b64encode(Path(wav).read_bytes()).decode(), 30.0)
                started = time.monotonic()
                r = t.transcribe(pcm, "auto")
                r["seconds"] = round(time.monotonic() - started, 2)
                out["transcripts"][Path(wav).name] = r
    out["ok"] = ok
    print(json.dumps(out, ensure_ascii=False, indent=1))
    return 0 if ok else 1


def run_managed(args, data_dir: Path) -> int:
    """The game started us: single instance, OS-chosen port, registry, exit with the game."""
    import lifecycle
    import uvicorn

    log = logging.getLogger("genie.voice")
    lock = lifecycle.InstanceLock(data_dir / lifecycle.LOCK_NAME)
    if not lock.acquire():
        log.info("another voice service already runs for this user; exiting (code %d)", EXIT_ALREADY_RUNNING)
        return EXIT_ALREADY_RUNNING
    registry = data_dir / lifecycle.REGISTRY_NAME
    instance = args.instance_id or secrets.token_hex(8)
    server_box: dict = {}
    stopping = threading.Event()

    def request_stop(reason: str) -> None:
        if stopping.is_set():
            return
        stopping.set()
        log.info("shutting down: %s", reason)
        t = getattr(app.state, "transcriber", None)
        if t is not None and hasattr(t, "cancel"):
            t.cancel()
        srv = server_box.get("server")
        if srv is not None:
            srv.should_exit = True
        lifecycle.hard_exit_after(10.0)

    watcher = lifecycle.ClientWatcher(request_stop)
    if args.parent_pid and not watcher.add(args.parent_pid, parent=True):
        log.error("the game process %d is not running; exiting", args.parent_pid)
        lock.release()
        return 1
    session = Session(instance=instance, key=secrets.token_urlsafe(32), watcher=watcher, on_shutdown=request_stop)
    family = socket.AF_INET6 if ":" in args.host else socket.AF_INET
    sock = socket.socket(family, socket.SOCK_STREAM)
    try:
        sock.bind((args.host.strip("[]"), args.port))
        sock.listen(64)
    except OSError as e:
        log.error("could not listen on %s:%d (%s)", args.host, args.port, type(e).__name__)
        sock.close()
        lock.release()
        return EXIT_BIND_FAILED
    port = sock.getsockname()[1]
    app = create_app(prepare=False, session=session, model_root=str(data_dir / "models"))
    config = uvicorn.Config(app, log_level=args.log_level.lower(), access_log=False, log_config=None,
                            timeout_graceful_shutdown=3)
    server = uvicorn.Server(config)
    server_box["server"] = server

    def announce() -> None:
        # Publish the registry only once requests are really being served.
        while not server.started and not stopping.is_set():
            time.sleep(0.05)
        if stopping.is_set():
            return
        lifecycle.write_registry(registry, {"service": SERVICE_NAME, "version": VERSION, "instance": instance,
                                            "pid": os.getpid(), "port": port, "host": args.host,
                                            "session": session.key, "started": int(time.time())})
        log.info("voice service ready on %s:%d (instance %s, pid %d)", args.host, port, instance, os.getpid())
        if args.prepare and app.state.transcriber is not None:
            app.state.transcriber.prepare_async()

    threading.Thread(target=announce, name="announce", daemon=True).start()
    watcher.start()
    try:
        server.run(sockets=[sock])
    finally:
        stopping.set()
        watcher.stop()
        lifecycle.remove_registry(registry, instance)
        lock.release()
        log.info("voice service stopped")
    return 0


if __name__ == "__main__":
    sys.exit(main())
