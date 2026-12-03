# Test & Quality Assurance Report — Aladdin: Battle of Agrabah

> Historical record (Phases 1–2). Current test commands and results: [README.md](../../README.md#running-tests) and [ROLE4_AI_INTEGRATION.md](../ROLE4_AI_INTEGRATION.md#12-test-results-run-on-2026-12-03-windows-11-rtx-3050). Single Player is now implemented as Player VS AI.

## Phase 2 Validation (December 3, 2026)

- Godot 4.7.2 Standard with Compatibility renderer. Import/parsing completed after the Phase 2 edits.
- Baseline automated suite: 255 checks, 14 failures. Failures were obsolete expectations for cleared TileMapLayers, a third round after 2–0, and result-screen background path selection.
- Post-fix automated suite: 312 checks, 0 failures. Coverage includes all four 2–0/2–1 outcomes, first-to-two termination, tied-round sudden death, four populated Grid-backed arena maps, TileSet terrain/custom data, platform-rise reachability, single-player AI boundary, player persistence recovery, settings persistence, UI scene loading, and local input actions.
- Cross-process restart probe: **PASS** for volumes, fullscreen, resolution, screen shake, rebinding `p1_jump`, completed-match counters, last opponent, and last arena.
- Live physics/input suite (headless window backend): **PASS** for simultaneous local P1/P2 controls, movement, jump, special, pause/timer freeze, and runtime arena setup (Marketplace, Palace, Cave, Desert).
- Not verified in this phase: actual visual inspection (Windows was at its lock screen), multiplayer networking, NobodyWho inference (the local GGUF file is absent), and a clean Windows export.
- Test save files are removed by the probes and are not project assets.

The remainder of this file records historical Phase 1 test claims. Those results were not rerun or independently verified in Phase 2 and must not be treated as current evidence.

## Environment Under Test
- **Godot Version:** `4.7.2.stable.official.ed1daf0bf` (Standard Edition)
- **Renderer:** `gl_compatibility` (OpenGL 3.3.0 NVIDIA 537.70 / RTX 3060 Laptop GPU)
- **NobodyWho Plugin:** `v13.0.0` (`nobodywho-godot-v13.0.0`)
- **GGUF Model:** `models/qwen2.5-1.5b-instruct-q4_k_m.gguf` (`1,117,320,736` bytes, Apache-2.0)

---

## Executed Tests & Results

### 1. Automated Setup, Gameplay & UI Suite (`tests/BattleTestSuite.tscn`)
- **Command:** `Godot_v4.7.2-stable_win64_console.exe --headless --path . "res://tests/BattleTestSuite.tscn"`
- **Result:** **PASS (`186 checks, 0 failures`, exit code `0`)**
- **Verified Coverage:**
  - Compatibility renderer (`gl_compatibility`), Nearest texture filtering (`0`), `1280×720` viewport.
  - All 7 autoloads (`Constants`, `Grid`, `SettingsManager`, `AudioManager`, `AIService`, `GameManager`, `SceneManager`).
  - All 23 InputMap actions (`p1_*`, `p2_*`, `pause_game`, `ui_confirm`, `toggle_fullscreen`).
  - `Grid.gd` conversions & bounds validation; `agrabah_tileset.tres` (`32×32` + physics collision + custom data).
  - All 4 `CharacterData` resources (`aladdin`, `jafar`, `genie`, `jasmine`) and all 16 animations per fighter.
  - All 4 `ArenaData` resources and scenes (`marketplace`, `palace`, `cave`, `desert`) with populated `TileMapLayer` nodes & spawn markers.
  - `CharacterSelectionManager` independent selection, mirror match, and dual-confirmation gating; `ArenaSelectionManager`.
  - Combat damage, duplicate `swing_id` hit prevention, blocking (75% reduction), draw handling (0 wins awarded), and Best-of-3 match completion.
  - `SettingsManager` `ConfigFile` save/load/reset persistence.
  - All 11 UI scenes load & instantiate with valid scripts.
  - `AIService` plugin detection, missing model graceful error, and labeled Offline FAQ Fallback.

### 2. Live Windowed Gameplay & Input Simulation (`tests/LiveWindowVerify.tscn`)
- **Command:** `Godot_v4.7.2-stable_win64_console.exe --path . "res://tests/LiveWindowVerify.tscn"`
- **Result:** **PASS (`LIVE_WINDOW_VERIFY=PASS`, exit code `0`)**
- **Verified Coverage:**
  - `1280×720` windowed launch with OpenGL Compatibility renderer.
  - Countdown transition into `PLAYING`.
  - Simultaneous `p1_move_right` (`dx1 = +103.42`) & `p2_move_left` (`dx2 = -106.25`).
  - P1 jump (`y = 516.35`), P2 special ability activation (`stats_specials_used >= 1`).
  - `MatchManager.set_paused(true)` freezes `round_timer` accurately.

### 3. Multiple-Instance Side-by-Side Testing
- **Command:** Launched two simultaneous instances of `LiveWindowVerify.tscn` via `Start-Process` side-by-side.
- **Result:** **PASS** — Both instances initialized `NobodyWho` and OpenGL independently, ran simultaneously, and output `LIVE_WINDOW_VERIFY=PASS` with zero shared-state lock errors.

### 4. Local NobodyWho + GGUF Inference Test (`tests/test_ai_prompt.gd`)
- **Command:** `Godot_v4.7.2-stable_win64_console.exe --headless --path . --script "res://tests/test_ai_prompt.gd"`
- **Result:** **PASS (`TEST_AI_RESULT=PASS`)**
- **Observed Metrics (Vulkan0 RTX 3060 GPU offload, 29/29 layers):**
  - Model load time: `4335 ms`
  - English prompt (`"Introduce yourself as the magical Genie and explain the rules of a two-player arcade fighting game."`): generated coherent response in `6983 ms`
  - Arabic prompt (`"من أنت؟ واشرح باختصار طريقة اللعب لشخصين."`): generated Arabic response in `1633 ms`

### 5. Windows Export & Exported Executable Tests
- **Export Command:** `Godot_v4.7.2-stable_win64_console.exe --headless --path . --export-release "Windows Desktop" "exports/windows/AladdinBattleOfAgrabah.exe"`
- **Export Result:** **PASS** — Generated:
  - `exports/windows/AladdinBattleOfAgrabah.exe` (`109,168,640` bytes)
  - `exports/windows/AladdinBattleOfAgrabah.pck` (`1,091,876` bytes)
  - `exports/windows/libnobodywho-godot-x86_64-pc-windows-msvc-release.dll` (`143,583,232` bytes)
- **Exported GUI Window Launch (`-- --smoke-test`):** **PASS (`GUI_EXPORT_EXIT=0`, `SMOKE_TEST_RESULT=PASS`)**
- **Exported NobodyWho + GGUF AI Test (`--headless -- --smoke-test-ai`):** **PASS (`HEADLESS_EXPORT_EXIT=0`, `SMOKE_NOBODYWHO_AVAILABLE=true`, `SMOKE_AI_OK=true`, `SMOKE_TEST_RESULT=PASS`)**

---

## Tests Not Executed / Manual Team Tasks
- **Physical Two-Human-Player Keyboard Session & Interactive Mouse Walkthrough:** Automated `Input.action_press` simulation verified simultaneous P1/P2 movement, jumping, specials, and pause; an interactive playtest by two human players on a physical keyboard (including testing for keyboard-hardware ghosting on specific laptop keyboards) and visual inspection of every menu screen is recommended before final classroom demo.
- **Manual Git/GitHub Tasks:** Git repository initialization, GitHub remote setup, branch creation (`feature/ui-ux`, `feature/gdscript`, `feature/multiplayer`, `feature/ai-integration`), branch protection rules, and teammate test commits are intentionally left for the team to perform manually.
