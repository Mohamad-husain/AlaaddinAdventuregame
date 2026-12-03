# Phase 6 — Final Acceptance Report

> Historical record (Phase 6). Statements below that Single Player / combat AI is unavailable are superseded: Player VS AI (Easy/Medium/Hard) now exists; see [README.md](../../README.md) and [ROLE4_AI_INTEGRATION.md](../ROLE4_AI_INTEGRATION.md#15-player-vs-ai-combat-opponent).

**Project:** Aladdin: Battle of Agrabah  
**Acceptance date:** 2026-12-03  
**Engine checked:** Godot 4.7.2 Standard (`4.7.2.stable.official.ed1daf0bf`), GDScript  
**Renderer:** Compatibility (`gl_compatibility`)  
**Tested working copy:** local only; existing uncommitted changes preserved

## Executive summary

The current source project imports and starts, the complete automated suite passes **312/312**, and the live window verifier passes at the configured **1280×720** viewport. The local game renders its main menu, mode selection, character/arena selection flow, battle HUD, pause and settings overlays, help, credits, and Genie Assistant. Rendered checks were useful but did not exercise every screen and all fighter/arena combinations through complete played matches. Therefore this is **not an unconditional final visual/gameplay sign-off**.

The shared settings, autoloads, input actions, Grid/TileMapLayer/TileSet model, persistence implementation, and Best-of-3/draw logic have source and automated-test evidence. The GUI shows Aladdin as fixed Player 1, the opponent roster, four arena choices, a 60-second battle HUD, three lit lamp icons for each fighter at match start, pause/settings navigation, and an explicit notice that combat AI is not implemented. Single Player combat AI, online networking, live NobodyWho inference, physical two-human play, perceptual audio playback, and a Windows release export are **not validated as complete**. Windows export was blocked because Godot 4.7.2 export templates are not installed.

No gameplay, design, code, assets, project settings, or Git state were changed during these tests. The only project file created/modified in this phase is this report.

## Safety and environment

- A pre-test Git status snapshot already existed at `C:\Users\user\AppData\Local\Temp\aladdin_phase6_git_status_before.txt` (408 entries from earlier uncommitted project work). No Git command that changes state, staging, commit, branch, remote, or GitHub operation was performed.
- A lightweight checkpoint exists outside the project at `C:\Users\user\AppData\Local\Temp\aladdin_phase6_checkpoint_20261203_064103.zip` (136 source/config/doc files; no media/model/cache payload).
- At the final check, C: had about 4.54 GB free. `models/` contains no `.gguf` file. Export template directory `C:\Users\user\AppData\Roaming\Godot\export_templates\4.7.2.stable` is absent, so no export or exported executable launch was attempted; no dependency was downloaded.
- The GUI run used Godot 4.7.2 Standard on Windows and the Compatibility renderer (OpenGL Compatibility, Intel Iris Xe for the live verification).
- Instructor sources reviewed: `C:\Users\user\Downloads\_Godot-Group5-Roles .pdf` (2 pages) and `C:\Users\user\Downloads\Your Group Project Setup  (1).pdf` (2 pages). Prior Phase 1–5 evidence reviewed includes `docs/PROJECT_STRUCTURE_REPORT.md`, `docs/ASSET_CONSOLIDATION_REPORT.md`, `docs/TEST_REPORT.md`, `docs/SETUP.md`, `docs/TEAM_WORKFLOW.md`, `docs/ASSET_CREDITS.md`, `docs/AI_SETUP.md`, and `README.md`.

## Validation results

| Validation | Status | Evidence / boundary |
|---|---|---|
| Automated game suite | **PASS** | Godot 4.7.2 console ran `res://tests/BattleTestSuite.tscn`; output: `312 checks, 0 failures`, `ALL_GAMEPLAY_TESTS=PASS`, exit code 0. Includes project setup/autoloads, fighters/animations, four arena resources and Grid-built layers, selection managers, combat/block/special/deduplication, draws, all tested 2–0/2–1 completion paths, settings persistence, player FileAccess persistence/corrupt-file recovery, UI-scene instantiation/result screen, and AI unavailable/fallback behavior. Log: `%TEMP%\aladdin_phase6_final_tests.log`.
| Import and script/scene parse | **PASS** | `Godot_v4.7.2-stable_win64_console.exe --headless --editor --path . --quit`; exit 0, no ERROR/WARNING/parse-error matches. Log: `%TEMP%\aladdin_phase6_import.log`.
| Live windowed gameplay verifier | **PASS** | `res://tests/LiveWindowVerify.tscn`; actual 1280×720 Compatibility window reached PLAYING; test simulation confirmed P1/P2 simultaneous movement, P1 jump, P2 special use, pause/timer freeze, and runtime setup of Palace, Cave, Desert (Marketplace configured by verifier as well). `LIVE_WINDOW_VERIFY=PASS`, exit 0. Log: `%TEMP%\aladdin_phase6_live.log`. This is automated input/physics validation, not a two-human play session.
| Main scene and GUI navigation | **PARTIAL** | Rendered Windows window displayed Main Menu and opened mode selection, settings submenu and full Settings screen, How to Play, Credits, Genie Assistant and offline FAQ, character selection, arena selection, VS/loading transition, active Desert battle, pause and in-pause settings. Selection and back/menu navigation visibly worked. No visual capture files were saved; this describes observed GUI state.
| Responsive GUI | **PARTIAL** | Rendered GUI observed at the configured 1280×720 and the 960×540 option. Main menu and Settings remained inside the window; Settings at 960×540 became dense/small. Maximized rendering was also observed. 4:3, ultrawide, arbitrary desktop resizing, and per-screen visual inspection at each resolution were not completed. No confirmed defect was changed.
| Combat & outcomes in rendered play | **PARTIAL** | Rendered battle showed round/timer/health HUD and three initially illuminated lamps per side. Pressing the special input visibly produced an effect/energy change; pause/resume and timer progression were observed. No full set of human-played KO and timeout matches was performed. Automated suite covers result logic but not real rendered match playthroughs.
| Actual sound/music listening | **NOT TESTED** | `AudioManager` maps existing Music/SFX streams and bus routing; import/test logs did not report missing media. This agent cannot establish audible playback or judge mixing by listening from screenshots/logs.
| Windows export and executable launch | **NOT TESTED** | Export preset exists, but export templates are missing. No export was attempted and no export artifact result is claimed.
| Resource references, duplicate media | **PASS** | Import/parse succeeded with no log errors. Hash scan of 119 retained media files found 0 duplicate hash groups. No `.gguf` in project working copy. This does not prove every dormant/dynamic path can be loaded in every GUI route.
| Existing warnings/errors | **PASS** | The three fresh validation logs had no `ERROR`, `WARNING`, `SCRIPT ERROR`, or parse-error matches. Historical reports list prior warnings/repairs and must be read as phase-specific history, not fresh Phase 6 failures.
| `git diff --check` / whitespace | **NOT TESTED** | Earlier Phase 5 report notes whitespace-at-EOF and line-ending normalization notices in existing user changes. No edits to source were made to address those items here; no new diff audit was run.

## Academic compliance matrix — Part 1: UI/UX Design

| Instructor requirement | Status | Evidence and limits |
|---|---|---|
| Main Menu | **PASS** | Rendered `scenes/menus/MainMenu.tscn`; title art, Play, Ask the Genie, Settings, Exit and Credits footer displayed; Play navigated to mode choice. `project.godot:10` selects splash entry; `scripts/ui/MainMenu.gd` owns main menu behavior. Visual review was on the local Windows build, not export.
| Lobby and screen flow | **PASS** | Character selection → arena selection → VS/loading → battle was traversed in GUI. `scripts/ui/CharacterSelect.gd`, `scripts/ui/ArenaSelect.gd`, `scripts/ui/VSLoadingScreen.gd`; `autoload/SceneManager.gd`; corresponding `scenes/menus/*.tscn`. Local mode available; Single Player is visibly marked unavailable pending combat AI.
| Gameplay HUD | **PARTIAL** | `scripts/ui/BattleHUD.gd:4–34, 60–84` defines health, energy/special, portraits, timer, round, lamps and announcements. Render showed health bars, round/timer and 3 lit lamps per side. Full combat status/hit feedback/every character visual state was not manually exercised.
| Pause Menu | **PASS** | Rendered pause overlay during active round with Resume, Restart Match, Settings, Return to Main Menu. Resume returned to gameplay; settings and menu navigation worked. `scenes/components/PauseOverlay.tscn`, `scripts/ui/PauseOverlay.gd`.
| Game Over / victory and defeat screens | **PARTIAL** | Result screen scene/script and automated assertions cover winner, score, selected arena, game mode and buttons (`tests/battle_test_suite.gd` suite section [8/9], `scripts/ui/MatchResultScreen.gd`). Actual completed match was not played to a rendered result; visual winner/defeat/rematch scene remains NOT TESTED.
| Settings | **PARTIAL** | Rendered Settings screen provides Master/Music/SFX levels, display resolution/fullscreen, screen shake and key rebinding controls. 1280×720 was restored. The 960×540 layout became dense. No audio was audibly evaluated and no key rebinding round-trip was manually played in GUI. `scenes/menus/SettingsScreen.tscn`, `scripts/ui/SettingsScreen.gd`, `autoload/SettingsManager.gd:64–110,121–151`.
| Consistent color palette and fonts | **PASS** | `autoload/Constants.gd:38–49` declares common navy/gold/turquoise/purple/crimson/sand palette; shared themes in `resources/themes/`; Cairo font `assets/fonts/Cairo-Regular.ttf`. Rendered screens broadly share dark panels, gold trim, turquoise secondary accents and a consistent display type treatment. Detailed contrast/accessibility audit NOT TESTED.
| Tile art and icons | **PASS** | UI/arena/fighter artwork, SVG controls and lamp indicators reside under `assets/`; rendered icons and illustrations appear. 119 final retained media enumerated; see Appendix B. Artwork provenance is unresolved (see limitations).
| Placeholder-to-final asset pipeline | **PARTIAL** | Current project uses consolidated final art, with separate asset source notes and historical reports. No repeatable UI placeholder-to-final source pipeline or complete creator/license manifest is evidenced; `docs/ASSET_CREDITS.md` says final illustrated character/arena/UI asset creators/licenses were not included in packages.
| Control nodes | **PASS** | UI scenes are `Control`-based and construct menus/HUD/settings; all 11 relevant UI screens are instantiated by automated suite. Individual node tree has not been separately audited in this Phase 6 pass.
| Theme resources | **PASS** | `resources/themes/agrabah_theme.tres`, `character_select_theme.tres`, and `main_menu_theme.tres`; scene tests instantiate UI scenes. Theming is applied/shared across interfaces.
| Anchors and containers | **PARTIAL** | Scenes use anchored Control layout and containers; expanded canvas rendering works at the design size and usable at 960×540. Settings appears dense at 960; arbitrary aspect/resizing and every screen's clipping were not exhaustively inspected.
| Responsive layouts | **PARTIAL** | 960×540 and design 1280×720 observed; maximized desktop window observed. Text density/layout at 960 is a concern. No complete 4:3, ultrawide or all-screen resize matrix was run.
| Tween/AnimationPlayer usage | **PASS** | `scripts/ui/VSLoadingScreen.gd` uses Tween transitions/loading progress; `scripts/gameplay/ArenaBase.gd` uses Tweens for moving platforms/environmental ambience; fighter scene includes animated sprite state. Selection/loading and transitions rendered. No separate animation-timing/skip audit was run.
| Sound and music | **PARTIAL** | Audio buses and `autoload/AudioManager.gd:10–33,37–107` route five BGM streams and SFX; Settings exposes three volumes. Actual audible playback, restart/loop transitions and mix quality were not tested perceptually.
| TileSet configuration | **PASS** | `resources/tilesets/agrabah_tileset.tres:266–282` uses 32×32 cells, terrain set, physics layer and custom data. Automated suite verifies settings/resource. `autoload/Grid.gd` populates semantic TileMapLayers.
| Tile size | **PASS** | `autoload/Constants.gd:17`; shared resource `resources/tilesets/agrabah_tileset.tres:266` uses 32×32. Tests assert shared size.
| Terrain sets | **PASS** | TileSet lines 268–276 define sand, marble, basalt, moon_sand; automated test checks terrain set/types.
| Custom data layers | **PASS** | TileSet lines 277–282 define `walkable`, `tile_kind`, `surface`; Grid stamps cell metadata and layer values. Automated test checks them.

## Academic compliance matrix — Part 2: GDScript Implementation and Integration

| Instructor requirement | Status | Evidence and limits |
|---|---|---|
| Core gameplay loop | **PASS** | `scripts/gameplay/BattleScene.gd`, `scripts/managers/MatchManager.gd:49–109,168–238`; automated suite and live verifier exercise startup, countdown, playing, pause and result rules. A user-played full match remains untested.
| Movement, jumping, attacks, blocking and combat | **PARTIAL** | `scripts/characters/Fighter.gd` and `scripts/controllers/FighterInputController.gd` implement the continuous fighter controller; automated suite covers combat/block/special; live test covers both movement/jump/special; rendered play showed one special. Full physical controls, hit windows, block timing, knockouts, and every fighter's attacks are not visually/play tested.
| Grid.gd helper | **PASS** | `autoload/Grid.gd:1–162` provides 32-pixel conversion, bounds, occupancy/metadata, spawn alignment and arena map construction; suite asserts Grid behavior and live verifier checks populated arenas.
| Data grid as source of truth | **PARTIAL** | Grid-backed static arena cells and platform geometry are generated by `Grid.build_arena_data()` (`autoload/Grid.gd:26+`, called in `scripts/gameplay/ArenaBase.gd:54`). Fighter movement, hits and collision remain continuous physics and arena moving objects/hazards use runtime bodies. This scoped design is appropriate for a platform fighter; do not claim the Grid is authoritative for all runtime collision/combat.
| TileMapLayer integration | **PASS** | `scripts/gameplay/ArenaBase.gd` binds ground/environment/boundary/decor TileMapLayers and asks Grid to populate them. Automated suite checks non-empty layers in all arenas. Layer visuals are hidden/secondary behind approved illustrated art per setup docs.
| Scene architecture | **PASS** | Separate menus, character, arena, gameplay, combat, UI, controllers, managers, AI, resources and autoloads; all eleven UI screens instantiate under suite. `docs/PROJECT_STRUCTURE_REPORT.md` documents the Phase 5 structure.
| Autoloads | **PASS** | `project.godot:18–26` registers Constants, Grid, SettingsManager, AudioManager, AIService, GameManager, SceneManager; test suite checks registration/runtime availability.
| State machines | **PASS** | `autoload/Constants.gd` enums model match/fighter states; `MatchManager.gd` transitions LOAD/COUNTDOWN/PLAYING/ROUND_END/MATCH_END and locks duplicate resolution. Suite checks round/match transitions.
| Game-over/restart loop | **PARTIAL** | Round/match result and Restart/Rematch/Main Menu/Change Rival hooks exist, tested through automated scene/rules checks. Rendered game was paused, not played through victory/rematch or restart navigation.
| Save/load using FileAccess and ConfigFile | **PASS** | Settings `ConfigFile` in `autoload/SettingsManager.gd:64–110`; player progress `FileAccess` in `autoload/GameManager.gd:152–183`. Suite and prior phase restart probes validate settings/persistence/corruption recovery. Match selection and local state are not equivalent to network persistence.
| `p1_*` and `p2_*` Input Map | **PASS** | `project.godot:39–160` defines separate action maps for movement, jump/crouch, light/heavy/block/special/dash/confirm; settings manager supports rebinding. Suite verifies presence; live automated simulation confirms simultaneous local movement.
| Integration readiness | **PARTIAL** | Existing role boundaries, stable autoloads, protected FighterInputController, AIService, GenieAssistant and plugin remain. Single Player has no combat AI; networking is not implemented/tested; Role 4 LLM currently cannot infer without model; credit author/licenses unknown. `docs/TEAM_WORKFLOW.md`, `README.md`, `docs/AI_SETUP.md` state constraints.
| Export readiness | **NOT TESTED** | Windows x86_64 preset at `export_presets.cfg:1–12,21+` exists; excludes `tools/*`, `tests/*`, `scripts/tests/*`, `models/*`. Export templates missing, so no export, DLL bundle, release startup or clean-machine check was possible. Preset presence is not export proof.

## Project-specific feature status

| Feature | Status | Evidence |
|---|---|---|
| Aladdin permanent P1 | **PASS** | `autoload/GameManager.gd:6–7` defaults `p1_character_id="aladdin"`; `CharacterSelectionManager` constrains P1; GUI showed fixed Aladdin Player 1.
| Jafar, Genie, Jasmine as opponent roster | **PASS** | `GameManager.gd:26` character order is Aladdin/Jafar/Genie/Jasmine; GUI displayed the three opponent cards; automated data/animation tests cover all four fighter resources.
| Single Player mode | **PARTIAL** | Mode choice is present but visibly labels “Combat AI not implemented yet”; `GameManager.gd:9–13` has mode and `COMBAT_AI_IMPLEMENTED=false`; `BattleScene.gd:29,80` blocks/announces it. Do not represent single-player opponent behavior as implemented.
| Local Multiplayer mode | **PASS** | Local shared-screen mode present and visibly labeled; separate `p1_*`/`p2_*` actions; automated live verifier confirmed simulated simultaneous inputs. Two physical human players and hardware key rollover NOT TESTED.
| Best of 3 / first to two rounds | **PASS** | `Constants.gd:12–14`; `MatchManager.gd:59–74,211–214`; suite covers wins 2–0 and 2–1.
| Draw behavior | **PASS** | `MatchManager.gd:155–165,190–214`; tied timeout/double KO gives no round win and continues to extra/tiebreaker round; suite covers draw scoring and extended match. Rules as implemented can exceed three rounds on draws.
| Four distinct arenas with progressive difficulty | **PARTIAL** | Arena resources and selection cards exist for Marketplace, Royal Palace, Cave of Wonders, Arabian Desert; UI labels increasing EASY/MEDIUM/HARD/VERY HARD; suite loads all four. Actual comparative environmental difficulty/balance was not play-tested and should be described as configured rating rather than validated difficulty progression.
| Elevated platforms and aerial combat | **PARTIAL** | Arena layouts include elevated platform bodies; live verifier observed jump; automated platform-rise reachability test is in prior test record. Aerial hit interactions were not manually tested.
| Environmental hazards and moving platforms | **PARTIAL** | `ArenaBase.gd` creates Cave lava hazard, Desert moving platform/fall zone, Marketplace crate and arena environment; runtime verifier sets up all arenas. Actual player-triggered hazards/platform ride were not manually played in each arena.
| Character selection | **PASS** | GUI selection screen was rendered; Aladdin pinned and opponent cards change selection; suite tests independent selection and confirmation gates.
| Arena selection | **PASS** | GUI showed all four cards and previews; card highlight selected; suite validates ArenaSelectionManager.
| VS loading screen | **PARTIAL** | Scene and Tween/progress/versus presentation exist and transition to battle was observed. The splash was brief; full asset/text/animation review was not completed.
| Battle countdown | **PARTIAL** | `MatchManager.gd:78–107` emits countdown sequence and live verifier reached PLAYING. The GUI was entered after countdown had elapsed; visual countdown was not deliberately observed frame-by-frame.
| Health bars | **PARTIAL** | HUD script/node exists and battle view displayed health bars. Health damage/update relation was covered by automated tests, but each attack/hazard type was not visually inspected.
| Three initially filled round-loss lamps per fighter | **PASS** | `BattleHUD.gd:4–5,14,23`; initial battle screenshot showed all three lamp icons illuminated for both fighters; suite checks score/lamp updates. Lamps represent available rounds/round losses by the HUD design.
| Special ability indicators | **PARTIAL** | HUD has energy/special status fields; energy input cost and special activation tested; active battle HUD contains bars. Full cooldown/readiness visual states were not manually observed.
| Victory and defeat screens | **PARTIAL** | Result screen scene and winner/score assertions are in suite; no rendered completed match reached victory/defeat in this GUI session.
| Rematch and navigation | **PARTIAL** | Result screen provides rematch/change rival/main menu code and suite instantiates/asserts buttons; rendered pause/Main Menu navigation works. Rematch after a real match remains untested.

## Highest-priority remaining issues

1. **High — No combat AI:** Single Player is unavailable/incomplete. User-facing mode warning is present and accurate; no AI behavior is claimed. Owner: Role 2/gameplay integration (with team approval), outside scope to implement in acceptance.
2. **High — No export verification:** Windows preset exists but required Godot 4.7.2 export templates are missing. Supply templates on integration machine, export and launch a clean build before delivery; avoid interpreting the prior historical Phase 1 export claims as current working-copy evidence.
3. **High — No final full rendered playthrough:** Result/victory/defeat/rematch, all characters in battle, four arena hazard interactions, local two-human keyboard play, and full 2–0/2–1 GUI outcomes remain unchecked. Automated assertions do not substitute for these.
4. **Medium — Visual responsiveness sign-off incomplete:** GUI was observed at design and 960×540 size, but no full multi-aspect/full-screen resize sweep was completed. At 960×540 the settings key map is dense. Inspect all screens before calling responsive acceptance complete.
5. **Medium — Sound not auditioned:** Runtime asset routing and audio stream references exist but playback and mix are not perceptually verified.
6. **Medium — Artwork/source attribution incomplete:** `docs/ASSET_CREDITS.md` records that source packages did not provide creator/license information for final character/arena/UI artwork. Obtain records from the asset owner; do not reuse the runtime Credits screen's “procedurally generated ... CC0” line as verified provenance without evidence.
7. **Medium — Role 3 networking not delivered/verified:** Local same-machine P1/P2 is not network multiplayer. No host/join, replication, online synchronization, or two-instance network test is claimed.
8. **Medium — Role 4 inference unavailable in this copy:** NobodyWho addon files and GDScript integration point are present, but there is no local GGUF model. GUI says model missing and FAQ fallback works. Live LLM inference is not tested.
9. **Low — Existing role-name placeholders:** `scenes/menus/CreditsScreen.tscn` shows team-member placeholder names; replace only with team-provided names at integration time.

## Integration boundaries and readiness

- **Role 1 UI/UX:** Screens/navigation, theme/palette, layout components, settings, Tween and HUD paths exist; rendered UI is partially accepted. Finish responsive/aspect and actual audio inspection; resolve credits provenance and team placeholders.
- **Role 2 GDScript:** Core local fighter/match/Grid/persistence implementation passes suite/live verifier; Single Player combat AI is explicitly incomplete; export remains untested.
- **Role 3 networking:** Preserve `scripts/controllers/FighterInputController.gd`, `LocalPlayerController.gd`, public fighter/match signals and local input extension points. Do not call networking complete; no networking behavior was changed here.
- **Role 4 LLM:** Preserve `autoload/AIService.gd`, `scripts/ai/GenieAssistant.gd`, `scenes/ai/GenieAssistant.tscn`, NobodyWho addon internals, `setup.bat`, `setup.ps1`, and model docs. No model was downloaded and no LLM behavior was altered. Current GUI confirmed missing-model state and offline FAQ fallback.
- **Media:** Retained runtime media count is 119: 92 PNG, 23 WAV, 3 SVG, 1 TTF. Four arena JSON layouts are additional data, not counted as runtime media. Hash scan found zero duplicate retained media. No media was added or removed.

## Proposed follow-up before submission

1. On an integration computer with Godot 4.7.2 Standard export templates, export the Windows Desktop preset and launch the exported EXE; verify the NobodyWho native library and no-model fallback in the packaged build.
2. Run a short rendered test checklist at 1280×720, 960×540, a 4:3 size, ultrawide, and fullscreen. Visit each screen; deliberately reach a result and test rematch, change rival, return menu, restart, navigation, and F11.
3. Play all four fighters against Aladdin across each arena; trigger every hazard/moving platform, test jump/aerial hits, block/dash/each attack/special, pause/settings/resume, and a two-person physical keyboard session. Capture the countdown and result HUD visually.
4. Audition menu/arena BGM, attack/hazard/round/end SFX and adjust only if owners approve. Keep existing designed audio unless an observed problem is recorded.
5. Obtain documented licenses/creators for final artwork and replace credit placeholders with team-provided names. Do not infer generated/CC0 provenance.
6. Implement networking and model-backed LLM behavior only in Roles 3/4, with their existing interfaces protected; implement combat AI only under the assigned gameplay role and do not conflate it with Genie chat.

## Appendix A — Reviewed source/configuration and documentation inventory

The source/configuration/document set for the acceptance pass is the project-owned tree below (generated `.godot/` import/editor cache and its `.import` importer sidecars are excluded from the acceptance inventory; model binaries are excluded). File line references in the matrices point to the highest-value evidence. Detailed code line-by-line review history is in the Phase 1–5 reports; Phase 6 re-ran the tests and targeted runtime/configuration checks rather than representing an exhaustive new static-analysis pass.

### Project-owned non-cache file paths (268 files, excluding this report)
- `.editorconfig`
- `.gitattributes`
- `.gitignore`
- `addons/nobodywho/icon.svg`
- `addons/nobodywho/libnobodywho-godot-x86_64-pc-windows-msvc-release.dll`
- `addons/nobodywho/LICENSE`
- `addons/nobodywho/nobodywho.gdextension`
- `addons/nobodywho/nobodywho.gdextension.uid`
- `assets/arenas/agrabah_marketplace/background.png`
- `assets/arenas/agrabah_marketplace/background_full.png`
- `assets/arenas/agrabah_marketplace/background_screen.png`
- `assets/arenas/agrabah_marketplace/crate.png`
- `assets/arenas/agrabah_marketplace/floor.png`
- `assets/arenas/agrabah_marketplace/layout.json`
- `assets/arenas/agrabah_marketplace/platform.png`
- `assets/arenas/agrabah_marketplace/preview.png`
- `assets/arenas/agrabah_marketplace/preview_filled.png`
- `assets/arenas/arabian_desert/background.png`
- `assets/arenas/arabian_desert/background_full.png`
- `assets/arenas/arabian_desert/background_screen.png`
- `assets/arenas/arabian_desert/floor.png`
- `assets/arenas/arabian_desert/layout.json`
- `assets/arenas/arabian_desert/platform.png`
- `assets/arenas/arabian_desert/preview.png`
- `assets/arenas/cave_of_wonders/background.png`
- `assets/arenas/cave_of_wonders/background_full.png`
- `assets/arenas/cave_of_wonders/background_screen.png`
- `assets/arenas/cave_of_wonders/floor.png`
- `assets/arenas/cave_of_wonders/lava.png`
- `assets/arenas/cave_of_wonders/layout.json`
- `assets/arenas/cave_of_wonders/platform.png`
- `assets/arenas/cave_of_wonders/preview.png`
- `assets/arenas/cave_of_wonders/preview_filled.png`
- `assets/arenas/royal_palace/background.png`
- `assets/arenas/royal_palace/floor.png`
- `assets/arenas/royal_palace/layout.json`
- `assets/arenas/royal_palace/platform.png`
- `assets/arenas/royal_palace/preview.png`
- `assets/audio/music/bgm_cave.wav`
- `assets/audio/music/bgm_desert.wav`
- `assets/audio/music/bgm_marketplace.wav`
- `assets/audio/music/bgm_menu.wav`
- `assets/audio/music/bgm_palace.wav`
- `assets/audio/sfx/sfx_block.wav`
- `assets/audio/sfx/sfx_click.wav`
- `assets/audio/sfx/sfx_countdown.wav`
- `assets/audio/sfx/sfx_dash.wav`
- `assets/audio/sfx/sfx_draw.wav`
- `assets/audio/sfx/sfx_fight.wav`
- `assets/audio/sfx/sfx_heavy_attack.wav`
- `assets/audio/sfx/sfx_hit.wav`
- `assets/audio/sfx/sfx_hover.wav`
- `assets/audio/sfx/sfx_jump.wav`
- `assets/audio/sfx/sfx_land.wav`
- `assets/audio/sfx/sfx_light_attack.wav`
- `assets/audio/sfx/sfx_match_win.wav`
- `assets/audio/sfx/sfx_round_win.wav`
- `assets/audio/sfx/sfx_special_cosmic.wav`
- `assets/audio/sfx/sfx_special_royal.wav`
- `assets/audio/sfx/sfx_special_shadow.wav`
- `assets/audio/sfx/sfx_special_wind.wav`
- `assets/characters/aladdin/attack/attack_01.png`
- `assets/characters/aladdin/attack/attack_02.png`
- `assets/characters/aladdin/attack/attack_03.png`
- `assets/characters/aladdin/block/block_01.png`
- `assets/characters/aladdin/idle/idle_01.png`
- `assets/characters/aladdin/jump/jump_01.png`
- `assets/characters/aladdin/knockout/fallen_01.png`
- `assets/characters/aladdin/sprite_sheet.png`
- `assets/characters/aladdin/walk/walk_01.png`
- `assets/characters/aladdin/walk/walk_02.png`
- `assets/characters/aladdin/walk/walk_03.png`
- `assets/characters/aladdin/walk/walk_04.png`
- `assets/characters/genie/attack/attack_01.png`
- `assets/characters/genie/attack/attack_02.png`
- `assets/characters/genie/attack/attack_03.png`
- `assets/characters/genie/block/block_01.png`
- `assets/characters/genie/genie_sheet.png`
- `assets/characters/genie/idle/idle_01.png`
- `assets/characters/genie/jump/jump_01.png`
- `assets/characters/genie/knockout/fallen_01.png`
- `assets/characters/genie/sprite_sheet.png`
- `assets/characters/genie/walk/walk_01.png`
- `assets/characters/genie/walk/walk_02.png`
- `assets/characters/genie/walk/walk_03.png`
- `assets/characters/genie/walk/walk_04.png`
- `assets/characters/jafar/attack/attack_01.png`
- `assets/characters/jafar/attack/attack_02.png`
- `assets/characters/jafar/attack/attack_03.png`
- `assets/characters/jafar/block/block_01.png`
- `assets/characters/jafar/idle/idle_01.png`
- `assets/characters/jafar/jump/jump_01.png`
- `assets/characters/jafar/knockout/fallen_01.png`
- `assets/characters/jafar/sprite_sheet.png`
- `assets/characters/jafar/walk/walk_01.png`
- `assets/characters/jafar/walk/walk_02.png`
- `assets/characters/jafar/walk/walk_03.png`
- `assets/characters/jafar/walk/walk_04.png`
- `assets/characters/jasmine/attack/attack_01.png`
- `assets/characters/jasmine/attack/attack_02.png`
- `assets/characters/jasmine/attack/attack_03.png`
- `assets/characters/jasmine/block/block_01.png`
- `assets/characters/jasmine/idle/idle_01.png`
- `assets/characters/jasmine/jump/jump_01.png`
- `assets/characters/jasmine/knockout/fallen_01.png`
- `assets/characters/jasmine/sprite_sheet.png`
- `assets/characters/jasmine/walk/walk_01.png`
- `assets/characters/jasmine/walk/walk_02.png`
- `assets/characters/jasmine/walk/walk_03.png`
- `assets/characters/jasmine/walk/walk_04.png`
- `assets/effects/hit_sparks.png`
- `assets/effects/projectiles.png`
- `assets/environment/lantern.png`
- `assets/fonts/Cairo-Regular.ttf`
- `assets/tilesets/agrabah_tileset.png`
- `assets/ui/backgrounds/stage.png`
- `assets/ui/buttons/button_hover.png`
- `assets/ui/buttons/button_normal.png`
- `assets/ui/buttons/button_pressed.png`
- `assets/ui/health_bars/health_fill.png`
- `assets/ui/health_bars/health_frame.png`
- `assets/ui/icons/pause.svg`
- `assets/ui/icons/settings_gear.svg`
- `assets/ui/lives/lamp.png`
- `assets/ui/lives/lamp_empty.png`
- `assets/ui/logos/game_icon.svg`
- `assets/ui/logos/game_logo.png`
- `assets/ui/logos/logo_banner.png`
- `assets/ui/logos/red_ribbon.png`
- `assets/ui/logos/title_divider.png`
- `assets/ui/timer/timer_frame.png`
- `autoload/AIService.gd`
- `autoload/AIService.gd.uid`
- `autoload/AudioManager.gd`
- `autoload/AudioManager.gd.uid`
- `autoload/Constants.gd`
- `autoload/Constants.gd.uid`
- `autoload/GameManager.gd`
- `autoload/GameManager.gd.uid`
- `autoload/Grid.gd`
- `autoload/Grid.gd.uid`
- `autoload/SceneManager.gd`
- `autoload/SceneManager.gd.uid`
- `autoload/SettingsManager.gd`
- `autoload/SettingsManager.gd.uid`
- `default_bus_layout.tres`
- `docs/AI_SETUP.md`
- `docs/ASSET_CONSOLIDATION_REPORT.md`
- `docs/ASSET_CREDITS.md`
- `docs/asset_source_notes/aladdin_improved_assets.txt`
- `docs/asset_source_notes/genie_jasmine_art.txt`
- `docs/asset_source_notes/main_menu_ui.txt`
- `docs/PROJECT_STRUCTURE_REPORT.md`
- `docs/SETUP.md`
- `docs/TEAM_WORKFLOW.md`
- `docs/TEST_REPORT.md`
- `export_presets.cfg`
- `project.godot`
- `README.md`
- `resources/arenas/cave.tres`
- `resources/arenas/desert.tres`
- `resources/arenas/marketplace.tres`
- `resources/arenas/palace.tres`
- `resources/characters/aladdin.tres`
- `resources/characters/aladdin_portrait_illustrated.tres`
- `resources/characters/genie.tres`
- `resources/characters/genie_portrait_illustrated.tres`
- `resources/characters/jafar.tres`
- `resources/characters/jafar_portrait_illustrated.tres`
- `resources/characters/jasmine.tres`
- `resources/characters/jasmine_portrait_illustrated.tres`
- `resources/themes/agrabah_theme.tres`
- `resources/themes/character_select_theme.tres`
- `resources/themes/main_menu_theme.tres`
- `resources/tilesets/agrabah_tileset.tres`
- `scenes/ai/GenieAssistant.tscn`
- `scenes/arenas/ArenaCave.tscn`
- `scenes/arenas/ArenaDesert.tscn`
- `scenes/arenas/ArenaMarketplace.tscn`
- `scenes/arenas/ArenaPalace.tscn`
- `scenes/characters/Fighter.tscn`
- `scenes/combat/HitSpark.tscn`
- `scenes/combat/MagicProjectile.tscn`
- `scenes/components/PauseOverlay.tscn`
- `scenes/gameplay/BattleHUD.tscn`
- `scenes/gameplay/BattleScene.tscn`
- `scenes/menus/ArenaSelect.tscn`
- `scenes/menus/CharacterSelect.tscn`
- `scenes/menus/CreditsScreen.tscn`
- `scenes/menus/HowToPlayScreen.tscn`
- `scenes/menus/MainMenu.tscn`
- `scenes/menus/MatchResultScreen.tscn`
- `scenes/menus/SettingsScreen.tscn`
- `scenes/menus/SplashScreen.tscn`
- `scenes/menus/VSLoadingScreen.tscn`
- `scripts/ai/GenieAssistant.gd`
- `scripts/ai/GenieAssistant.gd.uid`
- `scripts/characters/CharacterData.gd`
- `scripts/characters/CharacterData.gd.uid`
- `scripts/characters/CharacterVisuals.gd`
- `scripts/characters/CharacterVisuals.gd.uid`
- `scripts/characters/Fighter.gd`
- `scripts/characters/Fighter.gd.uid`
- `scripts/combat/HitSpark.gd`
- `scripts/combat/HitSpark.gd.uid`
- `scripts/combat/MagicProjectile.gd`
- `scripts/combat/MagicProjectile.gd.uid`
- `scripts/controllers/FighterInputController.gd`
- `scripts/controllers/FighterInputController.gd.uid`
- `scripts/controllers/LocalPlayerController.gd`
- `scripts/controllers/LocalPlayerController.gd.uid`
- `scripts/gameplay/ArenaBase.gd`
- `scripts/gameplay/ArenaBase.gd.uid`
- `scripts/gameplay/ArenaData.gd`
- `scripts/gameplay/ArenaData.gd.uid`
- `scripts/gameplay/BattleScene.gd`
- `scripts/gameplay/BattleScene.gd.uid`
- `scripts/managers/ArenaSelectionManager.gd`
- `scripts/managers/ArenaSelectionManager.gd.uid`
- `scripts/managers/CharacterSelectionManager.gd`
- `scripts/managers/CharacterSelectionManager.gd.uid`
- `scripts/managers/MatchManager.gd`
- `scripts/managers/MatchManager.gd.uid`
- `scripts/setup_nobodywho.ps1`
- `scripts/ui/ArenaSelect.gd`
- `scripts/ui/ArenaSelect.gd.uid`
- `scripts/ui/BattleHUD.gd`
- `scripts/ui/BattleHUD.gd.uid`
- `scripts/ui/CharacterSelect.gd`
- `scripts/ui/CharacterSelect.gd.uid`
- `scripts/ui/CreditsScreen.gd`
- `scripts/ui/CreditsScreen.gd.uid`
- `scripts/ui/HowToPlayScreen.gd`
- `scripts/ui/HowToPlayScreen.gd.uid`
- `scripts/ui/MainMenu.gd`
- `scripts/ui/MainMenu.gd.uid`
- `scripts/ui/MatchResultScreen.gd`
- `scripts/ui/MatchResultScreen.gd.uid`
- `scripts/ui/PauseOverlay.gd`
- `scripts/ui/PauseOverlay.gd.uid`
- `scripts/ui/SettingsScreen.gd`
- `scripts/ui/SettingsScreen.gd.uid`
- `scripts/ui/SplashScreen.gd`
- `scripts/ui/SplashScreen.gd.uid`
- `scripts/ui/VSLoadingScreen.gd`
- `scripts/ui/VSLoadingScreen.gd.uid`
- `setup.bat`
- `setup.ps1`
- `shaders/arena_band_fill.gdshader`
- `shaders/arena_band_fill.gdshader.uid`
- `shaders/main_menu_left_fade.gdshader`
- `shaders/main_menu_left_fade.gdshader.uid`
- `tests/battle_test_suite.gd`
- `tests/battle_test_suite.gd.uid`
- `tests/BattleTestSuite.tscn`
- `tests/inspect_nobodywho.gd`
- `tests/inspect_nobodywho.gd.uid`
- `tests/live_window_verify.gd`
- `tests/live_window_verify.gd.uid`
- `tests/LiveWindowVerify.tscn`
- `tests/PersistenceRestartProbe.gd`
- `tests/PersistenceRestartProbe.gd.uid`
- `tests/PersistenceRestartProbe.tscn`
- `tests/test_ai_prompt.gd`
- `tests/test_ai_prompt.gd.uid`
- `tools/build_agrabah_resources.gd`
- `tools/build_agrabah_resources.gd.uid`
- `tools/generate_fighting_assets.py`

### Appendix B — Retained runtime media paths (119 files)

- `assets/arenas/agrabah_marketplace/background.png`
- `assets/arenas/agrabah_marketplace/background_full.png`
- `assets/arenas/agrabah_marketplace/background_screen.png`
- `assets/arenas/agrabah_marketplace/crate.png`
- `assets/arenas/agrabah_marketplace/floor.png`
- `assets/arenas/agrabah_marketplace/platform.png`
- `assets/arenas/agrabah_marketplace/preview.png`
- `assets/arenas/agrabah_marketplace/preview_filled.png`
- `assets/arenas/arabian_desert/background.png`
- `assets/arenas/arabian_desert/background_full.png`
- `assets/arenas/arabian_desert/background_screen.png`
- `assets/arenas/arabian_desert/floor.png`
- `assets/arenas/arabian_desert/platform.png`
- `assets/arenas/arabian_desert/preview.png`
- `assets/arenas/cave_of_wonders/background.png`
- `assets/arenas/cave_of_wonders/background_full.png`
- `assets/arenas/cave_of_wonders/background_screen.png`
- `assets/arenas/cave_of_wonders/floor.png`
- `assets/arenas/cave_of_wonders/lava.png`
- `assets/arenas/cave_of_wonders/platform.png`
- `assets/arenas/cave_of_wonders/preview.png`
- `assets/arenas/cave_of_wonders/preview_filled.png`
- `assets/arenas/royal_palace/background.png`
- `assets/arenas/royal_palace/floor.png`
- `assets/arenas/royal_palace/platform.png`
- `assets/arenas/royal_palace/preview.png`
- `assets/audio/music/bgm_cave.wav`
- `assets/audio/music/bgm_desert.wav`
- `assets/audio/music/bgm_marketplace.wav`
- `assets/audio/music/bgm_menu.wav`
- `assets/audio/music/bgm_palace.wav`
- `assets/audio/sfx/sfx_block.wav`
- `assets/audio/sfx/sfx_click.wav`
- `assets/audio/sfx/sfx_countdown.wav`
- `assets/audio/sfx/sfx_dash.wav`
- `assets/audio/sfx/sfx_draw.wav`
- `assets/audio/sfx/sfx_fight.wav`
- `assets/audio/sfx/sfx_heavy_attack.wav`
- `assets/audio/sfx/sfx_hit.wav`
- `assets/audio/sfx/sfx_hover.wav`
- `assets/audio/sfx/sfx_jump.wav`
- `assets/audio/sfx/sfx_land.wav`
- `assets/audio/sfx/sfx_light_attack.wav`
- `assets/audio/sfx/sfx_match_win.wav`
- `assets/audio/sfx/sfx_round_win.wav`
- `assets/audio/sfx/sfx_special_cosmic.wav`
- `assets/audio/sfx/sfx_special_royal.wav`
- `assets/audio/sfx/sfx_special_shadow.wav`
- `assets/audio/sfx/sfx_special_wind.wav`
- `assets/characters/aladdin/attack/attack_01.png`
- `assets/characters/aladdin/attack/attack_02.png`
- `assets/characters/aladdin/attack/attack_03.png`
- `assets/characters/aladdin/block/block_01.png`
- `assets/characters/aladdin/idle/idle_01.png`
- `assets/characters/aladdin/jump/jump_01.png`
- `assets/characters/aladdin/knockout/fallen_01.png`
- `assets/characters/aladdin/sprite_sheet.png`
- `assets/characters/aladdin/walk/walk_01.png`
- `assets/characters/aladdin/walk/walk_02.png`
- `assets/characters/aladdin/walk/walk_03.png`
- `assets/characters/aladdin/walk/walk_04.png`
- `assets/characters/genie/attack/attack_01.png`
- `assets/characters/genie/attack/attack_02.png`
- `assets/characters/genie/attack/attack_03.png`
- `assets/characters/genie/block/block_01.png`
- `assets/characters/genie/genie_sheet.png`
- `assets/characters/genie/idle/idle_01.png`
- `assets/characters/genie/jump/jump_01.png`
- `assets/characters/genie/knockout/fallen_01.png`
- `assets/characters/genie/sprite_sheet.png`
- `assets/characters/genie/walk/walk_01.png`
- `assets/characters/genie/walk/walk_02.png`
- `assets/characters/genie/walk/walk_03.png`
- `assets/characters/genie/walk/walk_04.png`
- `assets/characters/jafar/attack/attack_01.png`
- `assets/characters/jafar/attack/attack_02.png`
- `assets/characters/jafar/attack/attack_03.png`
- `assets/characters/jafar/block/block_01.png`
- `assets/characters/jafar/idle/idle_01.png`
- `assets/characters/jafar/jump/jump_01.png`
- `assets/characters/jafar/knockout/fallen_01.png`
- `assets/characters/jafar/sprite_sheet.png`
- `assets/characters/jafar/walk/walk_01.png`
- `assets/characters/jafar/walk/walk_02.png`
- `assets/characters/jafar/walk/walk_03.png`
- `assets/characters/jafar/walk/walk_04.png`
- `assets/characters/jasmine/attack/attack_01.png`
- `assets/characters/jasmine/attack/attack_02.png`
- `assets/characters/jasmine/attack/attack_03.png`
- `assets/characters/jasmine/block/block_01.png`
- `assets/characters/jasmine/idle/idle_01.png`
- `assets/characters/jasmine/jump/jump_01.png`
- `assets/characters/jasmine/knockout/fallen_01.png`
- `assets/characters/jasmine/sprite_sheet.png`
- `assets/characters/jasmine/walk/walk_01.png`
- `assets/characters/jasmine/walk/walk_02.png`
- `assets/characters/jasmine/walk/walk_03.png`
- `assets/characters/jasmine/walk/walk_04.png`
- `assets/effects/hit_sparks.png`
- `assets/effects/projectiles.png`
- `assets/environment/lantern.png`
- `assets/fonts/Cairo-Regular.ttf`
- `assets/tilesets/agrabah_tileset.png`
- `assets/ui/backgrounds/stage.png`
- `assets/ui/buttons/button_hover.png`
- `assets/ui/buttons/button_normal.png`
- `assets/ui/buttons/button_pressed.png`
- `assets/ui/health_bars/health_fill.png`
- `assets/ui/health_bars/health_frame.png`
- `assets/ui/icons/pause.svg`
- `assets/ui/icons/settings_gear.svg`
- `assets/ui/lives/lamp.png`
- `assets/ui/lives/lamp_empty.png`
- `assets/ui/logos/game_icon.svg`
- `assets/ui/logos/game_logo.png`
- `assets/ui/logos/logo_banner.png`
- `assets/ui/logos/red_ribbon.png`
- `assets/ui/logos/title_divider.png`
- `assets/ui/timer/timer_frame.png`
