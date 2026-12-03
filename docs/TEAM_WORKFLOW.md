# Team Collaboration & Git Workflow

## University Team Roles (Group 5)
1. **Role 1 — UI/UX Designer** (`feature/ui-ux`)
   - Screen flow (`SplashScreen`, `MainMenu`, `CharacterSelect`, `ArenaSelect`, `VSLoadingScreen`, `BattleHUD`, `PauseOverlay`, `MatchResultScreen`, `HowToPlayScreen`, `SettingsScreen`, `CreditsScreen`)
   - Theme (`resources/themes/agrabah_theme.tres`), TileSet design, character/arena cards, animations, audio & visual polish.
2. **Role 2 — GDScript Developer** (`feature/gdscript`)
   - Core fighting system (`Fighter.gd`, `MatchManager.gd`, `LocalPlayerController.gd`, `MagicProjectile.gd`, `HitSpark.gd`)
   - Autoloads (`Constants.gd`, `Grid.gd`, `SettingsManager.gd`, `GameManager.gd`, `SceneManager.gd`), `TileMapLayer` integration, `InputMap`, and Windows export.
3. **Role 3 — Multiplayer Engineer** (`feature/multiplayer`)
   - Reviews controller abstraction (`FighterInputController.gd`) so future `NetworkPlayerController` and `MultiplayerManager` plug in cleanly without rewriting `Fighter.gd`.
   - Validates two-instance side-by-side execution and documents Phase 2 networking boundaries.
4. **Role 4 — AI Integration Engineer** (`feature/ai-integration`)
   - NobodyWho GDExtension v13.0.0 installation, GGUF model selection (`Qwen2.5-1.5B-Instruct Q4_K_M`), `AIService.gd`, `GenieAssistant.tscn`, system prompt design, Arabic/English validation, and exported-build AI verification.

## Git Branching & Protection Rules
- **`master` branch:** Protected. Direct pushes disabled; merges require Pull Request + at least 1 peer code review.
- **Recommended feature branches:**
  - `feature/ui-ux`
  - `feature/gdscript`
  - `feature/multiplayer`
  - `feature/ai-integration`
- **Strict exclusions:** Never commit `.gguf` models, `.godot/` caches, or `exports/` builds.
- **Engine lock:** All team members must stay on **Godot 4.7.2 Standard**.
