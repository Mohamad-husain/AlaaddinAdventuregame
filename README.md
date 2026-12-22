# Aladdin: Battle of Agrabah

A 2D 1 VS 1 arcade fighting game set in Agrabah, built with **Godot 4.7.2 Standard** (GDScript,
Compatibility renderer). Fight a computer opponent on Easy, Medium or Hard, or a friend on the same
computer. A **Genie AI assistant** answers questions about the game in English and Arabic with a
language model that runs **locally on your PC** (no internet, account or API key after the one-time
model download), and a built-in offline FAQ.

**Play without Godot:** download the exported game for **Windows (x64)** or **macOS (Universal)**
from [GitHub Releases](https://github.com/Mohamad-husain/AlaaddinAdventuregame/releases) or the
[game website](https://mohamad-husain.github.io/AlaaddinAdventuregame/). Extract the ZIP and run it;
see the README inside for details. Since **v1.0.1** the release is fully self-contained: voice
recognition is built in (a bundled native voice service), and the speech and Genie models download
automatically in the background on the first launch. Players need no Python, terminal, launcher
script or API key. How the builds and the website are produced is described in
[docs/RELEASE.md](docs/RELEASE.md).

**Quick start from source (Windows):** download the repository ZIP, extract it, then double-click **`Run_Game.bat`**. The first launch automatically downloads Godot and the local AI engine if needed, imports the artwork, and opens the game. Keep an internet connection for this first setup.

University project, Group 5 (roles in [docs/TEAM_WORKFLOW.md](docs/TEAM_WORKFLOW.md)).

## Features

- Four fighters, four arenas with platforms and hazards, best-of-3 matches with sudden-death rounds.
- **Player VS AI** with three difficulty levels, fully offline.
- **Local Multiplayer**: two players on one keyboard, or two gamepads.
- **Play Online**: two separate game windows on the same PC; one hosts and the other joins with a six-digit room code. Each player chooses a fighter and presses Ready.
- Movement, jump, crouch, dash, light/heavy attacks, block, energy-based special abilities, combos,
  projectiles.
- Pause, rematch, change rival, settings (audio, display, screen shake, key rebinding), saved progress.
- Genie assistant: fully local LLM (NobodyWho + Qwen) downloaded automatically in the game,
  offline FAQ fallback, structured and fact-checked answers, cache, rate limiting, built-in local
  voice input (automatic in the released game) and read-aloud.

## Game modes

Main menu → **Play**:

| Mode | Player 1 | Player 2 |
|---|---|---|
| **PLAYER VS AI** | You (keyboard/gamepad 0) | Computer opponent, Easy / Medium / Hard |
| **LOCAL MULTIPLAYER** | Keyboard left side / gamepad 0 | Keyboard right side / gamepad 1 |
| **PLAY ONLINE** | Host window: Player 1 controls | Guest window: Player 1 controls |

Flow: Main Menu → mode (→ difficulty) → choose rival → choose arena → VS screen → battle → result
(Rematch, Change Rival, Main Menu). Rematch keeps the mode and difficulty. There is **no online
matchmaking or internet relay; Play Online connects two game windows on the same computer.

### Playing in two windows on one PC

1. Open the game twice from the same project folder.
2. In the first window, choose **Play** → **Play Online** → **Create Room**. Copy the six-digit code shown there.
3. In the second window, choose **Play** → **Play Online**, enter the code, then press **Join Room**.
4. Each player picks a fighter in their window and presses **Ready**. Once both are ready, the host chooses the arena. The match opens in both windows. Each player uses the Player 1 controls when their window is focused; the guest controls the fighter on the right.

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

The Genie runs **entirely on this computer**. There is no cloud AI, no account and no API key;
questions, answers and voice recordings never leave the PC. The only network use is the one-time
download of public, checksum-pinned model files (the Genie model and the speech model).

```
question ─► AIService ─► cache ─► local model (NobodyWho + Qwen2.5-1.5B, on this PC) ─► fact check ─► answer
                              └─► Offline FAQ (verified game data, non-AI) when the model is missing,
                                  downloading, loading, too slow or gives an unusable answer
```

- **Local model:** the NobodyWho GDExtension v13.0.0 runs Qwen2.5-1.5B-Instruct Q4_K_M (GGUF,
  1,117,320,736 bytes ≈ 1.12 GB, Apache-2.0), streamed, on the CPU or a Vulkan GPU.
- **Automatic download:** if no verified model is found, the game downloads it from a pinned
  Hugging Face revision in the background, with progress, speed, time left, cancel/resume and
  retry, and checks its size and SHA-256 before using it. You can play meanwhile; the Genie
  answers from its Offline FAQ until the model is ready, then loads it automatically.
  Details: [docs/AI_SETUP.md](docs/AI_SETUP.md).
- **Answer sources** (shown under every reply): **Local AI**, **Cache — Local AI**, **Verified Game
  Guide** (exact data such as key bindings) and **Offline FAQ — non-AI**.
- **Grounded answers:** facts come from `GameKnowledge.gd`, built from the real game data and live
  key bindings. Controls and off-topic questions are answered from verified data directly; model
  answers with numbers, names or a language not backed by the facts are replaced with verified data.
- **Structured responses** `{reply, language, intent, suggested_questions, source, meta}`, a
  64-entry / 10-minute cache, and a rate limit (1 request / 1.5 s, 8 / min).
- **Voice:** *Read replies aloud* uses the voices installed in the OS (TTS). The **MIC** button
  records push-to-talk audio (only after you press it) and transcribes it with faster-whisper in a
  small local service (`backend/`, 127.0.0.1 only). In the **released game** that service is a
  bundled, self-contained native program that `autoload/VoiceRuntime.gd` starts hidden, verifies
  (registry + per-launch session key), restarts if it crashes and stops when the game closes; it
  downloads the pinned Whisper `small` model (486 MB, SHA-256-checked, resumable) before the Genie
  model, then works offline. The status line shows *Preparing voice recognition...*, *Downloading
  voice model...*, *Voice ready.*, *Microphone permission required.* or a **RETRY VOICE SETUP**
  button. From source, `Run_Game.bat` starts the Python version of the same service.

**The Genie and the combat opponent are different systems:** the Genie is a chat helper and never
controls a fighter; the VS AI opponent is the offline state machine described above.

## Prerequisites

- Windows 10/11 x64 for the one-click launcher (the project itself also opens in Godot elsewhere).
- **Godot 4.7.2 Standard** (not .NET). If it is not installed, `Run_Game.bat` offers to download
  the official portable build (SHA-512 checked) into the project's `.tools/` folder.
- For the Genie's local model: about 1.2 GB of free disk space and 8 GB RAM (Vulkan GPU optional).
- Voice input **from source** only: **Python 3.9–3.13** (3.12 recommended) and about 0.7 GB more
  disk (packages ≈ 200 MB, Whisper `small` model 486,212,372 bytes). Without Python the game and
  the typed Genie work normally. The **released game** needs no Python: its voice runtime is built
  with `tools/release/voice/build_voice_runtime.py` (PyInstaller, pinned versions).

## Installation and first launch

```powershell
git clone https://github.com/Mohamad-husain/AlaaddinAdventuregame.git
```

Then double-click **`Run_Game.bat`**. It:

1. finds Godot 4.7.2 (`-GodotExecutable`, the `ALADDIN_GODOT` variable, the last path it found,
   `PATH`, common install folders, or a portable copy it downloads automatically);
2. installs or verifies the pinned NobodyWho engine DLL (SHA-256) and imports the project on the
   first run;
3. starts the game;
4. while you play, sets up voice input (creates `backend\.venv` and installs only missing
   packages) and starts the local voice service on the first free port 8000–8010, reusing one
   that is already running;
5. when the game closes, stops the voice service — only if this launcher started it.

On the **first launch** the game itself downloads the Genie model (≈1.12 GB, once) with a progress
card in the corner of the menus; the Genie uses its Offline FAQ until it is done. On **later
launches** nothing is downloaded: the verified model loads in a few seconds. **Offline**, the game
starts and plays normally; the Genie uses the model if it is already installed, otherwise its FAQ.
The GitHub source ZIP does not contain the large native engine or model. Leave `Run_Game.bat` open
while playing; launching `project.godot` directly on a fresh download skips the first-run setup.

`setup.bat` does the same preparation without starting the game (add `-DownloadModel` to fetch
the model too); `powershell -ExecutionPolicy Bypass -File setup.ps1 -Mode Check` only reports what
is installed. Everything is installed inside the project folder or the user's cache folders;
nothing system-wide and no administrator rights.

## Launching from Godot

Open `project.godot` in Godot 4.7.2 and press **F5**, or:

```powershell
& "C:\Path\To\Godot_v4.7.2-stable_win64.exe" --path .
```

Main scene: `scenes/menus/SplashScreen.tscn`. The model download works the same way; voice input
needs the voice service, which you can start with `setup.ps1 -Mode Launch -NoGame`.

## Running tests

From the project root (`$G` = the Godot **console** executable):

```powershell
$G = "C:\Path\To\Godot_v4.7.2-stable_win64_console.exe"
& $G --headless --path . res://tests/BattleTestSuite.tscn                  # gameplay, UI, rules, persistence
& $G --headless --fixed-fps 60 --path . res://tests/BotAITest.tscn         # Player VS AI (simulated time)
& $G --headless --path . --script res://tests/test_ai_integration.gd       # Genie pipeline
& $G --headless --path . --script res://tests/test_genie_ui.gd             # Genie screen
& $G --headless --path . --script res://tests/test_model_provisioning.gd   # model download (local test server)
& $G --headless --path . --script res://tests/test_stt.gd                  # speech-to-text client
& $G --headless --path . --script res://tests/test_ai_prompt.gd            # real local model (needs GGUF)
& $G --headless --path . -- --smoke-test-ai                                 # startup + model smoke test
backend\.venv\Scripts\python.exe -m pytest -q backend\tests                # voice service (no network)
```

The download tests use small generated files and an in-process HTTP server on 127.0.0.1; they never
download the real model. Headless runs never start a model download. Key rebinding in **Settings**
does not affect the tests: `test_ai_integration.gd` checks the Genie's controls text against your
active bindings, then on the shipped defaults and a simulated custom layout in memory
(`tests/input_binding_fixture.gd`), and restores your bindings; `user://settings.cfg` is never
written.

Latest results (2026-12-16, Windows 11, RTX 3050):

| Suite | Result | Kind |
|---|---|---|
| BattleTestSuite | 313 checks, 0 failures | automated |
| BotAITest (VS AI: menu flow, 16 fighter/arena pairs in both modes, input isolation, pause, rounds, rules, reaction time, difficulty, hazards) | 80 passed, 0 failed | automated, real matches, fixed seeds |
| test_model_provisioning | 63 passed, 0 failed | automated, local HTTP test server, small generated files |
| test_ai_integration | 198 passed, 0 failed (2026-12-22, adds prompt-leak, timeout-rule, ability-ownership, Arabic-wording and shutdown-during-model-load regressions) | automated, fake local model + real pipeline |
| test_genie_ui | 48 passed, 0 failed (2026-12-22, adds instant-answer scrolling) | automated, headless |
| test_stt | 33 passed, 0 failed, 1 skipped (live clips not supplied) | automated |
| backend pytest | 53 passed, 6 skipped (opt-in real Whisper) | non-loopback network blocked |
| backend real Whisper (opt-in, cached model, network blocked) | 2 passed, 4 skipped (no clips) | real model |
| test_ai_prompt | 23 passed, 0 failed (2026-12-22); 9/12 model answers kept, the rest replaced by verified data | real local model, found and SHA-256-verified by the game |
| `--smoke-test-ai` | PASS | real local model |
| `Run_Game.bat` | game started, voice service started/reused (port 8001 when 8000 was busy), stopped when the game closed | scripted run on the test PC |
| Exported Windows build (2026-12-22, release ZIP extracted outside the project) | `--smoke-test` PASS before any model existed; first launch downloaded the 1.12 GB model into `user://models` and SHA-256-verified it; `--smoke-test-ai` PASS with a real local answer; `Play_With_Voice.bat` path started the voice service on 127.0.0.1 and stopped it when the game closed. With the model installed, after the shutdown fix: `--smoke-test` and `--smoke-test-ai` exit with code 0 (3 runs each, windowed and headless), and closing the window 0.3–20 s after launch exits with code 0 | automated runs of the exported exe |
| macOS export (2026-12-22) | bundle, Universal arm64+x86_64 binary, both NobodyWho dylibs, ad-hoc signatures and ZIP permissions inspected on Windows | **not run on a Mac** |

The real first-launch download of the 1.12 GB model was run once, by the exported Windows build
(2026-12-22). Not run: a launch on a separate clean PC, and any run of the macOS build on a Mac.

**Earlier user-confirmed manual tests (2026-12-03, before the local-only change):** Player VS AI on
Easy, Medium and Hard; Local Multiplayer; Rematch; Genie answers about modes; caching; English and
Arabic replies; speech-to-text and text-to-speech. Gameplay code is unchanged since then.

## Known limitations

- No online multiplayer; both modes are same-computer only.
- Player 1 is always Aladdin. The VS AI difficulty values were tuned with automated runs and
  checked by hand by the team, not by a wider group of players.
- The bot crosses the Cave lava and Desert sand pit with running jumps; Easy sometimes falls in
  (on purpose), and the Desert's moving platform is not part of its planning.
- The local 1.5B model's Arabic can be awkward; the fact check catches wrong facts, not style.
- The first launch needs an internet connection: 486 MB for the speech model, then 1.12 GB for
  the Genie model; until then the Genie answers from its Offline FAQ and the MIC is unavailable.
- Arabic names are sometimes misspelled by Whisper (you can edit the text before sending).
  Read-aloud needs installed OS voices. Running from source, voice input needs Python 3.9–3.13.
- The one-click launcher is Windows-only; elsewhere open the project in Godot (the model download
  works there too) and start the voice service by hand.
- Final artwork provenance/licensing is not recorded (see [docs/ASSET_CREDITS.md](docs/ASSET_CREDITS.md)).
- The macOS v1.0.1 release (Universal, ad-hoc signed, not notarized) is built and validated by
  `.github/workflows/macos-release.yml` on GitHub's Apple silicon and Intel macOS runners
  (virtual machines). Gatekeeper's first-launch confirmation and the microphone prompt need a
  person and were not part of that automated validation. The export presets exclude `tests/`, `tools/`, `models/`,
  `backend/`, `site/` and partial downloads (see [docs/RELEASE.md](docs/RELEASE.md)).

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
addons/nobodywho/ NobodyWho extension (native library installed by the launcher, not in Git)
models/          Local GGUF model, downloaded by the game (not in Git)
autoload/VoiceRuntime.gd  Starts, verifies and stops the bundled voice service (released game)
backend/         Local voice service (faster-whisper, 127.0.0.1 only), model store, lifecycle, tests
tools/release/   Release builds: voice runtime (PyInstaller), packaging, macOS CI scripts, READMEs
Run_Game.bat     One-click launcher (setup.ps1 -Mode Launch); setup.bat prepares without launching
tests/           Godot test suites and scenes
docs/            Setup, AI, team and report documents
```

## Documentation

- [docs/SETUP.md](docs/SETUP.md): engine, project settings, autoloads, Grid/TileSet, export notes.
- [docs/AI_SETUP.md](docs/AI_SETUP.md): Genie model download, sizes, offline use, voice, tests, troubleshooting.
- [docs/ROLE4_AI_INTEGRATION.md](docs/ROLE4_AI_INTEGRATION.md): AI design (Genie pipeline and VS AI bot), requirements map, test evidence.
- [backend/README.md](backend/README.md): local voice service API, options, error codes.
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
native binaries, partial downloads, virtual environments, caches, recordings or private files.

Third-party: Godot Engine (MIT), NobodyWho (EUPL-1.2), Qwen2.5-1.5B-Instruct GGUF (Apache-2.0), Skranji (SIL OFL)
font (SIL OFL), FastAPI/Pydantic (MIT), faster-whisper (MIT) with OpenAI Whisper weights (MIT). Full list and art notes: [docs/ASSET_CREDITS.md](docs/ASSET_CREDITS.md).
