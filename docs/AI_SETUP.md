# AI Setup Guide (fully local Genie)

The Genie assistant runs **entirely on the player's computer**:

```
Genie screen ─► AIService ─► local model (NobodyWho + Qwen2.5-1.5B-Instruct GGUF) ─► validated answer
                         └─► Offline FAQ (verified game data, non-AI) while the model is missing,
                             downloading, verifying, loading, timed out or gave an unusable answer
```

There is no cloud AI provider, no account, no API key and no `.env` file. Questions, answers and
microphone audio never leave the PC. The only network traffic is the download of public files:
the GGUF model and the Whisper speech model (both by the game; in the released game the voice
packages are bundled), and, from source, the NobodyWho engine DLL and the voice packages (by
`Run_Game.bat`), each from a pinned official source.

This guide is only about the Genie chat assistant. The **Player VS AI** combat opponent needs no
setup: it is an offline state machine (`scripts/controllers/BotController.gd`) that never uses the
model. Design: [ROLE4_AI_INTEGRATION.md](ROLE4_AI_INTEGRATION.md).

## What is downloaded, and where

| Item | Size | Source (pinned) | Stored in | Licence |
|---|---|---|---|---|
| Qwen2.5-1.5B-Instruct Q4_K_M GGUF | 1,117,320,736 B (1.12 GB) | Hugging Face `Qwen/Qwen2.5-1.5B-Instruct-GGUF`, revision `a615a81…`; SHA-256 `6a1a2eb6…4e9407e` | `models/` (running from the project) or `user://models/` (exported build) | Apache-2.0 |
| NobodyWho v13.0.0 Windows DLL | 143,583,232 B | GitHub release `nobodywho-godot-v13.0.0`; SHA-256 `19e56978…c2ba6c` | `addons/nobodywho/` | EUPL-1.2 |
| Voice packages (faster-whisper, CTranslate2, FastAPI, …) | ≈ 200 MB installed | PyPI | `backend/.venv/` | MIT / BSD / Apache-2.0 |
| Whisper `small` (faster-whisper) | 486,212,372 B | Hugging Face `Systran/faster-whisper-small`, revision `536b066…` | released game: `user://voice/models/`; from source: Hugging Face cache (`%USERPROFILE%\.cache\huggingface\hub`) | MIT |
| Godot 4.7.2 portable (only if not installed and you agree) | ≈ 70 MB zip | GitHub `godotengine/godot-builds`, SHA-512 pinned | `.tools/godot/` | MIT |

None of these are committed to Git (`.gitignore`), and the model is excluded from exports.

## Automatic model download (in the game)

`autoload/LocalModelManager.gd` runs at start-up (not in headless/test runs):

1. **Find:** looks for `qwen2.5-1.5b-instruct-q4_k_m.gguf` in, in order: the path in
   Settings (`custom_model_path`, optional) → `<game folder>/models/` (exported builds) →
   `res://models/` (running from the project) → `user://models/`.
2. **Verify:** size + GGUF header, then SHA-256 on a worker thread (≈ 3–4 s the first time). The
   result is remembered in `user://ai_models/verified_models.cfg` (path, size, modification time,
   hash), so later launches skip hashing until the file changes. A file that fails is never loaded.
3. **Download** (only when no valid file exists): a worker-thread HTTPS download streamed in
   1 MB chunks to `<file>.part` — never held in memory — with the SHA-256 computed while it is
   written. A card in the corner of the menus shows percent, MB, speed and time left, with
   Cancel/Resume and Retry; the Genie screen shows the same status. Interrupted downloads resume
   with an HTTP `Range` request (or restart safely if the server ignores it). Before starting, free
   disk space is checked. Network errors and stalls (20 s connect, 30 s without data) retry
   automatically after 5, 15 and 45 s; then a **Retry** button remains. A cross-process lock file
   (pid + heartbeat) prevents two game instances downloading the same file; a stale lock is taken over.
4. **Promote:** when size and SHA-256 match, the `.part` file is renamed to the final name in one
   step. A wrong checksum deletes the partial file; an invalid existing model is kept aside as
   `<file>.invalid-<time>` instead of being deleted silently.
5. **Load:** the model then loads automatically (not during a match; it waits until you leave
   the battle), and answers switch from **Offline FAQ — non-AI** to **Local AI**.

Cancelling keeps the partial file (Resume continues from it) and is remembered, so the game does
not restart the download on its own until you press Resume. Start the game with
`-- --no-model-download`, or set `ALADDIN_NO_MODEL_DOWNLOAD=1`, to never download automatically.

**Exported builds** never write inside the `.pck`: they download into `user://models/`
(`%APPDATA%\Godot\app_userdata\Aladdin- Battle of Agrabah\models`), or use a model placed in a
`models` folder next to the `.exe`.

**Offline distribution:** copy `models/qwen2.5-1.5b-instruct-q4_k_m.gguf` next to the game
(project: `models/`; export: `<exe folder>/models/`) — e.g. a ZIP prepared with
`setup.bat -DownloadModel`. The game verifies it once and never goes online for it.

## NobodyWho engine

NobodyWho Godot GDExtension **v13.0.0** (`addons/nobodywho/`, minimum Godot 4.6, tested on 4.7.2).
The descriptor and scripts are in Git; the native DLL is installed by `Run_Game.bat`/`setup.bat`
from the official release and checked against the pinned SHA-256. If it is missing, the game
runs normally and the Genie uses its Offline FAQ ("local AI engine not installed").

Used API: `NobodyWhoModel.create(path, config)` (async load), `NobodyWhoChat.create(model, config)`,
`chat.ask(text)` → token stream, `stop_generation()`, `reset_history()`.

Hardware: 4-core CPU and 8 GB RAM work (CPU inference); a Vulkan GPU makes answers faster. With
an RTX 3050 the model loads in ≈ 3 s and answers in ≈ 0.5 s.

## Voice

**Text-to-speech** (*Read replies aloud*) uses the voices installed in Windows through Godot; no
install. Arabic replies need an Arabic Windows voice (Settings → Time & language → Speech); without
one the toggle explains that no matching voice exists.

**Speech-to-text** (MIC button) uses the local voice service in `backend/` (FastAPI +
faster-whisper, listening on `127.0.0.1` only).

### Released game (v1.0.1 and later): automatic

The ZIP contains a self-contained build of the service (`voice/genie-voice/` on Windows,
`Contents/Resources/voice/<arm64|x86_64>/genie-voice/` inside the macOS app; PyInstaller one-dir,
pinned versions, built by `tools/release/voice/build_voice_runtime.py`). No Python is involved.
`autoload/VoiceRuntime.gd`:

- starts it hidden at game start (`--data-dir user://voice --parent-pid <game>`); it binds
  `127.0.0.1` on a port the OS picks, so port conflicts cannot happen;
- verifies it: the service writes `user://voice/voice-service.json` (service, version, instance,
  pid, port, per-launch session key); every request except `/health` needs that key, and the Host
  header must be loopback. A file lock allows one service per user: a second game window attaches
  to the running one instead of starting another;
- downloads the speech model in the background before the Genie model
  (`user://voice/models/faster-whisper-small-536b0662742c/`, 486,212,372 bytes, pinned revision,
  every file SHA-256-checked, `.part` files resume, retries after 3/10/30/60 s, disk-space check);
- restarts the service if it dies, retries failed setups automatically (20 s, 1, 3, 10 min) and
  offers **RETRY VOICE SETUP**;
- stops it when the game closes. The service also exits by itself when no game process is left.

Status line: *Preparing voice recognition...*, *Downloading voice model... 37% (180 MB of 486 MB)*,
*Voice ready.*, *Microphone permission required.*, *Voice setup failed* + **RETRY VOICE SETUP**.
The MIC button is enabled only at *Voice ready.*; the microphone opens only when it is pressed.
Log: `user://voice/voice-service.log` (metadata only, no audio or text). `--no-voice` turns the
runtime off. Developers can point the editor at a build with `ALADDIN_VOICE_RUNTIME=<exe>`.

### From source: `Run_Game.bat`

`Run_Game.bat` prepares and starts the Python service while the game runs:

- finds Python 3.9–3.13 (`py` launcher or `python`), creates `backend\.venv`, and installs
  `backend/requirements.txt` only if a package import fails;
- picks the first free port 8000–8010 (or reuses a running Genie voice service) and passes it to
  the game (`-- --voice-port=N`);
- starts `main.py --prepare` hidden; the service downloads the Whisper `small` model once
  (pinned revision, no token) if it is not cached, otherwise loads it from the cache with network
  access disabled;
- writes `backend/.runtime/voice-service.json` (pid, start time, port) and stops that process when
  the game closes — only it, after checking pid, start time and command line.

The Genie screen shows *Voice input: ready / preparing / downloading speech model / off*. Without
Python, without a microphone, or while the speech model downloads, the MIC button explains why
and typing keeps working. Audio stays in memory and is sent only to `127.0.0.1`.

Manual start (any OS): `backend/.venv/Scripts/python.exe backend/main.py --port 8000` (add
`--prepare` to download the speech model at start-up). API: [backend/README.md](../backend/README.md).

## Testing

```powershell
$G = "C:\Path\To\Godot_v4.7.2-stable_win64_console.exe"
& $G --headless --path . --script res://tests/test_model_provisioning.gd   # download logic, local test server only
& $G --headless --path . --script res://tests/test_ai_integration.gd       # Genie pipeline (fake local model)
& $G --headless --path . --script res://tests/test_genie_ui.gd             # Genie screen and status panel
& $G --headless --path . --script res://tests/test_stt.gd                  # voice client
& $G --headless --path . --script res://tests/test_ai_prompt.gd            # real local model (needs the GGUF)
& $G --headless --path . -- --smoke-test-ai                                 # start-up + model smoke test
backend\.venv\Scripts\python.exe -m pip install -r backend\requirements-dev.txt   # once, for pytest
backend\.venv\Scripts\python.exe -m pytest -q backend\tests                # voice service
```

`test_model_provisioning.gd` serves small generated files from an HTTP server inside the test on
127.0.0.1 (normal, no-Range, slow, truncated, silent, wrong size, redirect and error responses);
it never downloads the real model. The backend tests block every non-loopback connection.
Opt-in real Whisper test: `GENIE_STT_REAL=1` (uses the cached model offline).

## Troubleshooting

| Symptom | Fix |
|---|---|
| Card says *Download failed — retry available* | Check the connection and press **Retry**; free disk space if it says so. |
| *Local AI engine not installed* | Run `Run_Game.bat` or `setup.bat` (installs the NobodyWho DLL). Restart the game. |
| Download keeps stopping on a slow network | It resumes automatically; or copy the model into `models/` (see Offline distribution). |
| Model in `models/` but the Genie still uses the FAQ | The file failed size/SHA-256 verification; delete it (or let the game re-download). |
| *Voice setup failed* (released game) | Needs internet once for the 486 MB speech model; press **RETRY VOICE SETUP**. Log: `user://voice/voice-service.log`. |
| *Microphone permission required.* | Windows: Settings → Privacy & security → Microphone (also *Let desktop apps access your microphone*). macOS: System Settings → Privacy & Security → Microphone. |
| *Voice input: off* (from source) | Install Python 3.12 (`winget install Python.Python.3.12`) and start with `Run_Game.bat`. |
| *Voice input: downloading speech model* | First use only (≈ 486 MB); MIC works when it finishes. |
| Voice service log | `backend\.runtime\voice-service.log` (metadata only, no audio or text). |
| Launcher cannot find Godot | Pass `-GodotExecutable "C:\…\Godot_v4.7.2-stable_win64.exe"` to `Run_Game.bat`, or set `ALADDIN_GODOT`. |
