# Local GGUF Models Directory

This directory stores the local quantized GGUF language model used by **NobodyWho** (`v13.0.0`) to power the in-game **Genie AI Assistant**.

> **Important Git Rule:** `.gguf` files are excluded via `.gitignore` and must **never** be committed to Git. Each team member downloads the model locally.

## Selected Default Model

- **Model Name:** `Qwen2.5-1.5B-Instruct` (`Q4_K_M`)
- **File Name:** `qwen2.5-1.5b-instruct-q4_k_m.gguf`
- **Source:** https://huggingface.co/Qwen/Qwen2.5-1.5B-Instruct-GGUF
- **Direct Download:** https://huggingface.co/Qwen/Qwen2.5-1.5B-Instruct-GGUF/resolve/main/qwen2.5-1.5b-instruct-q4_k_m.gguf
- **License:** Apache-2.0
- **Size:** ~1.04 GB (`1,117,320,736` bytes)
- **Languages:** English and Arabic (plus 25+ other languages)
- **Hardware Requirements:** ~2.5 GB free RAM (or Vulkan GPU VRAM), 4-core CPU or Vulkan GPU.

## Quick Setup (PowerShell)

```powershell
curl.exe -L -o models/qwen2.5-1.5b-instruct-q4_k_m.gguf "https://huggingface.co/Qwen/Qwen2.5-1.5B-Instruct-GGUF/resolve/main/qwen2.5-1.5b-instruct-q4_k_m.gguf"
```

## Model Path Resolution Order (Configurable)

`AIService.gd` checks paths in this order (without hardcoding machine-specific absolute paths):
1. User-configured path saved in `user://settings.cfg` (`[ai] model_path`)
2. `models/` folder next to the exported executable (e.g., `exports/windows/models/qwen2.5-1.5b-instruct-q4_k_m.gguf`)
3. `res://models/qwen2.5-1.5b-instruct-q4_k_m.gguf` (inside the Godot project)
4. `user://models/qwen2.5-1.5b-instruct-q4_k_m.gguf`
5. Any `.gguf` file found inside those `models/` directories as fallback.
