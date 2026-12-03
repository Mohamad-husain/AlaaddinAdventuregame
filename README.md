# Aladdin: Battle of Agrabah

An offline 2D local arcade fighting game built with **Godot 4.7.2 Standard**, **GDScript**, and the **Compatibility renderer**. Players fight as characters from Agrabah across four arenas, using movement, jumps, attacks, blocks, dashes, and special abilities.

## Game overview

- **Local Multiplayer:** Two human players can fight on one computer with separate `p1_*` and `p2_*` input maps.
- **Single Player:** Not currently available. A combat AI opponent/controller has not been implemented. The Genie Assistant is a conversational helper and does not control a fighter.
- **Fighter roster:** Aladdin is permanently Player 1. The opponent can be Jafar, Genie, or Jasmine. Mirror matches are supported in Local Multiplayer.
- **Arenas:** Agrabah Marketplace, Royal Palace, Cave of Wonders, and Arabian Desert. Arenas include their own layouts and environmental elements; the Palace has elevated platforms, the Cave has a lava hazard, and the Desert has a moving platform and fall zone.
- **Match rules:** First fighter to win two rounds wins the match (Best of 3). A drawn round awards neither fighter a win; play continues into sudden-death/extra-round resolution, so a match can exceed three rounds when a draw occurs.
- **Screen flow:** Splash → Main Menu → Character Selection → Arena Selection → VS Loading → Battle → Match Result. Results offer Rematch, Change Rival, and Main Menu navigation.
- **Genie Assistant:** Optional NobodyWho integration can answer English and Arabic prompts when its native library and GGUF model are installed. Without the model, the assistant uses its labeled Offline FAQ Fallback. It is not a gameplay opponent.
- **Persistence:** Settings are saved with `ConfigFile` to `user://settings.cfg`. Completed-match/player summary data is saved as JSON using `FileAccess` under `user://`.

## Engine and shared project settings

- **Engine:** Godot `4.7.2.stable.official` Standard edition (not .NET/Mono).
- **Renderer:** Compatibility (`gl_compatibility`).
- **Design viewport:** `1280 × 720`, `canvas_items` stretch mode, `expand` aspect.
- **Frame/physics target:** 60 FPS and 60 physics ticks per second.
- **Filtering:** Linear default for illustrated artwork; intentional pixel art opts into nearest filtering.
- **Tile data:** Shared `32 × 32` TileSet resource at `resources/tilesets/agrabah_tileset.tres`, with its atlas image in `assets/tilesets/`. Grid-derived TileMapLayers provide arena data; fighter movement and combat use continuous 2D physics.

## Keyboard controls

| Action | Player 1 | Player 2 primary | Player 2 laptop alternative |
| --- | --- | --- | --- |
| Move left / right | `A` / `D` | Left / Right arrows | Left / Right arrows |
| Jump / crouch | `W` / `S` | Up / Down arrows | Up / Down arrows |
| Light attack | `F` | Numpad `1` | `J` |
| Heavy attack | `G` | Numpad `2` | `K` |
| Block | `H` | Numpad `3` | `L` |
| Special ability | `R` | Numpad `0` | `U` |
| Dash | Left Shift | Right Shift | `/` or `O` |
| Confirm selection | Space or `E` | Enter | Enter |

`Escape` pauses or goes back, `Enter` confirms, and `F11` toggles fullscreen. Gamepad mappings are also present for controller 0 (P1) and controller 1 (P2); keyboard remains the documented default.

## Installation and startup

1. Install **Godot 4.7.2 Standard** (not .NET/Mono).
2. Clone the project or download its source. To clone from PowerShell:

   ```powershell
   git clone https://github.com/Mohamad-husain/AlaaddinAdventuregame.git
   Set-Location .\AlaaddinAdventuregame
   ```

3. Open `project.godot` in Godot. From a terminal with Godot on `PATH`:

   ```powershell
   godot --editor --path .
   ```

4. Press **F5** to run the main scene (`scenes/menus/SplashScreen.tscn`). The project and local multiplayer game do not require the GGUF model.

### Optional Genie Assistant dependencies

The tracked project contains the NobodyWho extension descriptor/integration, while platform native libraries are installed locally. To install the pinned NobodyWho v13.0.0 native library and Qwen2.5-1.5B-Instruct Q4_K_M model on Windows, run `setup.bat` or `.\setup.ps1` from the project root. On macOS/Linux with PowerShell 7, run `pwsh ./setup.ps1`. The model is about 1.04 GiB; do not run setup if you only need the base game or FAQ fallback. Model weights and native binaries are excluded from Git. See [docs/AI_SETUP.md](docs/AI_SETUP.md) for model setup and troubleshooting.

## Automated checks

Run the gameplay/setup suite from the project root with Godot 4.7.2:

```powershell
godot --headless --path . res://tests/BattleTestSuite.tscn
```

The current verified baseline is **312 checks, 0 failures**. The suite covers project settings, autoloads, inputs, fighters/animations, TileSet/arena data, combat and match rules, persistence, UI scene instantiation, match results, and the AI fallback boundary.

For runtime input/physics and arena verification, run:

```powershell
godot --path . res://tests/LiveWindowVerify.tscn
```

For an optional local model inference test (requires the model and native library), use the Godot console executable for your installation:

```powershell
$GodotConsole = "C:\Path\To\Godot_v4.7.2-stable_win64_console.exe"
& $GodotConsole --headless --path . --script res://tests/test_ai_prompt.gd
```

See [docs/TEST_REPORT.md](docs/TEST_REPORT.md) and [docs/PROJECT_STRUCTURE_REPORT.md](docs/PROJECT_STRUCTURE_REPORT.md) for validation history and the final structure review.

## Team integration

Group 5 role boundaries and the shared branch/review workflow are documented in [docs/TEAM_WORKFLOW.md](docs/TEAM_WORKFLOW.md): Role 1 owns UI/UX; Role 2 owns GDScript gameplay and project integration; Role 3 owns multiplayer extensions; Role 4 owns NobodyWho/LLM integration. Preserve `FighterInputController` as the seam for future network controllers. Coordinate shared-file changes through reviewed integration rather than replacing another role's work. Do not commit model weights, `.godot/` cache, exports, or local native binaries.

## Project structure

```text
assets/                 Runtime art, audio, fonts, and media source
  arenas/               Four arena packages and JSON layouts
  audio/                music/ and sfx/
  characters/           Fighter art and Genie Assistant legacy sheet
  effects/ environment/ fonts/ tilesets/ ui/
autoload/               Registered shared services
addons/nobodywho/        Third-party plugin files and integration descriptors
models/                  Optional local GGUF weights (ignored by Git)
resources/               Reusable .tres configuration data
  arenas/ characters/ themes/ tilesets/
scenes/                  Godot scenes grouped by role
  ai/ arenas/ characters/ combat/ components/ gameplay/ menus/
scripts/                 GDScript sources, separate from scenes
  ai/ characters/ combat/ controllers/ gameplay/ managers/ ui/
shaders/                 Shared Godot shaders
tests/                   Automated gameplay, persistence, live, and AI checks
tools/                   Resource build helper
docs/                    Setup, team workflow, test, credit, and structure reports
project.godot            Engine settings, input map, main scene, autoloads
export_presets.cfg       Windows Desktop preset
default_bus_layout.tres  Shared audio buses
.gitignore               Generated files, models, exports, and local binaries
README.md                Project overview and contributor entry point
```text
assets/             Game-owned runtime art, audio, font, and tile atlas
  arenas/           Four arena packages and layout data
  audio/            music/ and sfx/
  characters/       Four fighters and the retained Genie Assistant legacy sheet
  effects/          Combat VFX
  environment/      Props
  fonts/            Cairo font
  tilesets/         Tile atlas source image
  ui/               backgrounds, buttons, HUD art, icons, logos
addons/nobodywho/   Third-party extension descriptors/integration files
autoload/           Shared services, constants, grid, managers
models/             Local optional GGUF weights (ignored by Git)
resources/          CharacterData, ArenaData, theme, and TileSet .tres resources
scenes/             Menus, fighters, arenas, gameplay, combat, AI, components
scripts/             UI, characters, gameplay, combat, controllers, managers, AI
shaders/             Shared Godot shaders
tests/              Automated gameplay, persistence, live, and AI checks
 tools/              TileSet/resource build helper
 docs/               Setup, team workflow, test, asset, and structure reports
project.godot        Engine settings, input map, main scene, autoloads
export_presets.cfg   Windows Desktop preset
```

## Known limitations

- No player-versus-bot combat controller or online/networked multiplayer is implemented. Local multiplayer is same-computer only.
- NobodyWho inference requires its locally installed platform library and GGUF model. The current working copy does not include the model; the FAQ fallback remains available. Do not interpret the assistant as combat AI.
- Voice/TTS is not implemented.
- The source/license records for the final illustrated character, arena, and UI artwork were not included with the supplied packages. See [docs/ASSET_CREDITS.md](docs/ASSET_CREDITS.md); confirm provenance before external distribution.
- A clean Windows export and a full GUI visual/audio review are not established by the current automated suite. See [docs/SETUP.md](docs/SETUP.md) and [docs/TEST_REPORT.md](docs/TEST_REPORT.md) for verification boundaries.