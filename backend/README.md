# Genie local voice service

Small FastAPI service that turns the Genie's push-to-talk recordings into text with
**faster-whisper**, on this computer. It is the only Python part of the project and it is
optional: without it the game, the typed Genie chat and read-aloud all work; only the MIC button
is off.

- Listens on **127.0.0.1 only** (it refuses `--host` values that are not loopback and answers
  403 to non-local clients). Nothing is sent to any other machine.
- No chat, no cloud AI, no API keys, no `.env` file. Settings come from command-line flags and
  optional `GENIE_STT_*` environment variables with safe defaults.
- The Whisper model (`small`, 486,212,372 bytes, MIT) downloads **once** from a pinned Hugging Face
  revision into the Hugging Face cache, without a token; after that it is loaded from the cache
  with network access disabled. Hugging Face telemetry is disabled.

`Run_Game.bat` creates the environment, starts the service on a free port (8000–8010) while the
game runs and stops it afterwards. Manually:

```powershell
py -3.12 -m venv backend\.venv
backend\.venv\Scripts\python.exe -m pip install -r backend\requirements.txt
backend\.venv\Scripts\python.exe backend\main.py --port 8000 --prepare
```

Start the game with `-- --voice-port=8000` if you use another port than 8000.

## Command line

| Flag | Default | Meaning |
|---|---|---|
| `--host` | `127.0.0.1` | loopback addresses only (`127.0.0.1`, `::1`, `localhost`) |
| `--port` | `8000` | TCP port |
| `--prepare` | off | download (if missing) and load the speech model at start-up instead of on the first request |
| `--log-file` | console | log file (the launcher uses `backend/.runtime/voice-service.log`) |
| `--log-level` | `info` | |

Optional environment: `GENIE_STT_MODEL` (`small`), `GENIE_STT_DEVICE` (`cpu`; `cuda` needs CUDA
libraries), `GENIE_STT_COMPUTE_TYPE` (`int8`), `GENIE_STT_MODEL_DIR` (download folder instead of
the Hugging Face cache), `GENIE_STT_MAX_BODY_BYTES` (1,000,000), `GENIE_STT_MAX_AUDIO_SEC` (15),
`GENIE_STT_TIMEOUT_SEC` (60), `GENIE_STT_RATE_LIMIT_PER_MINUTE` (12).

## API

`GET /health` →
`{"status":"ok","service":"genie-voice","version":"2.0.0","stt":{"available","state","provider","model","loaded","error",…}}`.
`state` is `missing`, `downloading` (with byte progress), `installed`, `loading`, `ready`, or `error`.

`POST /stt/prepare` → starts the model download/load in the background (idempotent).

`POST /stt` with `{"audio_wav_base64": "<16 kHz mono 16-bit WAV>", "language": "auto"|"en"|"ar"}` →
`{"text", "language", "duration_sec", "processing_ms", "model"}`.

| Status | `error` | When |
|---|---|---|
| 400 | `invalid_content_length` | bad `Content-Length` header |
| 403 | `forbidden_non_local_client` | request from another machine |
| 413 | `request_too_large` / `audio_too_long` | over the body or audio limit |
| 422 | `invalid_audio_encoding` / `invalid_wav` / `unsupported_wav_format` / `audio_too_short` | not a usable 16 kHz mono 16-bit WAV (or request validation error) |
| 429 | `rate_limited` / `stt_busy` | too many requests / another transcription running |
| 501 | `stt_unavailable` | faster-whisper not installed |
| 503 | `stt_model_downloading` / `stt_model_missing` | speech model not ready yet (download started) |
| 504 | `stt_timeout` | slower than the timeout |
| 500 | `stt_failed` | transcription error |

Logs record request metadata only (sizes, durations, codes) — never audio or transcripts. Audio is
processed in memory and never written to disk.

## Tests

```powershell
backend\.venv\Scripts\python.exe -m pip install -r backend\requirements-dev.txt
backend\.venv\Scripts\python.exe -m pytest -q backend\tests
```

`tests/conftest.py` blocks every non-loopback network connection during the tests; the Whisper
model and its download are faked. Opt-in check with the real cached model (no network):

```powershell
$env:GENIE_STT_REAL = "1"
$env:GENIE_STT_TEST_WAV_DIR = "C:\path\to\clips"   # optional: en_q.wav and ar_q.wav, 16 kHz mono 16-bit
backend\.venv\Scripts\python.exe -m pytest -q backend\tests\test_stt.py -k real
```

Dependencies: FastAPI, Pydantic, Uvicorn, NumPy, faster-whisper (CTranslate2) — MIT/BSD/Apache-2.0.
