# University Project Setup Guide — Aladdin: Battle of Agrabah

This guide describes the shared project configuration, dependency setup, integration boundaries, and validation notes for the current Godot project.

## Step 1: Godot Installation and Version
- **Engine:** Godot Engine `4.7.2.stable.official.ed1daf0bf` (**Standard edition**, NOT .NET).
- **Verified Binary:** `Godot_v4.7.2-stable_win64.exe` / `Godot_v4.7.2-stable_win64_console.exe`.
- Every team member must use **Godot 4.7.2 Standard** so `.tscn`, `.tres`, and GDExtension bindings match identically.

## Step 2: Compatibility Renderer
- Configured in `project.godot`:
  - `renderer/rendering_method="gl_compatibility"`
  - `renderer/rendering_method.mobile="gl_compatibility"`
- Zero Forward+-only shaders or dependencies; runs smoothly on integrated and modest GPUs.

## Step 3: Repository Preparation

Git excludes generated Godot caches and exports, local GGUF model weights, partial downloads, temporary files/secrets, and only native binary formats inside `addons/nobodywho/`. Required Godot UIDs, project source, scenes/resources, and NobodyWho integration/configuration files remain tracked. The repository provides root-level `Run_Game.bat` (one-click launch), `setup.bat` and `setup.ps1`. The large GGUF model is downloaded by the game on each machine and is never committed.
- `.gitignore` excludes generated Godot caches/builds/exports, local GGUF weights, temporary files/secrets, and NobodyWho native binaries under `addons/nobodywho/` only.
- Required Godot `.uid` files and NobodyWho extension configuration remain tracked; the pinned release installer supplies native libraries.
- Documentation: see the list at the end of `README.md` (setup, AI setup, Role 4 AI design, backend reference, team workflow, credits, historical reports).
- The optional local voice service needs no configuration file or secrets. `backend/.venv/`, `backend/.runtime/` (launcher state and logs), Python caches, `.tools/` (portable Godot) and any private `.env` files stay git-ignored.

## Step 4: Team Git Rules
- See [TEAM_WORKFLOW.md](TEAM_WORKFLOW.md) for protected `master`, PR reviews, branch names (`feature/ui-ux`, `feature/gdscript`, `feature/multiplayer`, `feature/ai-integration`), and model exclusion rules.
- Git initialization, remote creation, branch protection, and teammate test commits are manual team tasks.

## Step 5: NobodyWho Plugin Installation
- Installed **NobodyWho Godot GDExtension v13.0.0** (`https://github.com/nobodywho-ooo/nobodywho/releases/tag/nobodywho-godot-v13.0.0`) under `addons/nobodywho/`.
- `Run_Game.bat` / `setup.bat` install the pinned v13.0.0 Windows DLL from the official release and verify its SHA-256 (143,583,232 bytes). Restart Godot after installation.
- Contains `nobodywho.gdextension` (`compatibility_minimum = 4.6`, `entry_symbol = "gdext_rust_init"`) and native libraries including `libnobodywho-godot-x86_64-pc-windows-msvc-release.dll`.
- Verified classes in Godot `ClassDB`: `NobodyWho`, `NobodyWhoModel`, `NobodyWhoChat`, `NobodyWhoTokenStream`, `NobodyWhoPrompt`, `NobodyWhoSamplerBuilder`, `NobodyWhoSamplerPresets`.

## Step 6: GGUF Model Download & Inference Test
- The configured model is `Qwen2.5-1.5B-Instruct` (`Q4_K_M`, Apache-2.0, `1,117,320,736` bytes). The game downloads and SHA-256-verifies it on first launch into `models/` (or `user://models/` in exports); it is never committed. Without it the Genie uses its Offline FAQ.
- Download behaviour, offline distribution, voice and the AI tests are described in [AI_SETUP.md](AI_SETUP.md); test results in [ROLE4_AI_INTEGRATION.md](ROLE4_AI_INTEGRATION.md).

## Step 6b: Optional local voice service (Python)
- Python 3.9–3.13 FastAPI service in `backend/` for speech-to-text only (faster-whisper, `127.0.0.1` only). Started by `Run_Game.bat`; not needed to play. Details in [AI_SETUP.md](AI_SETUP.md#voice); API in [backend/README.md](../backend/README.md).

## Step 7: Shared Project Settings
- Resolution: `1280 × 720`, `canvas_items` stretch mode, `expand` aspect.
- Texture filtering: linear project default for the current illustrated artwork; intentional pixel-art fighters, portraits, lamps, and sprites explicitly use nearest filtering. This differs from the instructor's nearest-default suggestion because the approved final presentation is predominantly illustrated. Check per-asset overrides when adding new art.
- Target FPS and physics: `60` (`physics/common/physics_ticks_per_second=60`, `Engine.max_fps = 60`).
- 2D physics layer names are configured in `project.godot`: world geometry (1), fighters (2), hurtboxes (4), projectiles (8), attack hitboxes (16). Existing scripts/scenes use the corresponding bit masks.
- Independent `p1_*` and `p2_*` InputMap actions plus `pause_game`, `ui_confirm`, and `toggle_fullscreen` (`F11`).

## Step 8: Required Autoloads
Registered in `project.godot`:
- `Constants` -> `res://autoload/Constants.gd`
- `Grid` -> `res://autoload/Grid.gd`
- `SettingsManager` -> `res://autoload/SettingsManager.gd`
- `AudioManager` -> `res://autoload/AudioManager.gd`
- `LocalModelManager` -> `res://autoload/LocalModelManager.gd` (finds, verifies and downloads the Genie model)
- `AIService` -> `res://autoload/AIService.gd`
- `GameManager` -> `res://autoload/GameManager.gd`
- `SceneManager` -> `res://autoload/SceneManager.gd`

## Step 9: Grid, TileMapLayer, and TileSet
- Shared `32 × 32` TileSet (`res://resources/tilesets/agrabah_tileset.tres`) has a physics layer, four named terrain types (sand, marble, basalt, moon sand), and custom data layers (`walkable`, `tile_kind`, `surface`).
- `Grid.build_arena_data()` derives static floor/platform rectangles, cell metadata, spawn cells, and the populated ground/platform/boundary/spawn TileMapLayers from each arena's JSON layout and arena resource.
- Exact floor and 24 px platform colliders are built from the same grid-owned rectangles using `StaticBody2D`/one-way `CollisionShape2D` nodes. Their dimensions and y=600 floor line do not align to 32 px cells, so those TileMapLayers have collision disabled to prevent duplicate or shifted colliders. TileSet collision polygons are used for tile-aligned arena boundaries. Moving platforms, crates, hazards, and wind stay separate dynamic/environment nodes.
- TileMapLayers are populated semantic/physics data but hidden under the final illustrated backgrounds and floor/platform art to preserve the approved visual design. Fighter movement remains continuous `CharacterBody2D` physics.

## Step 10: Multiple-Instance Testing
- In Godot Editor: **Debug -> Customize Run Instances...** -> enable **Run Multiple Instances** and set **Instance Count = 2**.
- Earlier notes describe a two-instance test. It was not rerun during Phase 2; the existing live test verifies local P1/P2 inputs in a single process, not networking or shared-state behavior between instances.

## Step 11: Windows Export
- `export_presets.cfg` contains a runnable Windows Desktop x86_64 preset with tools, tests, model files and partial downloads excluded. `backend/` contains a `.gdignore`, so Godot never imports or exports it. An exported game downloads the model into `user://models/` (never into the `.pck`) or uses `models/` next to the `.exe`.
- Export templates, a current export, the exported startup, and the bundled NobodyWho DLL were not verified in Phase 2. Treat the older export claims as historical until a clean export is checked on the integration machine.
