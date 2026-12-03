# Aladdin: Battle of Agrabah

A 2D 1 VS 1 arcade fighting game set in Agrabah, built with **Godot 4.7.2 Standard** (GDScript,
Compatibility renderer). Fight a computer opponent on Easy, Medium or Hard, or a friend on the same
computer. A **Genie AI assistant** answers questions about the game in English and Arabic, using a
local language model, an optional online model (Google Gemini) or a built-in offline FAQ.

University project, Group 5 (roles in [docs/TEAM_WORKFLOW.md](docs/TEAM_WORKFLOW.md)).

## Features

- Four fighters, four arenas with platforms and hazards, best-of-3 matches with sudden-death rounds.
- **Player VS AI** with three difficulty levels, fully offline.
- **Local Multiplayer**: two players on one keyboard, or two gamepads.
- Movement, jump, crouch, dash, light/heavy attacks, block, energy-based special abilities, combos,
  projectiles.
- Pause, rematch, change rival, settings (audio, display, screen shake, key rebinding), saved progress.
- Genie assistant: local LLM (NobodyWho + Qwen), optional Gemini backend, offline FAQ fallback,
  structured and fact-checked answers, cache, rate limiting, optional voice input/output.

## Game modes

Main menu → **Play**:

| Mode | Player 1 | Player 2 |
|---|---|---|
| **PLAYER VS AI** | You (keyboard/gamepad 0) | Computer opponent, Easy / Medium / Hard |
| **LOCAL MULTIPLAYER** | Keyboard left side / gamepad 0 | Keyboard right side / gamepad 1 |

Flow: Main Menu → mode (→ difficulty) → choose rival → choose arena → VS screen → battle → result
(Rematch, Change Rival, Main Menu). Rematch keeps the mode and difficulty. There is **no online
multiplayer**.

## Player VS AI

The opponent is a rule-based combat AI (`scripts/controllers/BotController.gd`): a finite state
machine (idle, approach, spacing, retreat, attack, block, evade, jump, crouch, recover) whose next
behaviour is chosen by **utility scoring**. It is not related to the Genie: no language model, no
network.

- **Fair play:** the bot produces the same input snapshot as a human controller, so the fighter
  enforces cooldowns, energy, hit stun, attack recovery and arena bounds exactly as for a player. It
  sees only what is on screen (positions, animations/states, health and energy bars, projectiles,
  hazards), delayed by its reaction time. It never reads player input and never gets stat bonuses.
- **Behaviour guards:** no button spam (minimum gap between attacks), no permanent blocking, no
  wall-walking, no left/right jitter, jumps over obstacles (e.g. the market crate), avoids the
  lava and the sand pit (depending on difficulty). It stops while paused and between rounds and
  resets every round.
- **Input isolation:** in VS AI no Player 2 keyboard/gamepad controller exists, so Player 2 keys
  do nothing in battle.

All tuning lives in one table, `scripts/controllers/BotDifficulty.gd`:

| | Easy | Medium | Hard |
|---|---|---|---|
| Reaction time | 0.45 s | 0.26 s | 0.13 s |
| Blocks a seen attack | 18% | 45% | 78% |
| Punishes a recovering player | 15% | 50% | 90% |
| Uses special when useful | 20% | 50% | 85% |
| Deliberate mistakes | 30% | 12% | 3% |
| Notices hazards | 55% | 85% | 100% |
| Minimum time between attacks | 0.85 s | 0.50 s | 0.30 s |

Also tuned per level: decision rate, spacing accuracy, heavy/light mix, dash/jump use, projectile
evasion and maximum block time.

## Characters and arenas

Player 1 is **Aladdin**; the rival (computer or Player 2) is **Jafar**, **Genie** or **Jasmine**.

| Fighter | Special |
|---|---|
| Aladdin | Wind Magic projectile |
| Jafar | Shadow Orb projectile + Mystic Shield (damage reduction) |
| Genie | Magical Energy Wave projectile |
| Jasmine | Close-range Wind Spin + Royal Magic projectile |

Arenas: **Agrabah Marketplace** (crate), **Royal Palace** (raised platforms), **Cave of Wonders**
(platforms over lava), **Arabian Desert** (moving platform, sand pit, wind gusts).

Rules: 100 HP, 60-second rounds, first to win 2 rounds; on timeout higher HP wins; draws give no
point and add a round. Blocking reduces damage by 75%. Exact values: the in-game How to Play screen
or ask the Genie.

## Controls

| Action | Player 1 | Player 2 | Player 2 (laptop) |
|---|---|---|---|
| Move left / right | `A` / `D` | ← / → | ← / → |
| Jump / crouch | `W` / `S` | ↑ / ↓ | ↑ / ↓ |
| Light attack | `F` | Numpad `1` | `J` |
| Heavy attack | `G` | Numpad `2` | `K` |
| Block | `H` | Numpad `3` | `L` |
| Special | `R` | Numpad `0` | `U` |
| Dash | Left Shift | Right Shift | `/` or `O` |
| Confirm | Space or `E` | Enter | Enter |

`Esc` pauses/goes back, `F11` toggles fullscreen. Gamepad 0 controls Player 1, gamepad 1 Player 2.
Keys can be rebound in Settings (the Genie always reports the current bindings).

## Genie AI assistant

Main menu → **Genie AI Assistant**. Ask about controls, fighters, specials, arenas, rules or
modes, typed or spoken, in English or Arabic (Arabic is shown right-to-left).

- **Providers** (picker on the Genie screen): **Local AI** (default), **Online AI**, **Auto**.
  Order: Online (if selected) → Local model → Offline FAQ. Every answer shows its source: Local AI,
  Online AI — Google Gemini (model), Online AI (Mock Provider - not a real LLM), Cache, Verified
  Game Guide (non-AI) or Offline FAQ (non-AI).
- **NobodyWho / Qwen (local):** NobodyWho GDExtension v13.0.0 runs Qwen2.5-1.5B-Instruct Q4_K_M
  (GGUF, ~1.04 GB, Apache-2.0) on this PC, streamed, CPU or Vulkan GPU. No internet needed.
- **Gemini (optional, online):** the FastAPI backend in `backend/` calls Google Gemini
  (`gemini-3.5-flash-lite`, free tier) with your own key. The key lives only in the backend
  environment, never in the game or Git.
- **Grounded answers:** facts come from `GameKnowledge.gd`, built from the real game data and live
  key bindings. Controls and off-topic questions are answered from verified data directly. AI answers
  with numbers, names or a language not backed by the facts are replaced with verified data.
- **Structured responses:** every answer is validated as
  `{reply, language, intent, suggested_questions, source, meta}`; the source is set by code, never
  by the model.
- **Cache and rate limiting:** client cache (64 entries, 10 min) and backend cache; client limit
  1 request / 1.5 s and 8 / min, backend 20 / min per IP; back-off after quota errors.
- **Fallback:** missing model, offline backend, timeout, quota/auth errors, malformed output →
  next provider → Offline FAQ. The game never needs the AI to be playable.
- **Voice (optional):** *Read replies aloud* uses the operating system's voices (TTS). The **MIC**
  button records push-to-talk audio and transcribes it with faster-whisper in the local backend;
  audio stays on this PC and the text is placed in the input box for you to check before sending.

**The Genie and the combat opponent are different systems:** the Genie is a chat helper and never
controls a fighter; the VS AI opponent is the offline state machine described above.

Backend architecture (optional, local only):

```
Godot game ── HTTP 127.0.0.1:8000 ──► backend/main.py (FastAPI)
  AIService                              /health  status, provider, model, STT availability
  (AIHttpClient)                         /chat    validation → cache → rate limit → provider
                                                  provider: mock (default) | gemini | anthropic
                                         /stt     faster-whisper (optional voice package)
```

## Prerequisites

- **Godot 4.7.2 Standard** (not .NET/Mono). On Windows also keep the `_console.exe` build for tests.
- Git.
- Optional, for the local Genie model: ~1.2 GB disk, 8 GB RAM (Vulkan GPU optional).
- Optional, for the backend / Gemini / voice: **Python 3.12** and [uv](https://docs.astral.sh/uv/)
  (or plain `python -m venv`); ~0.5 GB more for the Whisper model on first voice use.

## Installation

```powershell
git clone https://github.com/Mohamad-husain/AlaaddinAdventuregame.git
cd AlaaddinAdventuregame
```

Optional Genie local model and NobodyWho native library (Windows): double-click `setup.bat`
(or `pwsh ./setup.ps1` on macOS/Linux). It installs the pinned NobodyWho v13.0.0 library and the
model with checksum verification. Skip it if you only want to play; the Genie then uses its
Offline FAQ. Details: [docs/AI_SETUP.md](docs/AI_SETUP.md).

### Windows PowerShell notes

- Run `setup.bat` rather than `.\setup.ps1` directly: Windows PowerShell 5.1 blocks unsigned
  scripts by default, and `setup.bat` starts it with `-ExecutionPolicy Bypass` for that one run.
- Do not activate the virtual environment with `Activate.ps1` (also blocked by the execution
  policy); call `backend\.venv\Scripts\python.exe` directly, as in the commands below.
- In Windows PowerShell 5.1 `curl` is an alias of `Invoke-WebRequest`; use `curl.exe`, or
  `Invoke-RestMethod`. `&&` does not exist in 5.1: run commands on separate lines (PowerShell 7 supports it).
- Paths with spaces (e.g. `C:\Program Files\...`) need quotes and the call operator `&`.
- When posting Arabic JSON with `Invoke-RestMethod`, send UTF-8 bytes
  (`[Text.Encoding]::UTF8.GetBytes($body)`), otherwise 5.1 sends the wrong encoding.
- Environment variables are set with `$env:NAME = "value"` (not `set NAME=value`).

## Optional: backend, Gemini and voice

Start the backend (needed for Online AI, Auto with Gemini, and the MIC button):

```powershell
cd backend
uv venv .venv --python 3.12                     # or: python -m venv .venv
uv pip install --python .venv\Scripts\python.exe -r requirements.txt
.venv\Scripts\python.exe -m uvicorn main:app --host 127.0.0.1 --port 8000
```

Without configuration it runs the **mock** provider (labeled "not a real LLM" in the game).

**Gemini (optional):** create your own key at <https://aistudio.google.com/apikey> (free tier, no
billing). Create `backend/.env` (git-ignored) and type into it yourself:

```
GENIE_PROVIDER=gemini
GEMINI_API_KEY=<your-key>
GENIE_GEMINI_MODEL=gemini-3.5-flash-lite
```

Restart the backend and choose **Online AI** or **Auto** on the Genie screen. Never paste the key
into chats, issues, code, Godot files or commits. Placeholders only: see `backend/.env.example`.

**Voice input (optional):** `uv pip install --python .venv\Scripts\python.exe -r requirements-voice.txt`
(faster-whisper; the Whisper `small` model downloads once into the Hugging Face cache outside the
repo). Text-to-speech needs no install; Arabic replies need an Arabic Windows voice
(Settings → Time & language → Speech).

## Launching the game

Open Godot 4.7.2, import `project.godot`, press **F5**, or from a terminal:

```powershell
& "C:\Path\To\Godot_v4.7.2-stable_win64.exe" --path .
```

Main scene: `scenes/menus/SplashScreen.tscn`. The game, both modes and the Offline FAQ need neither
the model nor the backend.

## Running tests

From the project root (`$G` = the Godot **console** executable):

```powershell
$G = "C:\Path\To\Godot_v4.7.2-stable_win64_console.exe"
& $G --headless --path . res://tests/BattleTestSuite.tscn                  # gameplay, UI, rules, persistence
& $G --headless --fixed-fps 60 --path . res://tests/BotAITest.tscn         # Player VS AI (simulated time)
& $G --headless --path . --script res://tests/test_ai_integration.gd       # Genie pipeline
& $G --headless --path . --script res://tests/test_genie_ui.gd             # Genie screen
& $G --headless --path . --script res://tests/test_gemini_client.gd        # Gemini handling (local stub)
& $G --headless --path . --script res://tests/test_stt.gd                  # speech-to-text client
& $G --headless --path . --script res://tests/test_ai_prompt.gd            # real local model (needs GGUF)
& $G --headless --path . -- --smoke-test-ai                                 # startup + model smoke test
cd backend; .venv\Scripts\python.exe -m pytest -q tests                     # backend (mocked providers)
```

The live-backend sections of `test_ai_integration.gd` and `test_genie_ui.gd` use
`GENIE_TEST_BACKEND_URL`; point it at a backend started with `GENIE_PROVIDER=mock`. Against a
real provider the integration test skips that section unless `GENIE_TEST_ALLOW_REAL_PROVIDER=1`,
so automated runs do not spend your Gemini quota. Key rebinding in **Settings** does not affect the
tests: `test_ai_integration.gd` checks the Genie's controls text against your active bindings, then
runs the exact-key checks on the shipped defaults and on a simulated custom layout in memory
(`tests/input_binding_fixture.gd`), and restores your bindings; `user://settings.cfg` is never written.

Latest results (2026-12-03, Windows 11):

| Suite | Result | Kind |
|---|---|---|
| BattleTestSuite | 313 checks, 0 failures | automated |
| BotAITest (VS AI: menu flow, 16 fighter/arena pairs in both modes, input isolation, pause, rounds, rules, reaction time, difficulty, hazards) | 80 passed, 0 failed | automated, real matches, fixed seeds |
| test_ai_integration | 136 passed, 0 failed (live section against a mock backend); same result with default, the user's saved and a synthetic custom key layout | automated + mocked backend |
| test_genie_ui | 15 passed | automated |
| test_gemini_client | 17 passed | mocked (local HTTP stub, no key) |
| test_stt | 29 passed, 1 skipped (live clips) | automated; live STT optional |
| backend pytest | 83 passed, 5 skipped (opt-in real Whisper) | mocked SDKs, fake keys, no network |
| test_ai_prompt | 18 passed, 11/11 model answers kept | real local model |
| `--smoke-test-ai` | PASS | real local model |
| Exported Windows build | not run: Godot 4.7.2 export templates are not installed on the test PC | untested (preset and filters reviewed) |

**User-confirmed manual tests (2026-12-03, played by hand, not automated):** Player VS AI on
Easy, Medium and Hard; Local Multiplayer; Rematch; the Genie's answers about game modes; real
Google Gemini inference with the user's own key; answer caching; English and Arabic replies;
speech-to-text (MIC) and text-to-speech (read aloud). All passed.

Not tested: gamepad-only navigation of the new difficulty dialog, play-testing by people outside
the team.

## Known limitations

- No online multiplayer; both modes are same-computer only.
- Player 1 is always Aladdin. The VS AI difficulty values were tuned with automated runs and
  checked by hand by the team, not by a wider group of players.
- The bot crosses the Cave lava and Desert sand pit with running jumps; Easy sometimes falls in
  (on purpose), and the Desert's moving platform is not part of its planning.
- The local 1.5B model's Arabic can be awkward; the fact check catches wrong facts, not style.
- Gemini needs the backend, internet and your own key; free-tier limits are set by Google, and
  when they are hit the game falls back to the local model. Check Google's current terms before
  typing personal information with Online AI selected.
- Voice input needs the backend with the voice package; Arabic names are sometimes misspelled by
  Whisper (you can edit the text before sending).
- Final artwork provenance/licensing is not recorded (see [docs/ASSET_CREDITS.md](docs/ASSET_CREDITS.md)).
- A Windows export has not been built on this branch (no export templates on the test PC). The
  preset excludes `tests/`, `tools/` and `models/`; `backend/` has a `.gdignore`, so Godot never
  imports or exports it, and keys live only in the git-ignored `backend/.env`.

## Project structure

```text
autoload/        Shared services: Constants, Grid, Settings, Audio, AIService, GameManager, SceneManager
scripts/
  characters/    Fighter state machine and CharacterData
  controllers/   Input controllers: LocalPlayerController, BotController + BotDifficulty (VS AI)
  gameplay/      BattleScene, ArenaBase
  managers/      MatchManager (rounds, pause, results)
  combat/        Projectiles, hit sparks
  ai/            Genie: GameKnowledge, GeniePrompt, schema, cache, rate limiter, HTTP, voice
  ui/            Menus, HUD, result screen
scenes/          Matching .tscn scenes (menus, gameplay, characters, arenas, ai, combat)
resources/       CharacterData, ArenaData, themes, TileSet
assets/          Art, audio, fonts
addons/nobodywho/ NobodyWho extension (native libraries installed by setup, not in Git)
models/          Local GGUF model (not in Git)
backend/         Optional FastAPI Genie backend (chat providers, speech-to-text) and its tests
tests/           Godot test suites and scenes
docs/            Setup, AI, team and report documents
```

## Documentation

- [docs/SETUP.md](docs/SETUP.md): engine, project settings, autoloads, Grid/TileSet, export notes.
- [docs/AI_SETUP.md](docs/AI_SETUP.md): Genie setup (local model, backend, Gemini, voice), tests, troubleshooting.
- [docs/ROLE4_AI_INTEGRATION.md](docs/ROLE4_AI_INTEGRATION.md): AI design (Genie pipeline and VS AI bot), requirements map, test evidence.
- [backend/README.md](backend/README.md): backend API, configuration, error codes, security.
- [docs/TEAM_WORKFLOW.md](docs/TEAM_WORKFLOW.md): team roles and Git workflow.
- [docs/ASSET_CREDITS.md](docs/ASSET_CREDITS.md): asset and third-party credits.
- [models/README.md](models/README.md): model file and path resolution.
- Historical phase reports (superseded snapshots, kept for the record) in [docs/history/](docs/history/):
  [TEST_REPORT](docs/history/TEST_REPORT.md),
  [PROJECT_STRUCTURE_REPORT](docs/history/PROJECT_STRUCTURE_REPORT.md),
  [ASSET_CONSOLIDATION_REPORT](docs/history/ASSET_CONSOLIDATION_REPORT.md),
  [FINAL_ACCEPTANCE_REPORT](docs/history/FINAL_ACCEPTANCE_REPORT.md).

## Team and credits

Group 5: Role 1 UI/UX, Role 2 GDScript gameplay and integration, Role 3 multiplayer, Role 4 AI
integration (Genie and the VS AI opponent on this branch). See
[docs/TEAM_WORKFLOW.md](docs/TEAM_WORKFLOW.md). Do not commit model weights, `.godot/`, exports,
native binaries, `backend/.env`, virtual environments, caches or recordings.

Third-party: Godot Engine (MIT), NobodyWho (MIT), Qwen2.5-1.5B-Instruct GGUF (Apache-2.0), Cairo
font (SIL OFL), FastAPI/Pydantic (MIT), google-genai (Apache-2.0), faster-whisper (MIT) with
OpenAI Whisper weights (MIT). Full list and art notes: [docs/ASSET_CREDITS.md](docs/ASSET_CREDITS.md).
