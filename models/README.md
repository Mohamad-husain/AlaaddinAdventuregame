# Local model folder

The Genie's language model lives here when the game runs from the project:
`models/qwen2.5-1.5b-instruct-q4_k_m.gguf`. **It is never committed** (`.gitignore` ignores
everything in this folder except this README) and the export preset excludes it.

You normally do nothing: on first launch the game downloads the model itself, verifies it and
loads it (see [docs/AI_SETUP.md](../docs/AI_SETUP.md#automatic-model-download-in-the-game)).

| | |
|---|---|
| Model | Qwen2.5-1.5B-Instruct, `Q4_K_M` quantization, GGUF (Apache-2.0) |
| Source | https://huggingface.co/Qwen/Qwen2.5-1.5B-Instruct-GGUF (revision `a615a81362316d7b9f5a7a9c4313adfdf9b54588`) |
| Size | 1,117,320,736 bytes (1.12 GB) |
| SHA-256 | `6a1a2eb6d15622bf3c96857206351ba97e1af16c30d7a74ee38970e434e9407e` |
| Needs | ≈ 2.5 GB free RAM (or Vulkan GPU memory) |

Places the game looks, in order: the optional path in Settings (`custom_model_path`) →
`models/` next to an exported `.exe` → this folder (project only) → `user://models/`. Exported
builds download into `user://models/`.

To prepare an offline copy, run `setup.bat -DownloadModel` (or copy a verified file here). Files
named `*.part` are unfinished downloads the game resumes; `*.invalid-*` are files that failed
verification and can be deleted.
