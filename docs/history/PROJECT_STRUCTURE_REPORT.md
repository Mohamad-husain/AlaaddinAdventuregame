# Phase 5 — Project Structure and Organization Report

> Historical record (Phase 5). Statements below that Single Player / combat AI is unavailable are superseded: Player VS AI (Easy/Medium/Hard) now exists; see [README.md](../../README.md).

## Outcome

The project was organized for team integration with file moves limited to clear responsibility and resource-boundary improvements. The current 119 runtime media files remain under `assets/`; no media or gameplay feature was removed or rewritten. Previous Phase 1–4 reports and asset source notes remain in `docs/`.

## Safety and baseline

- **Git status:** Captured before editing at `C:\Users\user\AppData\Local\Temp\aladdin_phase5_git_status_before.txt`. The working tree already contained extensive uncommitted Phase 1–4 edits, deletions, and untracked files. Those changes were preserved; no reset, staging, commit, branch, remote, or GitHub operation was performed.
- **Disk:** Initial C: free-space reading was 5,617,152,000 bytes. Space readings later varied by machine-level activity; no large binaries or generated caches were copied into the checkpoint.
- **Checkpoint:** `C:\Users\user\AppData\Local\Temp\aladdin_phase5_structure_checkpoint_20261203_062313.zip` (159,122 bytes; source, scene, resource, documentation, and root configuration only; excludes `.git`, `.godot`, `addons`, models, and runtime media).
- **Pre-edit suite:** Godot 4.7.2 Standard, `res://tests/BattleTestSuite.tscn`: **312 checks, 0 failures**.
- **Project inventory:** 38 `.gd` files, 20 `.tscn` scenes, 16 reusable `.tres` files under `resources/`, 119 runtime media files. The user-provided baseline states 5,241 source lines. A direct count here found 6,228 physical lines across the 38 GDScripts and 5,124 nonblank, noncomment lines. The counting method behind 5,241 was not available to reconcile; no gameplay implementation was removed, and script moves do not change line totals.

## Changes made

| Previous path | Current path | Reason and reference handling |
| --- | --- | --- |
| `scenes/menus/MainMenu.gd` | `scripts/ui/MainMenu.gd` | Kept the script with UI scripts; `MainMenu.tscn` updated. UID preserved. |
| `scenes/menus/SplashScreen.gd` | `scripts/ui/SplashScreen.gd` | Kept the script with UI scripts; `SplashScreen.tscn` updated. UID preserved. |
| `assets/tilesets/agrabah_tileset.tres` | `resources/tilesets/agrabah_tileset.tres` | Separated reusable TileSet configuration from source media. Atlas image remains `assets/tilesets/agrabah_tileset.png`. Updated arena scenes, tests, builder, and documentation. |
| `resources/shaders/*.gdshader` and `.uid` files | `shaders/` | Matches the project-level shader organization. Updated `MainMenu.tscn` and `ArenaBase.gd`; all shader UIDs preserved. Removed the now-empty `resources/shaders/` directory. |
| Root `README.txt` | Removed | It was byte-for-byte identical to `docs/asset_source_notes/aladdin_improved_assets.txt`; the source note remains preserved in `docs/`. |

The four moved script/shader UIDs match their pre-move values. The TileSet atlas path inside the `.tres` still points to the image under `assets/tilesets/`.

### Reference files updated

- `scenes/menus/MainMenu.tscn`, `scenes/menus/SplashScreen.tscn`
- `scripts/gameplay/ArenaBase.gd`
- `scenes/arenas/ArenaCave.tscn`, `ArenaDesert.tscn`, `ArenaMarketplace.tscn`, `ArenaPalace.tscn`
- `tests/battle_test_suite.gd`, `tools/build_agrabah_resources.gd`
- `docs/SETUP.md`, `docs/ASSET_CREDITS.md`, `docs/AI_SETUP.md`, `docs/ASSET_CONSOLIDATION_REPORT.md`
- `README.md`

`project.godot`, `export_presets.cfg`, `.gitignore`, `default_bus_layout.tres`, setup scripts, autoload paths, NobodyWho files, models, and Role 3/4 integration contracts were not reorganized. Only the two moved script paths were updated in the three matching ignored `.godot/editor/` layout/cache files; the rest of the local editor state was preserved.

## Documentation

`README.md` now includes the project overview, engine/renderer/resolution, actual keyboard controls, roster, arenas, first-to-two/Best-of-3 and draw rules, mode limitations, persistence, installation and optional dependencies, testing commands, roles, final structure, and known limitations. It identifies Single Player as unavailable until a combat AI controller exists; Genie Assistant is not described as an opponent.

`docs/SETUP.md` and `docs/ASSET_CREDITS.md` use the current TileSet resource path. `docs/AI_SETUP.md` no longer contains a developer-machine-specific Godot executable path. The Phase 4 asset report was retained and given a Phase 5 path note. Historical test claims in `docs/TEST_REPORT.md` remain identified as historical rather than being silently rewritten.

The final artwork's creator/license records are still unavailable in the source packages. No new attribution was inferred; see `docs/ASSET_CREDITS.md`.

## Final structure

```text
assets/
  arenas/                 Four arena packages and layout JSON
  audio/music/            Background music
  audio/sfx/              Sound effects
  characters/             Aladdin, Genie, Jafar, Jasmine art; legacy Genie Assistant sheet
  effects/                Combat VFX
  environment/             Props
  fonts/                   Cairo font
  tilesets/                TileSet atlas image
  ui/                      Backgrounds, buttons, HUD art, icons, logos
addons/nobodywho/          Third-party addon; internals left untouched
autoload/                  Constants, Grid, settings, audio, AI, game and scene services
models/                    Optional local GGUF models (Git-ignored)
resources/
  arenas/                  ArenaData resources
  characters/              CharacterData and illustrated portrait resources
  themes/                  Shared UI themes
  tilesets/                Reusable TileSet configuration
scenes/
  ai/ arenas/ characters/ combat/ components/ gameplay/ menus/
scripts/
  ai/ characters/ combat/ controllers/ gameplay/ managers/ ui/
shaders/                    Shared Godot shaders
tests/                      Gameplay, persistence, live, and AI checks
tools/                      TileSet/resource builder
docs/                       Setup, roles, tests, credits, and phase reports
project.godot
export_presets.cfg
default_bus_layout.tres
.gitignore
README.md
setup.bat
setup.ps1
```

`scenes/menus/` remains the logical home for screen-flow scenes, `scenes/gameplay/` contains the battle and HUD scenes, and `scenes/components/` retains the reusable pause overlay. These were not moved solely to rename established scene folders. UI GDScript files, including the two relocated screen scripts, live under `scripts/ui/`.

## Validation

- **PASS** — Godot 4.7.2 Standard editor import/parsing: `--headless --editor --path . --quit`, exit code 0, no error/warning matches.
- **PASS** — Full automated suite after changes: 312 checks, 0 failures.
- **PASS** — Live input/physics and arena verifier: movement for both players, jump, special, pause/timer freeze, and runtime setup of the remaining three arenas; `LIVE_WINDOW_VERIFY=PASS`.
- **PASS** — Main-scene headless startup for 120 frames; exit code 0.
- **PASS** — Direct project and editor-cache path scans find no references to old script, shader, or TileSet resource locations.
- **PASS** — Moved script/shader UIDs preserved; all 119 runtime media files remain; no empty project-owned directories remain.
- **PASS** — README and documentation relative Markdown links resolve after this report is saved.
- **NOT TESTED** — GUI visual review at 1280×720 and expanded aspect ratios; the live verifier ran headless with a 0×0 window.
- **NOT TESTED** — Physical keyboard/gamepad session, actual audio listening, clean Windows export, or NobodyWho model inference. The GGUF model is not included in the current working copy.

The first import after the moves logged a malformed `SplashScreen.tscn` edit even though Godot returned exit code 0. The affected files were restored from the Phase 5 checkpoint and only intended path changes were reapplied. The subsequent editor import and all tests passed. No malformed references remain.

## Protected interfaces and remaining limitations

`FighterInputController`, multiplayer extension points, `AIService.gd`, `GenieAssistant.gd`, `GenieAssistant.tscn`, NobodyWho addon files, model setup documentation, persistence, match rules, `Grid`, `TileMapLayer`, `TileSet`, and approved UI assets were preserved. No networking, combat AI, or LLM behavior was implemented or changed.

Open follow-up items are a GUI visual pass, audio audition, clean Windows export verification, final artwork provenance confirmation, and future implementation of a player-versus-bot controller and online networking. The current single-player mode remains unavailable.
## Organization decisions and minor audit notes

- No `scenes/ui/` folder was added just to mirror a template. Existing `scenes/menus/`, `scenes/gameplay/`, and `scenes/components/` already distinguish full screen flow, battle/HUD, and reusable overlays; UI scripts are consistently in `scripts/ui/`.
- `tests/inspect_nobodywho.gd` was retained as a useful Role 4 API diagnostic. `tests/test_ai_prompt.gd` and `tests/PersistenceRestartProbe.gd` remain documented/automatable checks, not disposable temporary files. No `.tmp`, `.bak`, or `.log` project-owned files or empty project-owned directories were found.
- `git diff --check` reports an extra blank line at EOF in five files already modified before Phase 5: `autoload/AudioManager.gd`, `scripts/gameplay/ArenaBase.gd`, `scripts/ui/ArenaSelect.gd`, `scripts/ui/MatchResultScreen.gd`, and `scripts/ui/VSLoadingScreen.gd`. These whitespace-only diff warnings were not changed as part of a structural reorganization. Git also notes CRLF-to-LF normalization warnings for previously edited source files; no repository attributes or line endings were mass-changed in this phase.
