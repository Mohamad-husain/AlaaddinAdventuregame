# AI Setup Guide (Local NobodyWho + optional Online backend)

The Genie assistant is a hybrid: **Genie UI → AIService → Local AI (NobodyWho) or Online AI
(optional backend) → Offline FAQ**. Pick the provider on the Genie screen (left panel,
"AI PROVIDER"):

| Mode | Order tried | Needs |
|---|---|---|
| Local AI (default) | Local model → Offline FAQ | the GGUF model below |
| Online AI | Backend → Local model → Offline FAQ | the backend in `backend/` running |
| Auto | Backend → Local model → Offline FAQ | either; works with neither |

Every answer shows its source: **Local AI**, **Online AI**, **Online AI (Mock Provider - not a
real LLM)**, **Cache**, **Verified Game Guide (non-AI)** or **Offline FAQ (non-AI)**. Controls
questions and out-of-scope questions are always answered from verified game data. AI answers
that mention numbers, characters or a language not supported by the game data are replaced with
verified data and labeled that way. Full design: [ROLE4_AI_INTEGRATION.md](ROLE4_AI_INTEGRATION.md).

The provider choice and backend URL are saved in `user://ai_settings.cfg` (per player, not in Git).

This guide is only about the Genie chat assistant. The **Player VS AI** combat opponent needs no
setup: it is an offline state machine in the game itself (`scripts/controllers/BotController.gd`)
and never uses the model or the backend. Design: [ROLE4_AI_INTEGRATION.md](ROLE4_AI_INTEGRATION.md#15-player-vs-ai-combat-opponent).

# Local AI (NobodyWho + GGUF)

## NobodyWho Plugin Details
- **Plugin:** NobodyWho Godot GDExtension
- **Installed Version:** `13.0.0` (`nobodywho-godot-v13.0.0`)
- **Source:** https://github.com/nobodywho-ooo/nobodywho/releases/tag/nobodywho-godot-v13.0.0
- **Minimum Godot Version:** `4.6` (tested and verified on **Godot 4.7.2 Standard**)
- **Installation Path:** `addons/nobodywho/` (`nobodywho.gdextension` + platform libraries)

### Reinstalling on a teammate's computer
From the project root on Windows, double-click `setup.bat`; from PowerShell 7 on macOS/Linux, run `./setup.ps1`. The root installer checks Godot 4.7.2 Standard, installs the host platform's v13.0.0 native library from the official NobodyWho GitHub release, verifies its official release digest when available, downloads the pinned model, and verifies the published SHA-256 and expected file size. It preserves the existing GDScript integration and extension descriptor. Restart Godot when installation finishes. If release metadata or archive layout changes, the script stops with an error instead of guessing.

### Exposed NobodyWho v13.0.0 Classes Used
- `NobodyWhoModel.create(path: String, config: Dictionary)` — loads `.gguf` weights asynchronously without blocking the main thread.
- `NobodyWhoChat.create(model, config: Dictionary)` — initializes conversation context with `system_prompt`, `n_ctx`, `n_threads`, `sampler`, and `context_shift`.
- `NobodyWhoChat.ask(prompt: String)` -> `NobodyWhoTokenStream` — streams tokens asynchronously via `stream.next_token()` and supports cancellation via `chat.stop_generation()` and reset via `chat.reset_history()`.

## Selected GGUF Model
`Qwen2.5-1.5B-Instruct` `Q4_K_M` (Apache-2.0, 1,117,320,736 bytes), stored as
`models/qwen2.5-1.5b-instruct-q4_k_m.gguf`. `setup.bat` downloads and checksums it; the manual
download command, source links and path-resolution order are in
[models/README.md](../models/README.md). Git ignores `*.gguf`, so the model is never committed.

## Hardware Requirements
- **Minimum:** 4-core CPU, 8 GB RAM (CPU fallback works automatically if no Vulkan GPU is present)
- **Recommended:** Vulkan-capable GPU (e.g., NVIDIA RTX 3060 / AMD / Intel Arc) + 16 GB RAM for fast token streaming

## Model Configuration   Exported Builds
- Do **not** hardcode machine-specific paths; `AIService.resolve_model_path()` searches the
  locations listed in [models/README.md](../models/README.md).
- **For Exported Windows Builds:** Copy the `models/` folder containing `qwen2.5-1.5b-instruct-q4_k_m.gguf` next to `exports/windows/AladdinBattleOfAgrabah.exe` (i.e., `exports/windows/models/qwen2.5-1.5b-instruct-q4_k_m.gguf`). The game runs fully without the model too, offering a clearly labeled **Offline FAQ Fallback** in the Genie AI Assistant screen.

## Online AI backend (optional)

```powershell
cd backend
uv venv .venv --python 3.12            # or: python -m venv .venv
uv pip install --python .venv\Scripts\python.exe -r requirements.txt
.venv\Scripts\python.exe -m uvicorn main:app --host 127.0.0.1 --port 8000
```

Without credentials it runs the **mock** provider (labeled as not a real LLM in the game).

**Real AI with Google Gemini (free tier):** create a key at https://aistudio.google.com/apikey
(personal account, no billing), then create `backend/.env` (git-ignored) and type into it:
```
GENIE_PROVIDER=gemini
GEMINI_API_KEY=<your key>
GENIE_GEMINI_MODEL=gemini-3.5-flash-lite
```
Restart the backend and choose **Online AI** or **Auto** in the game. The backend label shows
"online — Google Gemini (gemini-3.5-flash-lite)" and answers say
"Source: Online AI — Google Gemini (...)". If the key is missing the label says the key is not
set and the game uses the local model; quota or key errors also fall back automatically.
Gemini answers go through the same fact check as local answers. Microphone audio is never sent
to Gemini (speech-to-text stays local).

Claude is also supported (`GENIE_PROVIDER=anthropic`, `ant auth login` or `ANTHROPIC_API_KEY`).
Keys stay on the server and are never put in the game. See
[backend/README.md](../backend/README.md) for API, error codes, limits and security notes.

## Optional voice: text-to-speech

The Genie screen has a **Read replies aloud** toggle (off by default). It uses the operating
system's voices through Godot's `DisplayServer.tts_*` API (enabled by
`audio/general/text_to_speech=true` in `project.godot`). Arabic replies need an Arabic system
voice (Windows: Settings → Time & language → Speech → add a voice). If no voice is installed,
the toggle is disabled or does nothing.

## Optional voice: speech-to-text (MIC button)

Speak a question in English or Arabic; the words appear in the input box so you can check and
edit them before pressing **SEND**. Nothing is sent automatically.

Setup (once):
```powershell
cd backend
uv pip install --python .venv\Scripts\python.exe -r requirements-voice.txt   # adds faster-whisper
.venv\Scripts\python.exe -m uvicorn main:app --host 127.0.0.1 --port 8000
```
The backend must be running for voice input in **every** provider mode (Local included), because
transcription happens in the backend process on this PC. The multilingual Whisper `small` model
(~480 MB) downloads once from Hugging Face on the first transcription into the Hugging Face cache
(outside the repository); after that it works offline. No API key or account is needed.

Use: press **MIC**, wait for "Listening...", ask your question, press the button again (it shows
the elapsed time) to finish. It stops by itself after 15 s. Press it during "Turning your speech
into text..." (**CANCEL**) or press **Esc** to cancel. The small picker next to it chooses
**Auto** (Whisper detects English/Arabic), **EN** or **AR**; choosing the language gives better
Arabic results.

Privacy: the microphone is opened only after you press MIC and closed when you finish or cancel.
Audio is kept in memory, sent only to the local backend (`127.0.0.1`), never saved to disk and
never uploaded to any external service. Godot reads the microphone through its direct input API
(`audio/driver/enable_input=true`), so it is never played back through the speakers.

Messages you may see: "No microphone found", "Could not open the microphone" (Windows Settings →
Privacy & security → Microphone → allow desktop apps), "I heard only silence", "Voice input
needs the local Genie backend running", "...needs the backend's optional voice package".

## Testing   Troubleshooting
Run from the project root:
```powershell
$GodotConsole = "C:\Program Files\Godot_v4.7.2-stable_win64_console.exe"
& $GodotConsole --headless --path . --script res://tests/test_ai_prompt.gd       # real model, correctness checks
& $GodotConsole --headless --path . --script res://tests/test_ai_integration.gd  # pipeline, no model needed
& $GodotConsole --headless --path . --script res://tests/test_genie_ui.gd        # Genie screen
& $GodotConsole --headless --path . --script res://tests/test_stt.gd             # speech-to-text (no mic needed)
& $GodotConsole --headless --path . --script res://tests/test_gemini_client.gd   # Gemini handling (local stub, no key)
& $GodotConsole --headless --fixed-fps 60 --path . res://tests/BotAITest.tscn    # VS AI combat bot (not the Genie)
cd backend; .venv\Scripts\python.exe -m pytest -q tests                            # backend
```

**Do not spend Gemini quota in tests.** Live-backend sections use `GENIE_TEST_BACKEND_URL`. Start
a separate mock backend for them; the real key is not loaded because existing variables win
over `.env`:

```powershell
$env:GENIE_PROVIDER = "mock"; $env:GEMINI_API_KEY = "fake"
cd backend; .venv\Scripts\python.exe -m uvicorn main:app --host 127.0.0.1 --port 8799   # keep running
# in the test terminal:
$env:GENIE_TEST_BACKEND_URL = "http://127.0.0.1:8799"
```

`test_ai_integration.gd` skips its live section when the backend reports a real provider, unless
`GENIE_TEST_ALLOW_REAL_PROVIDER=1`. `test_genie_ui.gd` never uses `127.0.0.1:8000`. `test_stt.gd`
adds a live Whisper section when the backend (with faster-whisper) is running and
`GENIE_STT_TEST_WAV_DIR` points to `en_q.wav` / `ar_q.wav` clips; otherwise it reports SKIP.

Open the project in Godot 4.7.2 Standard, open the Genie AI Assistant, wait for model loading, and submit an English or Arabic question. Check the "Source:" line under each answer.
- **Model not found:** Verify `.gguf` exists inside `models/` and filename matches or is the only `.gguf` in `models/`.
- **Slow first response:** The initial prompt prefills the system prompt KV cache; subsequent turns are much faster.
- **No GPU:** NobodyWho automatically falls back to CPU if Vulkan is unavailable.
- **"Backend: offline":** start the backend, or switch to Local. After a failure the game waits 30 s before trying the backend again.
- **"The Genie needs a breather":** the client allows one AI request per 1.5 s and 8 per minute.
