# University Project Setup Guide — Aladdin: Battle of Agrabah (Phase 1)

This document records the 11 mandatory setup steps completed for **Aladdin: Battle of Agrabah**.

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

Git excludes generated Godot caches and exports, local GGUF model weights, temporary files/secrets, and only native binary formats inside `addons/nobodywho/`. Required Godot UIDs, project source, scenes/resources, and NobodyWho integration/configuration files remain tracked. The official NobodyWho v13.0.0 native libraries are installed with `scripts/setup_nobodywho.ps1` because multiple platform binaries exceed GitHub's 100 MiB file limit. Each teammate downloads the 1.04 GB GGUF model independently; it is never committed.
- `.gitignore` excludes generated Godot caches/builds/exports, local GGUF weights, temporary files/secrets, and NobodyWho native binaries under `addons/nobodywho/` only.
- Required Godot `.uid` files and NobodyWho extension configuration remain tracked; the pinned release installer supplies native libraries.
- Documentation files created: `README.md`, `docs/SETUP.md`, `docs/AI_SETUP.md`, `docs/TEAM_WORKFLOW.md`, `docs/ASSET_CREDITS.md`, `docs/TEST_REPORT.md`.

## Step 4: Team Git Rules
- See [TEAM_WORKFLOW.md](TEAM_WORKFLOW.md) for protected `main`, PR reviews, branch names (`feature/ui-ux`, `feature/gdscript`, `feature/multiplayer`, `feature/ai-integration`), and model exclusion rules.
- Git initialization, remote creation, branch protection, and teammate test commits are manual team tasks.

## Step 5: NobodyWho Plugin Installation
- Installed **NobodyWho Godot GDExtension v13.0.0** (`https://github.com/nobodywho-ooo/nobodywho/releases/tag/nobodywho-godot-v13.0.0`) under `addons/nobodywho/`.
- Teammates can install dependencies by double-clicking the root `setup.bat` on Windows or running `pwsh ./setup.ps1`; the script pins NobodyWho v13.0.0 and the project model. Restart Godot after installation.
- Contains `nobodywho.gdextension` (`compatibility_minimum = 4.6`, `entry_symbol = "gdext_rust_init"`) and native libraries including `libnobodywho-godot-x86_64-pc-windows-msvc-release.dll`.
- Verified classes in Godot `ClassDB`: `NobodyWho`, `NobodyWhoModel`, `NobodyWhoChat`, `NobodyWhoTokenStream`, `NobodyWhoPrompt`, `NobodyWhoSamplerBuilder`, `NobodyWhoSamplerPresets`.

## Step 6: GGUF Model Download & Inference Test
- The local model used by this project is `Qwen2.5-1.5B-Instruct` (`Q4_K_M`, Apache-2.0, `1,117,320,736` bytes), downloaded independently into `models/qwen2.5-1.5b-instruct-q4_k_m.gguf`; Git excludes it.
- Verified both English and Arabic prompt generation through `AIService.gd` -> `NobodyWhoModel` & `NobodyWhoChat`. See [AI_SETUP.md](AI_SETUP.md).

## Step 7: Shared Project Settings
- Resolution: `1280 × 720`, `canvas_items` stretch mode, `expand` aspect.
- Texture filtering: `default_texture_filter=0` (Nearest pixel-art crispness).
- Target FPS: `60` (`physics_ticks_per_second=60`, `Engine.max_fps = 60`).
- Independent `p1_*` and `p2_*` InputMap actions plus `pause_game`, `ui_confirm`, and `toggle_fullscreen` (`F11`).

## Step 8: Required Autoloads
Registered in `project.godot`:
- `Constants` -> `res://autoload/Constants.gd`
- `Grid` -> `res://autoload/Grid.gd`
- `SettingsManager` -> `res://autoload/SettingsManager.gd`
- `AudioManager` -> `res://autoload/AudioManager.gd`
- `AIService` -> `res://autoload/AIService.gd`
- `GameManager` -> `res://autoload/GameManager.gd`
- `SceneManager` -> `res://autoload/SceneManager.gd`

## Step 9: Grid, TileMapLayer, and TileSet
- Shared `32 × 32` TileSet (`res://assets/tilesets/agrabah_tileset.tres`) with Physics Layer 0 collision polygons and custom data layers (`walkable`, `tile_kind`, `surface`).
- Every arena (`ArenaMarketplace`, `ArenaPalace`, `ArenaCave`, `ArenaDesert`) uses 4 `TileMapLayer` nodes (`GroundLayer`, `EnvironmentLayer`, `DecorationsLayer`, `BoundaryLayer`) registered with `Grid.register_arena_layers()`.
- Fighter movement remains smooth continuous `CharacterBody2D` physics.

## Step 10: Multiple-Instance Testing
- In Godot Editor: **Debug -> Customize Run Instances...** -> enable **Run Multiple Instances** and set **Instance Count = 2**.
- Verified launching 2 simultaneous instances side-by-side (`LiveWindowVerify.tscn`) with zero shared-state crashes or lock errors.

## Step 11: Early & Final Windows Export
- Configured `export_presets.cfg` (`Windows Desktop` preset -> `exports/windows/AladdinBattleOfAgrabah.exe`).
- Export templates for `4.7.2.stable` verified at `%APPDATA%\Godot\export_templates\4.7.2.stable\`.
- Early test export and final export both succeeded, packaging `AladdinBattleOfAgrabah.exe`, `AladdinBattleOfAgrabah.pck`, and `libnobodywho-godot-x86_64-pc-windows-msvc-release.dll`.
