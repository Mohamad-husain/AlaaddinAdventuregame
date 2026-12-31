
<div align="center">

# Aladdin: Battle of Agrabah

**A 2D arcade fighting game with a built-in, offline AI assistant.**

![Godot](https://img.shields.io/badge/Godot-4.7.2-478CBF?style=flat-square&logo=godotengine&logoColor=white)
![GDScript](https://img.shields.io/badge/Language-GDScript-355570?style=flat-square)
![Platforms](https://img.shields.io/badge/Platforms-Windows%20%7C%20macOS-555555?style=flat-square)
![AI](https://img.shields.io/badge/AI-Local%20%26%20Offline-16A34A?style=flat-square)

[**Download Game**](https://github.com/Mohamad-husain/AlaaddinAdventuregame/releases) · [**Game Website**](https://mohamad-husain.github.io/AlaaddinAdventuregame/) · [**Documentation**](#documentation)

</div>

---

## About

Enter Agrabah and battle across four unique arenas in fast-paced, one-on-one combat. Challenge powerful rivals, master special abilities, overcome environmental hazards and compete in best-of-three matches.

Play against a computer opponent or challenge a friend on the same PC. Need help? Ask the **Genie**, a built-in AI assistant that understands English and Arabic and runs locally on your device.

## Features

- **4 Fighters:** Aladdin, Jafar, Genie and Jasmine, each with unique abilities.
- **4 Arenas:** Agrabah Marketplace, Royal Palace, Cave of Wonders and Arabian Desert.
- **Combat System:** Light and heavy attacks, combos, blocking, dashing, projectiles and energy-based special abilities.
- **Intelligent Opponents:** Offline combat AI with three difficulty levels.
- **Multiplayer:** Shared keyboard, two gamepads or two game windows on the same computer.
- **Genie AI Assistant:** Bilingual chat, voice input, read-aloud and offline game guidance.
- **Customization:** Remappable controls, sound and display settings, rematches and saved progress.

## Game Modes

| Mode | Description |
| --- | --- |
| **Player VS AI** | Challenge a computer opponent on Easy, Medium or Hard. |
| **Local Multiplayer** | Fight a friend using one keyboard or two gamepads. |
| **Play Online** | Host or join a six-digit room from two game windows on the same PC. |

> Remote internet multiplayer is not currently supported.

## Download & Play

### Play the exported game

1. Visit [GitHub Releases](https://github.com/Mohamad-husain/AlaaddinAdventuregame/releases).
2. Download the Windows (x64) or macOS (Universal) version.
3. Extract the archive and launch the game according to the included instructions.

No Godot or Python installation, account or API key is required for releases v1.0.1 and later.

The voice and AI models download automatically during first-time setup. Once downloaded, they work offline.

### Run from source (Windows)

```bash
git clone https://github.com/Mohamad-husain/AlaaddinAdventuregame.git
cd AlaaddinAdventuregame
```

Double-click `Run_Game.bat` to prepare and launch the game.

For manual setup, see the [Setup Guide](docs/SETUP.md).

## Controls

| Action | Player 1 | Player 2 | Player 2 (Laptop) |
| --- | --- | --- | --- |
| Move | A / D | ← / → | ← / → |
| Jump / Crouch | W / S | ↑ / ↓ | ↑ / ↓ |
| Light Attack | F | Numpad 1 | J |
| Heavy Attack | G | Numpad 2 | K |
| Block | H | Numpad 3 | L |
| Special | R | Numpad 0 | U |
| Dash | Left Shift | Right Shift | / or O |

**Esc:** Pause / Back  
**F11:** Fullscreen

Controls can be customized in Settings.

## Genie AI Assistant

The Genie is an in-game companion that answers questions about fighters, controls, special abilities, arenas and match rules.

- English and Arabic support.
- Local AI powered by NobodyWho and Qwen2.5-1.5B.
- Voice recognition and text-to-speech.
- Verified game information and offline FAQ fallback.
- No cloud AI, account or API key.
- Automatic first-time model downloads.

The Genie assistant and the rule-based combat opponent are separate AI systems.

Learn more in the [AI Setup Guide](docs/AI_SETUP.md).

## Tech Stack

| Technology | Purpose |
| --- | --- |
| Godot 4.7.2 | Game engine |
| GDScript | Gameplay programming |
| NobodyWho & Qwen2.5 | Local language model |
| faster-whisper | Offline speech recognition |
| Python & FastAPI | Local voice service |
| PyInstaller | Native voice runtime |
| GitHub Actions | Release automation |

## Documentation

- [Setup Guide](docs/SETUP.md)
- [AI Setup](docs/AI_SETUP.md)
- [AI Integration](docs/ROLE4_AI_INTEGRATION.md)
- [Release Guide](docs/RELEASE.md)
- [Team Workflow](docs/TEAM_WORKFLOW.md)
- [Historical Reports](docs/history/)
- [Asset Credits](docs/ASSET_CREDITS.md)

## Team

Developed by **Group 5** as a university project.

| Role | Responsibility |
| --- | --- |
| Role 1 | UI/UX Design |
| Role 2 | Gameplay Programming & Integration |
| Role 3 | Multiplayer |
| Role 4 | AI Integration |

See [Asset Credits](docs/ASSET_CREDITS.md) for third-party dependencies and artwork licensing notes. Artwork provenance is not yet fully documented.

---

<div align="center">

**Enter Agrabah. Choose your rival. Master your abilities.**

[Download the Game](https://github.com/Mohamad-husain/AlaaddinAdventuregame/releases)

</div>
