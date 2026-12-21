# Asset Credits & Attributions — Aladdin: Battle of Agrabah

## Project-owned assets

- The legacy Genie sprite sheet at `assets/characters/genie/genie_sheet.png` is retained for the Genie Assistant screen.
- The 32×32 TileSet atlas image is `assets/tilesets/agrabah_tileset.png`; the reusable TileSet resource is `resources/tilesets/agrabah_tileset.tres`.
- VFX and the selection banner are in `assets/effects/` and `assets/ui/logos/logo_banner.png`.
- Game audio is in `assets/audio/music/` and `assets/audio/sfx/` (22050 Hz, 16-bit WAV).
- Main menu, HUD, arena, character, and environment artwork is organized under `assets/`. Package source notes are preserved in `docs/asset_source_notes/`.

The source packages did not include creator or license records for the final illustrated character, arena, and UI artwork. Confirm those details from the team's original asset sources before external distribution; no third-party attribution has been inferred here.

## Third-party software, fonts, and models

- **Godot Engine 4.7.2 Standard** — MIT License (https://godotengine.org)
- **NobodyWho GDExtension v13.0.0** — EUPL-1.2 (see `addons/nobodywho/LICENSE`) (https://github.com/nobodywho-ooo/nobodywho)
- **Qwen2.5-1.5B-Instruct GGUF (Q4_K_M)** — Apache-2.0 License (https://huggingface.co/Qwen/Qwen2.5-1.5B-Instruct-GGUF)
- **Skranji Bold** (`assets/fonts/Skranji-Bold.ttf`) — SIL Open Font License via Google Fonts (https://github.com/google/fonts/tree/main/ofl/skranji)

## Optional local voice service dependencies (`backend/`, installed locally, not shipped in Git)

- **FastAPI**, **Pydantic**, **Uvicorn**, **NumPy** — MIT / MIT / BSD-3-Clause / BSD-3-Clause
- Tests: **pytest** (MIT), **httpx** (BSD-3-Clause)
- **faster-whisper** / **CTranslate2** — MIT; Whisper `small` weights (Systran/faster-whisper-small) — MIT
- **faster-whisper** — MIT, with the Whisper `small` model (OpenAI Whisper weights, MIT) downloaded on first use
