# Genie AI backend (optional "Online AI" provider)

Small FastAPI service used by the game's Genie assistant when the provider is set to
**Online** or **Auto**. The game works without it (Local AI → Offline FAQ).

API keys are read **only** from this server's environment. Nothing secret is ever put in
GDScript, Godot resources, exported builds or Git.

This file is the backend reference (providers, API, errors, security, tests). Installation,
Gemini key setup and voice setup are in [docs/AI_SETUP.md](../docs/AI_SETUP.md). In short:

```powershell
cd backend
uv venv .venv --python 3.12            # or: python -m venv .venv
uv pip install --python .venv\Scripts\python.exe -r requirements.txt
.venv\Scripts\python.exe -m uvicorn main:app --host 127.0.0.1 --port 8000
```

Check it with `curl.exe http://127.0.0.1:8000/health`. Every setting is listed with placeholder
values in `.env.example`.

## Providers

| `GENIE_PROVIDER` | What answers | Credentials |
|---|---|---|
| `mock` (default) | Deterministic text built from the facts the game sends. **Not a language model**; the game labels it "Online AI (Mock Provider - not a real LLM)". | none |
| `gemini` | Google Gemini through the official `google-genai` SDK (`GENIE_GEMINI_MODEL`, default `gemini-3.5-flash-lite`: stable, free-tier Flash-Lite). Async, JSON-schema output, max 400 output tokens, one attempt (no SDK retries). The game labels answers "Online AI — Google Gemini (model)". | `GEMINI_API_KEY` in `backend/.env` or the server environment |
| `anthropic` | Claude through the official `anthropic` SDK (`GENIE_ANTHROPIC_MODEL`, default `claude-opus-5-5`, low effort, JSON-schema output). | `ant auth login`, or set `ANTHROPIC_API_KEY` in the server environment |

The mock provider exists so the HTTP pipeline can be tested without credentials or a paid
plan. The Gemini and Anthropic providers are implemented and unit-tested with mocked
credentials and SDK responses; live calls have **not** been run by the project tooling (see
"Live Gemini test" below for doing it yourself).

### Gemini

Key setup (your own free-tier key in the git-ignored `backend/.env`): see
[docs/AI_SETUP.md](../docs/AI_SETUP.md#online-ai-backend-optional). With the key in place,
`/health` shows `"provider":"gemini"` and `"ready":true` (`"ready":false` means the key is
missing; the key itself is never shown).

Model choice: `gemini-3.5-flash-lite` is listed as Stable and "Free of charge" on the free tier
in Google's model and pricing pages (checked Dec 2026). If Google retires it, set
`GENIE_GEMINI_MODEL` to another free-tier Flash / Flash-Lite model from
<https://ai.google.dev/gemini-api/docs/models>; no code change is needed.

What is sent to Gemini: only the chat question, the short game facts the game selected for it,
and up to 2 earlier turns for follow-ups. Microphone audio is never sent; it is transcribed by
the local `/stt` endpoint.

| Gemini failure | Backend answer | Game behaviour |
|---|---|---|
| no / placeholder key | `/health` `ready:false`; `/chat` 502 `upstream_not_configured` (Gemini not called) | Online skipped, falls back to Local AI → FAQ |
| invalid key, 401/403 | 502 `upstream_auth_error` | fallback; backend paused 30 s |
| quota exhausted / 429 | 429 `upstream_quota_exhausted` or `upstream_rate_limited`, `Retry-After` from Gemini's RetryInfo | fallback; online paused ≥30 s (or Retry-After) |
| model not found / retired | 502 `upstream_model_unavailable` | fallback; change `GENIE_GEMINI_MODEL` |
| 5xx / overloaded | 502 `upstream_status_5xx` | fallback |
| network error | 502 `upstream_unreachable` | fallback |
| slower than `GENIE_UPSTREAM_TIMEOUT_SEC` | 504 `upstream_timeout` | fallback |
| not JSON / wrong fields / cut off (MAX_TOKENS) / safety block | 502 `malformed_model_output` / `upstream_truncated` / `upstream_refusal` | fallback |

### Live Gemini test (manual, uses your free quota: a few requests)

With the backend running as above:
```powershell
$body = '{"message":"What is Aladdin''s special ability?","language":"en","intent":"special_ability","facts":["Aladdin''s special ability is a Wind Magic projectile: 22 damage, costs 35 energy, cooldown 1.8 s."]}'
Invoke-RestMethod -Method Post -Uri http://127.0.0.1:8000/chat -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body))
```
Expect `provider : gemini` and a short reply. Then in the game: Genie screen → provider
**Online AI** → the backend label shows "online — Google Gemini (gemini-3.5-flash-lite)" and
answers show "Source: Online AI — Google Gemini (...)". The server log shows one line per
request with provider, intent, language, cache hit and latency, never the key or the text.

## API

`GET /health` → `{"status":"ok","provider":"mock","model":"mock-genie-v1","ready":true,"version":"1.0.0","stt":{...}}`

`POST /chat`

```json
{"message": "What is Aladdin's special ability?", "language": "en", "intent": "special_ability",
 "facts": ["..."], "history": [{"role": "user", "content": "..."}],
 "knowledge_version": "2026.12.03-1", "client_request_id": "12"}
```

→ `{"reply", "language", "intent", "suggested_questions", "provider", "model"}`

| Status | Meaning |
|---|---|
| 413 | body larger than `GENIE_MAX_BODY_BYTES` |
| 422 | validation failed (message 1–300 chars, language `en`/`ar`, known intent, ≤14 facts of ≤400 chars, ≤4 history turns) |
| 429 | per-client rate limit (`GENIE_RATE_LIMIT_PER_MINUTE`), with `Retry-After` |
| 502 | provider auth, refusal, truncation or malformed model JSON |
| 504 | provider timeout (`GENIE_UPSTREAM_TIMEOUT_SEC`) |

The client never trusts the model to label itself: the game derives the source label from
the `provider` field, and still grounding-checks every reply against its own game data.

### Speech-to-text (optional, offline)

Install the voice extra once (adds faster-whisper; the multilingual `small` Whisper model,
~480 MB, downloads on the first transcription into the Hugging Face cache, outside the repo):

```powershell
uv pip install --python .venv\Scripts\python.exe -r requirements-voice.txt
```

`POST /stt` with `{"audio_wav_base64": "<16 kHz mono 16-bit WAV>", "language": "auto"|"en"|"ar"}`
→ `{"text", "language", "language_probability", "duration_sec", "provider": "faster-whisper", "model"}`.
`/health` reports `"stt": {"available", "provider", "model", "loaded"}`.

| Status | Meaning |
|---|---|
| 501 | faster-whisper not installed (`stt_unavailable`) |
| 413 | body over `GENIE_STT_MAX_BODY_BYTES` or audio longer than `GENIE_STT_MAX_AUDIO_SEC` (15 s) |
| 422 | not base64 / not a WAV / not 16 kHz mono 16-bit / shorter than 0.3 s / bad language |
| 429 | STT rate limit (`GENIE_STT_RATE_LIMIT_PER_MINUTE`) or another transcription running (`stt_busy`) |
| 504 | transcription slower than `GENIE_STT_TIMEOUT_SEC` |

Transcription runs on this machine (CPU, int8 by default; `GENIE_STT_DEVICE=cuda` needs the
CUDA/cuDNN libraries). Audio is decoded in memory, never written to disk, never logged and
never sent anywhere; logs contain only language, duration and timing. In auto mode, if
Whisper detects a language other than English or Arabic, the clip is re-transcribed in the
likelier of the two. The first request is slower because it loads the model (~3–5 s once).

## Security notes

- Binds to `127.0.0.1` by default. **Do not expose it publicly as-is.** If you must, put it
  behind a reverse proxy with HTTPS (e.g. Caddy or nginx with a certificate), add
  authentication (e.g. a shared bearer token checked in a middleware, or the proxy's auth),
  and keep the rate limit on. Never ship the provider key to players.
- Logs record metadata only (provider, intent, language, cache hit, latency, request id),
  never message text or keys.
- Player text is wrapped in `<<< >>>` delimiters and treated as data in the system prompt;
  model output is plain text that the game displays. It is never executed and cannot change
  gameplay.

## Tests

```powershell
cd backend
.venv\Scripts\python.exe -m pytest -q tests
```

No network or credentials are needed: provider SDKs are mocked and keys are fake. Because
`main.py` loads `backend/.env` at import, run the tests with `$env:GENIE_PROVIDER = "mock"` and a
fake `$env:GEMINI_API_KEY` if your `.env` holds a real key (`python-dotenv` never overrides
variables that are already set). For the Godot live-backend tests, start a separate mock backend
the same way on another port and set `GENIE_TEST_BACKEND_URL` to it.

Real Whisper tests are opt-in (they need the downloaded
model and two spoken clips, which are not committed):

```powershell
$env:GENIE_STT_REAL = "1"
$env:GENIE_STT_TEST_WAV_DIR = "C:\path\to\clips"   # en_q.wav and ar_q.wav, 16 kHz mono 16-bit
.venv\Scripts\python.exe -m pytest -q tests/test_stt.py -k real
```
