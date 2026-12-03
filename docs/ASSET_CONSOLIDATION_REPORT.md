# Phase 4 — Asset Cleanup and Consolidation Report

## Scope and outcome

The runtime image, audio, font, arena, UI, and tile assets were consolidated under one `assets/` root. Existing gameplay and team integration code was retained. This report covers the Phase 4 asset work; unrelated earlier tracked changes were not reset, staged, committed, or sent to a remote repository.

| Measure | Before | After | Change |
| --- | ---: | ---: | ---: |
| Runtime media files | 186 | 119 | −67 |
| Runtime media bytes | 41,427,555 | 30,965,226 | −10,462,329 (~25.3%) |
| PNGs | 159 | 92 | −67 |
| WAVs | 23 | 23 | 0 |
| SVGs | 3 | 3 | 0 |
| TTFs | 1 | 1 | 0 |
| Exact duplicate media groups | 36 duplicate PNG pairs before | 0 after | collapsed |

The before values are the Phase 4 pre-edit inventory recorded before migration. All 23 WAVs were uniquely hashed. The post-migration runtime media inventory has no duplicate SHA-256 hashes. The current `assets/` root also contains 119 import sidecars (103,844 bytes), four arena JSON layouts (2,488 bytes), and the shared TileSet resource (9,344 bytes). Import sidecars are not counted as runtime media.

## Validation and status

- **PASS** — Godot 4.7.2 Standard headless editor import; exit code 0, no error/warning matches.
- **PASS** — `res://tests/BattleTestSuite.tscn`; 312 checks, 0 failures.
- **PASS** — headless `res://tests/LiveWindowVerify.tscn`: both players move simultaneously, P1 jumps, P2 uses a special, pause freezes the timer, and marketplace/palace/cave/desert arenas initialize.
- **PASS** — project main-scene headless startup; exit code 0.
- **PASS** — all 119 `.import` source paths resolve; stale scans find no old package roots or legacy asset paths in runtime source/resource/config references.
- **PASS** — no duplicate hashes among current runtime media.
- **NOT TESTED** — GUI-rendered visual layout at multiple resolutions; the live verification ran headless (window size was 0×0). Contact sheets were reviewed for the current art before migration, but that does not validate in-game composition.
- **NOT TESTED** — actual audio listening/playback quality; WAV metadata and references were checked.
- **NOT TESTED** — Windows export build. The project preset was preserved; an export build was not run.

The test suite initially found a score-label regression caused by an incorrectly encoded dash during reference rewriting. The score text was restored to an em dash and the suite then passed all 312 checks. Asset-credit path text was repaired at the same time.

## Migration map

- Final Aladdin and Jafar illustrated frames/sheets moved from `Aladdin_Improved_Assets/characters/` to `assets/characters/{aladdin,jafar}/`; Genie and Jasmine final art moved from `ui/Genie_Jasmine_Godot_Assets/characters/` to `assets/characters/{genie,jasmine}/`. Animation frames are grouped by `idle`, `walk`, `attack`, `jump`, `block`, and `knockout`.
- Legacy `assets/characters/genie/genie_sheet.png` was retained for `scripts/ai/GenieAssistant.gd`; new illustrated Genie art is kept separately in the same character directory.
- Arena package art and dynamic layout data now live under `assets/arenas/{agrabah_marketplace,royal_palace,cave_of_wonders,arabian_desert}/`.
- Audio is divided into `assets/audio/music/` and `assets/audio/sfx/`.
- UI art is divided among `assets/ui/backgrounds/`, `buttons/`, `health_bars/`, `icons/`, `lives/`, `logos/`, and `timer/`.
- The stage background and lantern moved to `assets/ui/backgrounds/` and `assets/environment/`; VFX, font, and TileSet atlas image remain in `assets/effects/`, `assets/fonts/`, and `assets/tilesets/`. The reusable TileSet resource was organized under `resources/tilesets/` in Phase 5.
- All relevant `.import` sidecars moved with their media. Project references in scripts, scenes, resources, the project icon, and resource metadata were updated. Dynamic arena, character-frame, and audio lookups were verified by runtime tests and path scans.
- Package source notes were retained under `docs/asset_source_notes/`; attribution records were not deleted.

## Removed asset classes

- 36 groups of byte-identical PNG copies were detected before consolidation; redundant copies were removed.
- Superseded pixel-art arena layer images and previews were removed after their four arena scene references were removed. The current illustrated arena package remains.
- Superseded pixel character sheets and portraits were removed after checking current `CharacterData` resources and preserving the legacy Genie Assistant sheet.
- Unused mobile control icon sheets, curtain art, and an unreferenced UUID-named alternate palace image were removed.
- The old `Aladdin_Improved_Assets/`, `backgrounds/`, `characters/`, `environment/`, and `ui/` asset roots were removed after their retained assets were migrated. Their empty directories do not remain.

The removals above concern art copies or obsolete/unreferenced art. No Role 3 networking or Role 4 AI-service implementation was intentionally removed. `AIService.gd`, NobodyWho integration files, the legacy Genie Assistant artwork, and team setup documentation remain in place.

## Current asset tree

```text
assets/
  arenas/{agrabah_marketplace,arabian_desert,cave_of_wonders,royal_palace}/
  audio/{music,sfx}/
  characters/{aladdin,genie,jafar,jasmine}/{attack,block,idle,jump,knockout,walk}/
  effects/
  environment/
  fonts/
  tilesets/
  ui/{backgrounds,buttons,health_bars,icons,lives,logos,timer}/
```

## Remaining risks and follow-up

- **Attribution risk:** the final illustrated character, arena, and UI package did not include creator/license records. The preserved source notes help identify the source packages, but final artwork provenance still needs confirmation before external distribution. See `docs/ASSET_CREDITS.md`.
- **Visual verification:** run the project in a GUI build and inspect menu, character selection, HUD, pause, result, and four arenas at 1280×720 and at expanded aspect ratios.
- **Audio verification:** audition each music track and SFX in-game after the move.
- **Export verification:** run a Windows Desktop export with the installed export template and confirm ignored model/native plugin dependencies are supplied per setup instructions.
- **Uncertainty:** the UUID-named alternate background had no source reference and was removed as unused; restore it from the external Phase 4 backup only if the team identifies a required use.

## Current runtime media inventory

Dimensions are pixel dimensions for PNGs and vector viewBox for SVGs. Audio/font rows use `—`. The purpose and reference notes are based on the asset directory and the validated dynamic lookup owners listed above.

| Path | Dimensions | Bytes | Purpose / reference area |
| --- | --- | ---: | --- |
| `assets/arenas/agrabah_marketplace/background.png` | 1280×720 | 524985 | Arena backgrounds, floors, platforms, hazards, and selection previews |
| `assets/arenas/agrabah_marketplace/background_full.png` | 1280×720 | 1969309 | Arena backgrounds, floors, platforms, hazards, and selection previews |
| `assets/arenas/agrabah_marketplace/background_screen.png` | 1280×720 | 2198193 | Arena backgrounds, floors, platforms, hazards, and selection previews |
| `assets/arenas/agrabah_marketplace/crate.png` | 76×76 | 774 | Arena backgrounds, floors, platforms, hazards, and selection previews |
| `assets/arenas/agrabah_marketplace/floor.png` | 1280×120 | 13962 | Arena backgrounds, floors, platforms, hazards, and selection previews |
| `assets/arenas/agrabah_marketplace/platform.png` | 270×24 | 763 | Arena backgrounds, floors, platforms, hazards, and selection previews |
| `assets/arenas/agrabah_marketplace/preview.png` | 640×360 | 207151 | Arena backgrounds, floors, platforms, hazards, and selection previews |
| `assets/arenas/agrabah_marketplace/preview_filled.png` | 640×360 | 634002 | Arena backgrounds, floors, platforms, hazards, and selection previews |
| `assets/arenas/arabian_desert/background.png` | 1280×720 | 334173 | Arena backgrounds, floors, platforms, hazards, and selection previews |
| `assets/arenas/arabian_desert/background_full.png` | 1280×720 | 1314091 | Arena backgrounds, floors, platforms, hazards, and selection previews |
| `assets/arenas/arabian_desert/background_screen.png` | 1280×720 | 1610214 | Arena backgrounds, floors, platforms, hazards, and selection previews |
| `assets/arenas/arabian_desert/floor.png` | 1280×120 | 13865 | Arena backgrounds, floors, platforms, hazards, and selection previews |
| `assets/arenas/arabian_desert/platform.png` | 270×24 | 782 | Arena backgrounds, floors, platforms, hazards, and selection previews |
| `assets/arenas/arabian_desert/preview.png` | 640×360 | 126875 | Arena backgrounds, floors, platforms, hazards, and selection previews |
| `assets/arenas/cave_of_wonders/background.png` | 1280×720 | 426717 | Arena backgrounds, floors, platforms, hazards, and selection previews |
| `assets/arenas/cave_of_wonders/background_full.png` | 1280×720 | 2054761 | Arena backgrounds, floors, platforms, hazards, and selection previews |
| `assets/arenas/cave_of_wonders/background_screen.png` | 1280×720 | 2313273 | Arena backgrounds, floors, platforms, hazards, and selection previews |
| `assets/arenas/cave_of_wonders/floor.png` | 1280×120 | 13762 | Arena backgrounds, floors, platforms, hazards, and selection previews |
| `assets/arenas/cave_of_wonders/lava.png` | 260×100 | 1633 | Arena backgrounds, floors, platforms, hazards, and selection previews |
| `assets/arenas/cave_of_wonders/platform.png` | 270×24 | 749 | Arena backgrounds, floors, platforms, hazards, and selection previews |
| `assets/arenas/cave_of_wonders/preview.png` | 640×360 | 163016 | Arena backgrounds, floors, platforms, hazards, and selection previews |
| `assets/arenas/cave_of_wonders/preview_filled.png` | 640×360 | 644775 | Arena backgrounds, floors, platforms, hazards, and selection previews |
| `assets/arenas/royal_palace/background.png` | 1280×720 | 1034449 | Arena backgrounds, floors, platforms, hazards, and selection previews |
| `assets/arenas/royal_palace/floor.png` | 1280×120 | 13639 | Arena backgrounds, floors, platforms, hazards, and selection previews |
| `assets/arenas/royal_palace/platform.png` | 270×24 | 758 | Arena backgrounds, floors, platforms, hazards, and selection previews |
| `assets/arenas/royal_palace/preview.png` | 640×360 | 289478 | Arena backgrounds, floors, platforms, hazards, and selection previews |
| `assets/audio/music/bgm_cave.wav` | — | 176428 | Background music; AudioManager map |
| `assets/audio/music/bgm_desert.wav` | — | 183500 | Background music; AudioManager map |
| `assets/audio/music/bgm_marketplace.wav` | — | 141164 | Background music; AudioManager map |
| `assets/audio/music/bgm_menu.wav` | — | 197612 | Background music; AudioManager map |
| `assets/audio/music/bgm_palace.wav` | — | 169388 | Background music; AudioManager map |
| `assets/audio/sfx/sfx_block.wav` | — | 5336 | Sound effects; AudioManager map |
| `assets/audio/sfx/sfx_click.wav` | — | 4012 | Sound effects; AudioManager map |
| `assets/audio/sfx/sfx_countdown.wav` | — | 7982 | Sound effects; AudioManager map |
| `assets/audio/sfx/sfx_dash.wav` | — | 6658 | Sound effects; AudioManager map |
| `assets/audio/sfx/sfx_draw.wav` | — | 15478 | Sound effects; AudioManager map |
| `assets/audio/sfx/sfx_fight.wav` | — | 13274 | Sound effects; AudioManager map |
| `assets/audio/sfx/sfx_heavy_attack.wav` | — | 9746 | Sound effects; AudioManager map |
| `assets/audio/sfx/sfx_hit.wav` | — | 7100 | Sound effects; AudioManager map |
| `assets/audio/sfx/sfx_hover.wav` | — | 2248 | Sound effects; AudioManager map |
| `assets/audio/sfx/sfx_jump.wav` | — | 7100 | Sound effects; AudioManager map |
| `assets/audio/sfx/sfx_land.wav` | — | 4454 | Sound effects; AudioManager map |
| `assets/audio/sfx/sfx_light_attack.wav` | — | 4894 | Sound effects; AudioManager map |
| `assets/audio/sfx/sfx_match_win.wav` | — | 24298 | Sound effects; AudioManager map |
| `assets/audio/sfx/sfx_round_win.wav` | — | 15920 | Sound effects; AudioManager map |
| `assets/audio/sfx/sfx_special_cosmic.wav` | — | 15478 | Sound effects; AudioManager map |
| `assets/audio/sfx/sfx_special_royal.wav` | — | 14156 | Sound effects; AudioManager map |
| `assets/audio/sfx/sfx_special_shadow.wav` | — | 15478 | Sound effects; AudioManager map |
| `assets/audio/sfx/sfx_special_wind.wav` | — | 14156 | Sound effects; AudioManager map |
| `assets/characters/aladdin/attack/attack_01.png` | 512×512 | 119366 | Illustrated fighter frames/sheets; loaded by character data and CharacterVisuals |
| `assets/characters/aladdin/attack/attack_02.png` | 512×512 | 159147 | Illustrated fighter frames/sheets; loaded by character data and CharacterVisuals |
| `assets/characters/aladdin/attack/attack_03.png` | 512×512 | 151994 | Illustrated fighter frames/sheets; loaded by character data and CharacterVisuals |
| `assets/characters/aladdin/block/block_01.png` | 512×512 | 141319 | Illustrated fighter frames/sheets; loaded by character data and CharacterVisuals |
| `assets/characters/aladdin/idle/idle_01.png` | 512×512 | 116832 | Illustrated fighter frames/sheets; loaded by character data and CharacterVisuals |
| `assets/characters/aladdin/jump/jump_01.png` | 512×512 | 145781 | Illustrated fighter frames/sheets; loaded by character data and CharacterVisuals |
| `assets/characters/aladdin/knockout/fallen_01.png` | 512×512 | 125120 | Illustrated fighter frames/sheets; loaded by character data and CharacterVisuals |
| `assets/characters/aladdin/sprite_sheet.png` | 2560×1024 | 1277722 | Illustrated fighter frames/sheets; loaded by character data and CharacterVisuals |
| `assets/characters/aladdin/walk/walk_01.png` | 512×512 | 113377 | Illustrated fighter frames/sheets; loaded by character data and CharacterVisuals |
| `assets/characters/aladdin/walk/walk_02.png` | 512×512 | 106642 | Illustrated fighter frames/sheets; loaded by character data and CharacterVisuals |
| `assets/characters/aladdin/walk/walk_03.png` | 512×512 | 115679 | Illustrated fighter frames/sheets; loaded by character data and CharacterVisuals |
| `assets/characters/aladdin/walk/walk_04.png` | 512×512 | 115486 | Illustrated fighter frames/sheets; loaded by character data and CharacterVisuals |
| `assets/characters/genie/attack/attack_01.png` | 512×512 | 125055 | Illustrated fighter frames/sheets; loaded by character data and CharacterVisuals |
| `assets/characters/genie/attack/attack_02.png` | 512×512 | 137063 | Illustrated fighter frames/sheets; loaded by character data and CharacterVisuals |
| `assets/characters/genie/attack/attack_03.png` | 512×512 | 131536 | Illustrated fighter frames/sheets; loaded by character data and CharacterVisuals |
| `assets/characters/genie/block/block_01.png` | 512×512 | 108868 | Illustrated fighter frames/sheets; loaded by character data and CharacterVisuals |
| `assets/characters/genie/genie_sheet.png` | 512×384 | 14361 | Illustrated fighter frames/sheets; loaded by character data and CharacterVisuals |
| `assets/characters/genie/idle/idle_01.png` | 512×512 | 125855 | Illustrated fighter frames/sheets; loaded by character data and CharacterVisuals |
| `assets/characters/genie/jump/jump_01.png` | 512×512 | 127988 | Illustrated fighter frames/sheets; loaded by character data and CharacterVisuals |
| `assets/characters/genie/knockout/fallen_01.png` | 512×512 | 204184 | Illustrated fighter frames/sheets; loaded by character data and CharacterVisuals |
| `assets/characters/genie/sprite_sheet.png` | 2560×1024 | 1225566 | Illustrated fighter frames/sheets; loaded by character data and CharacterVisuals |
| `assets/characters/genie/walk/walk_01.png` | 512×512 | 116970 | Illustrated fighter frames/sheets; loaded by character data and CharacterVisuals |
| `assets/characters/genie/walk/walk_02.png` | 512×512 | 120319 | Illustrated fighter frames/sheets; loaded by character data and CharacterVisuals |
| `assets/characters/genie/walk/walk_03.png` | 512×512 | 119733 | Illustrated fighter frames/sheets; loaded by character data and CharacterVisuals |
| `assets/characters/genie/walk/walk_04.png` | 512×512 | 122357 | Illustrated fighter frames/sheets; loaded by character data and CharacterVisuals |
| `assets/characters/jafar/attack/attack_01.png` | 512×512 | 108937 | Illustrated fighter frames/sheets; loaded by character data and CharacterVisuals |
| `assets/characters/jafar/attack/attack_02.png` | 512×512 | 116609 | Illustrated fighter frames/sheets; loaded by character data and CharacterVisuals |
| `assets/characters/jafar/attack/attack_03.png` | 512×512 | 122452 | Illustrated fighter frames/sheets; loaded by character data and CharacterVisuals |
| `assets/characters/jafar/block/block_01.png` | 512×512 | 95938 | Illustrated fighter frames/sheets; loaded by character data and CharacterVisuals |
| `assets/characters/jafar/idle/idle_01.png` | 512×512 | 227933 | Illustrated fighter frames/sheets; loaded by character data and CharacterVisuals |
| `assets/characters/jafar/jump/jump_01.png` | 512×512 | 94302 | Illustrated fighter frames/sheets; loaded by character data and CharacterVisuals |
| `assets/characters/jafar/knockout/fallen_01.png` | 512×512 | 174586 | Illustrated fighter frames/sheets; loaded by character data and CharacterVisuals |
| `assets/characters/jafar/sprite_sheet.png` | 2560×1024 | 1166483 | Illustrated fighter frames/sheets; loaded by character data and CharacterVisuals |
| `assets/characters/jafar/walk/walk_01.png` | 512×512 | 102556 | Illustrated fighter frames/sheets; loaded by character data and CharacterVisuals |
| `assets/characters/jafar/walk/walk_02.png` | 512×512 | 101941 | Illustrated fighter frames/sheets; loaded by character data and CharacterVisuals |
| `assets/characters/jafar/walk/walk_03.png` | 512×512 | 103194 | Illustrated fighter frames/sheets; loaded by character data and CharacterVisuals |
| `assets/characters/jafar/walk/walk_04.png` | 512×512 | 100753 | Illustrated fighter frames/sheets; loaded by character data and CharacterVisuals |
| `assets/characters/jasmine/attack/attack_01.png` | 512×512 | 139658 | Illustrated fighter frames/sheets; loaded by character data and CharacterVisuals |
| `assets/characters/jasmine/attack/attack_02.png` | 512×512 | 141295 | Illustrated fighter frames/sheets; loaded by character data and CharacterVisuals |
| `assets/characters/jasmine/attack/attack_03.png` | 512×512 | 155586 | Illustrated fighter frames/sheets; loaded by character data and CharacterVisuals |
| `assets/characters/jasmine/block/block_01.png` | 512×512 | 125206 | Illustrated fighter frames/sheets; loaded by character data and CharacterVisuals |
| `assets/characters/jasmine/idle/idle_01.png` | 512×512 | 122541 | Illustrated fighter frames/sheets; loaded by character data and CharacterVisuals |
| `assets/characters/jasmine/jump/jump_01.png` | 512×512 | 119731 | Illustrated fighter frames/sheets; loaded by character data and CharacterVisuals |
| `assets/characters/jasmine/knockout/fallen_01.png` | 512×512 | 176880 | Illustrated fighter frames/sheets; loaded by character data and CharacterVisuals |
| `assets/characters/jasmine/sprite_sheet.png` | 2560×1024 | 1267419 | Illustrated fighter frames/sheets; loaded by character data and CharacterVisuals |
| `assets/characters/jasmine/walk/walk_01.png` | 512×512 | 119014 | Illustrated fighter frames/sheets; loaded by character data and CharacterVisuals |
| `assets/characters/jasmine/walk/walk_02.png` | 512×512 | 115996 | Illustrated fighter frames/sheets; loaded by character data and CharacterVisuals |
| `assets/characters/jasmine/walk/walk_03.png` | 512×512 | 124294 | Illustrated fighter frames/sheets; loaded by character data and CharacterVisuals |
| `assets/characters/jasmine/walk/walk_04.png` | 512×512 | 115922 | Illustrated fighter frames/sheets; loaded by character data and CharacterVisuals |
| `assets/effects/hit_sparks.png` | 256×64 | 1207 | Combat VFX sprite sheets |
| `assets/effects/projectiles.png` | 256×128 | 2134 | Combat VFX sprite sheets |
| `assets/environment/lantern.png` | 133×278 | 43332 | Environment prop art |
| `assets/fonts/Cairo-Regular.ttf` | — | 599548 | UI font |
| `assets/tilesets/agrabah_tileset.png` | 256×192 | 2904 | Shared tile atlas |
| `assets/ui/backgrounds/stage.png` | 1920×1080 | 2089874 | Menu, HUD, selection, and result-screen artwork/icons |
| `assets/ui/buttons/button_hover.png` | 482×81 | 54332 | Menu, HUD, selection, and result-screen artwork/icons |
| `assets/ui/buttons/button_normal.png` | 482×81 | 59209 | Menu, HUD, selection, and result-screen artwork/icons |
| `assets/ui/buttons/button_pressed.png` | 482×81 | 52550 | Menu, HUD, selection, and result-screen artwork/icons |
| `assets/ui/health_bars/health_fill.png` | 306×53 | 18119 | Menu, HUD, selection, and result-screen artwork/icons |
| `assets/ui/health_bars/health_frame.png` | 361×137 | 44466 | Menu, HUD, selection, and result-screen artwork/icons |
| `assets/ui/icons/pause.svg` | vector viewBox 0 0 24 24 | 228 | Menu, HUD, selection, and result-screen artwork/icons |
| `assets/ui/icons/settings_gear.svg` | vector viewBox 0 0 24 24 | 442 | Menu, HUD, selection, and result-screen artwork/icons |
| `assets/ui/lives/lamp.png` | 271×149 | 41635 | Menu, HUD, selection, and result-screen artwork/icons |
| `assets/ui/lives/lamp_empty.png` | 271×149 | 30619 | Menu, HUD, selection, and result-screen artwork/icons |
| `assets/ui/logos/game_icon.svg` | — | 995 | Menu, HUD, selection, and result-screen artwork/icons |
| `assets/ui/logos/game_logo.png` | 579×233 | 217697 | Menu, HUD, selection, and result-screen artwork/icons |
| `assets/ui/logos/logo_banner.png` | 512×128 | 1312 | Menu, HUD, selection, and result-screen artwork/icons |
| `assets/ui/logos/red_ribbon.png` | 166×233 | 60596 | Menu, HUD, selection, and result-screen artwork/icons |
| `assets/ui/logos/title_divider.png` | 360×36 | 16524 | Menu, HUD, selection, and result-screen artwork/icons |
| `assets/ui/timer/timer_frame.png` | 256×222 | 57948 | Menu, HUD, selection, and result-screen artwork/icons |

## Reference owners and modified project files

Asset paths/configuration were updated or confirmed in the following project files:

- `project.godot` — application icon path.
- `autoload/AudioManager.gd` — music and SFX paths.
- `resources/arenas/{cave,desert,marketplace,palace}.tres` — arena previews.
- `resources/characters/{aladdin,genie,jafar,jasmine}.tres` — final illustrated sheets.
- `resources/characters/*_portrait_illustrated.tres` — illustrated portraits.
- `resources/themes/{agrabah_theme,character_select_theme,main_menu_theme}.tres` — fonts and parchment button textures.
- `scenes/arenas/Arena{Cave,Desert,Marketplace,Palace}.tscn` — removed obsolete pixel layers while retaining the arena nodes expected by `ArenaBase`.
- `scenes/menus/{ArenaSelect,CharacterSelect,MainMenu,SplashScreen}.tscn` — stage background path.
- `scenes/gameplay/BattleHUD.tscn`, `scenes/combat/{HitSpark,MagicProjectile}.tscn` — migrated texture dependencies.
- `scripts/characters/CharacterVisuals.gd` — illustrated frame loader.
- `scripts/gameplay/ArenaBase.gd`; `scripts/ui/{ArenaSelect,BattleHUD,MatchResultScreen,VSLoadingScreen}.gd` — arena and UI asset lookup paths.
- `scripts/ai/GenieAssistant.gd` continues to use the retained `assets/characters/genie/genie_sheet.png` legacy sheet.
- `tests/battle_test_suite.gd` and `tools/build_agrabah_resources.gd` — arena JSON and TileSet references.
- `docs/SETUP.md`, `docs/ASSET_CREDITS.md`, and `docs/asset_source_notes/*` — setup, attribution, and source-package notes.
- Relevant media `.import` sidecars moved alongside assets; all 119 source paths currently resolve.
- `scripts/ui/MatchResultScreen.gd` — restored the score separator to the intended em dash after regression testing.

`docs/ASSET_CONSOLIDATION_REPORT.md` is the Phase 4 report itself. No project code for networking, AI behavior, or gameplay features was added or removed as part of the consolidation.