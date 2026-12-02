# Aladdin: Battle of Agrabah (Phase 1)

An offline, polished 2D local arcade fighting game built in **Godot 4.7.2 Standard (GL Compatibility)** with **GDScript**, featuring Arabian fantasy aesthetics, four unique fighters, four `TileMapLayer`-powered arenas, and an on-device **Genie AI Assistant** powered by **NobodyWho** and a local quantized **GGUF** language model.

---

## Current Features (Phase 1)
- **Local 1 VS 1 Gameplay:** Two human players on the same computer sharing one screen with independent `p1_` and `p2_` keyboard controls (plus laptop no-numpad alternatives and optional gamepad support).
- **Complete Screen Flow:** Splash Screen → Main Menu → Character Selection (independent P1/P2 selection & confirmation) → Arena Selection → VS Loading Screen → Best-of-3 Battle (Round Countdown, 60s Timer, Pause Menu) → Match Result Screen (Rematch / Change Characters / Change Arena / Main Menu).
- **Four Playable Fighters (`CharacterData` resources + reusable `Fighter.tscn`):**
  - **Aladdin** — Fast scimitar fighter with *Wind Magic*, *Sand Dash*, and *Lamp Energy Burst*.
  - **Jafar** — Sorcerer with *Shadow Orb*, *Mystic Shield* (damage reduction aura), and *Sandstorm*.
  - **Genie** — Floating cosmic spirit with *Magical Energy Wave*, *Illusion* dash, and *Cosmic Burst*.
  - **Jasmine** — Agile royal fighter with *Wind Spin*, *Royal Magic*, and *Mirage Dash*.
  - Mirror matches supported with distinct P2 color variants and P1/P2 badges.
- **Four Fighting Arenas (`ArenaData` resources + `32×32` `TileMapLayer` / `TileSet` + Parallax):**
  - **Agrabah Marketplace**, **Royal Palace**, **Cave of Wonders**, and **Arabian Desert**.
- **Genie AI Assistant (100% Offline Local LLM):**
  - Integrated via **NobodyWho GDExtension v13.0.0** + **Qwen2.5-1.5B-Instruct (Q4_K_M GGUF)**.
  - Supports **English and Arabic** queries with streaming token output, suggested prompts, chat history, cancellation, and a clearly labeled **Offline FAQ Fallback** if no GGUF file is present.
- **Audio & Visual Polish:** Hijaz/Maqam background music per menu/arena, SFX on `Master`/`Music`/`SFX` buses, animated health/energy bars, hit sparks, floating combo popups, and optional camera screen shake.
- **Persistent Settings:** Saved via `ConfigFile` at `user://settings.cfg` (volumes, fullscreen, resolution, screen shake, rebindable keys).

---

## Engine, Renderer & Requirements
- **Godot Version:** `4.7.2.stable.official` (**Standard Edition**, NOT .NET)
- **Renderer:** `gl_compatibility` (Compatibility renderer)
- **Default Resolution:** `1280 × 720` (`canvas_items` stretch, `expand` aspect, `Nearest` texture filtering)
- **Target Frame Rate:** `60 FPS`

---

## Player Controls

| Action | Player 1 | Player 2 (Primary) | Player 2 (Laptop / No Numpad) |
| :--- | :--- | :--- | :--- |
| Move Left / Right | `A` / `D` | `Left` / `Right` Arrows | `Left` / `Right` Arrows |
| Jump / Crouch | `W` / `S` | `Up` / `Down` Arrows | `Up` / `Down` Arrows |
| Light Attack | `F` | `Numpad 1` | `J` |
| Heavy Attack | `G` | `Numpad 2` | `K` |
| Block | `H` | `Numpad 3` | `L` |
| Special Ability | `R` | `Numpad 0` | `U` |
| Dash | `Left Shift` | `Right Shift` | `/` or `O` |
| Confirm Selection | `Space` or `E` | `Enter` | `Enter` |

- **General:** `Escape` = Pause / Back, `Enter` = Confirm, `F11` = Toggle Fullscreen.
- **Gamepads:** Controller 0 mapped to P1, Controller 1 mapped to P2.

---

## Installation & Launch Instructions

### 1. Clone and install Godot

```powershell
git clone https://github.com/Mohamad-husain/AlaaddinAdventuregame.git
cd AlaaddinAdventuregame
```

Install **Godot 4.7.2 Standard** (not .NET). The setup script checks this exact version before installing dependencies.

### 2. Install project dependencies (Windows)

Double-click `setup.bat` in the project root. It installs the compatible NobodyWho v13.0.0 Windows native library and the game's Qwen GGUF model, verifies their integrity, and can be run again safely. PowerShell users can run:

```powershell
.\setup.ps1
```

The downloaded binaries and model stay in ignored paths. NobodyWho native libraries exceed GitHub's 100 MiB file limit, and the GGUF model is about 1.04 GiB, so neither belongs in Git. The extension descriptor, UID, GDScript integration, scenes, and project configuration remain tracked.

### 3. Open and run the game

After setup succeeds, open `project.godot` in Godot 4.7.2 Standard and press **F5** (main scene: `res://scenes/menus/SplashScreen.tscn`). Genie AI Assistant finds the model in `models/` automatically. See [docs/AI_SETUP.md](docs/AI_SETUP.md) for testing details.

For macOS/Linux, install Godot 4.7.2 Standard, then run the setup script with PowerShell 7:

```powershell
pwsh ./setup.ps1
```
The script installs the NobodyWho native library for the current desktop OS/architecture and downloads the pinned model. Both files remain excluded from Git.

### 4. Run a local Windows export
```powershell
& ".\exports\windows\AladdinBattleOfAgrabah.exe"
```
To enable live NobodyWho AI in the exported build, copy `models\qwen2.5-1.5b-instruct-q4_k_m.gguf` into `exports\windows\models\`.

---

## Testing Instructions
- **Automated Gameplay & Setup Suite (186 checks):**
  ```powershell
  & "C:\Users\lenovo\Downloads\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe" --headless --path . "res://tests/BattleTestSuite.tscn"
  ```
- **Live Windowed Combat & Input Verification:**
  ```powershell
  & "C:\Users\lenovo\Downloads\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe" --path . "res://tests/LiveWindowVerify.tscn"
  ```
- **Local NobodyWho AI Prompt Test (English + Arabic):**
  ```powershell
  & "C:\Users\lenovo\Downloads\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe" --headless --path . --script "res://tests/test_ai_prompt.gd"
  ```

---

## Project Architecture
- `autoload/` — `Constants.gd`, `Grid.gd`, `SettingsManager.gd`, `AudioManager.gd`, `AIService.gd`, `GameManager.gd`, `SceneManager.gd`
- `addons/nobodywho/` — NobodyWho GDExtension v13.0.0
- `assets/` — Procedural Arabian sprites, portraits, `32×32` tileset, arena parallax layers, VFX, audio, and Cairo font
- `resources/` — `CharacterData` (`.tres`), `ArenaData` (`.tres`), `agrabah_theme.tres`
- `scenes/` & `scripts/` — Modular fighters, input controllers (`FighterInputController` / `LocalPlayerController`), arenas (`ArenaBase`), combat (`MagicProjectile`, `HitSpark`), managers (`MatchManager`, `CharacterSelectionManager`, `ArenaSelectionManager`), menus, HUD, and `GenieAssistant`
- `docs/` — [SETUP.md](docs/SETUP.md), [AI_SETUP.md](docs/AI_SETUP.md), [TEAM_WORKFLOW.md](docs/TEAM_WORKFLOW.md), [TEST_REPORT.md](docs/TEST_REPORT.md), [ASSET_CREDITS.md](docs/ASSET_CREDITS.md)

---

## Known Limitations & Future Development Phases
- **Not Implemented in Phase 1 (Planned for Future Phases):**
  - **Online Multiplayer** (networking protocols, lobby, matchmaking, `NetworkPlayerController`).
  - **Player VS Bot** (`BotController` AI opponent).
  - **Voice / TTS Integration** for Genie (deferred beyond Phase 1).
- Character sprites and audio are original procedural assets designed for Phase 1; final studio art/voice recordings can replace files under `assets/` without code changes.
