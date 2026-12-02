# Local AI Setup Guide (NobodyWho + GGUF)

## NobodyWho Plugin Details
- **Plugin:** NobodyWho Godot GDExtension
- **Installed Version:** `13.0.0` (`nobodywho-godot-v13.0.0`)
- **Source:** https://github.com/nobodywho-ooo/nobodywho/releases/tag/nobodywho-godot-v13.0.0
- **Minimum Godot Version:** `4.6` (tested and verified on **Godot 4.7.2 Standard**)
- **Installation Path:** `addons/nobodywho/` (`nobodywho.gdextension` + platform libraries)

### Reinstalling on a teammate's computer
From the project root on Windows, double-click `setup.bat`; from PowerShell 7 on macOS/Linux, run `./setup.ps1`. The root installer checks Godot 4.7.2 Standard, installs the host platform's v13.0.0 native library from the official NobodyWho GitHub release, verifies its official release digest when available, downloads the pinned model, and verifies the published SHA-256 and expected file size. It preserves the existing GDScript integration and extension descriptor. Restart Godot when installation finishes. If release metadata or archive layout changes, the script stops with an error instead of guessing.

### Exposed NobodyWho v13.0.0 Classes Used
- `NobodyWhoModel.create(path: String, config: Dictionary)` — loads `.gguf` weights asynchronously without blocking the main thread.
- `NobodyWhoChat.create(model, config: Dictionary)` — initializes conversation context with `system_prompt`, `n_ctx`, `n_threads`, `sampler`, and `context_shift`.
- `NobodyWhoChat.ask(prompt: String)` -> `NobodyWhoTokenStream` — streams tokens asynchronously via `stream.next_token()` and supports cancellation via `chat.stop_generation()` and reset via `chat.reset_history()`.

## Selected GGUF Model
- **Model Name:** `Qwen2.5-1.5B-Instruct`
- **Quantization:** `Q4_K_M`
- **Source Repository:** https://huggingface.co/Qwen/Qwen2.5-1.5B-Instruct-GGUF
- **Direct Download URL:** https://huggingface.co/Qwen/Qwen2.5-1.5B-Instruct-GGUF/resolve/main/qwen2.5-1.5b-instruct-q4_k_m.gguf
- **License:** Apache-2.0
- **File Size:** `1,117,320,736` bytes (~1.04 GB)
- **File Location:** `models/qwen2.5-1.5b-instruct-q4_k_m.gguf` (gitignored)

Each teammate downloads the model independently from the direct URL above. The working copy on the original development machine remains local; Git ignores `*.gguf`, so it is never part of repository commits. `AIService.resolve_model_path()` searches `res://models/` automatically. To choose another local path, use the Settings screen's AI model path setting; the value is saved in the local user settings file and should not be committed.

## Hardware Requirements
- **Minimum:** 4-core CPU, 8 GB RAM (CPU fallback works automatically if no Vulkan GPU is present)
- **Recommended:** Vulkan-capable GPU (e.g., NVIDIA RTX 3060 / AMD / Intel Arc) + 16 GB RAM for fast token streaming

## Model Configuration & Exported Builds
- Do **not** hardcode machine-specific paths. `AIService.resolve_model_path()` automatically checks:
  1. `user://settings.cfg` (`[ai] model_path`)
  2. `<exe_dir>/models/<model>.gguf` (for exported Windows builds!)
  3. `res://models/<model>.gguf` (for Godot editor / project runs)
  4. `user://models/<model>.gguf`
- **For Exported Windows Builds:** Copy the `models/` folder containing `qwen2.5-1.5b-instruct-q4_k_m.gguf` next to `exports/windows/AladdinBattleOfAgrabah.exe` (i.e., `exports/windows/models/qwen2.5-1.5b-instruct-q4_k_m.gguf`). The game runs fully without the model too, offering a clearly labeled **Offline FAQ Fallback** in the Genie AI Assistant screen.

## Prompt Testing & Troubleshooting
Run the automated inference test from the project root:
```powershell
& "C:\Users\lenovo\Downloads\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe" --headless --path . --script "res://tests/test_ai_prompt.gd"
```
Open the project in Godot 4.7.2 Standard, open the Genie AI Assistant, wait for model loading, and submit an English or Arabic question. Confirm that generated text appears and is not prefixed with `Offline FAQ Fallback`. The headless script can be used for inference checks when Godot is installed; do not treat earlier test-report entries as a current run.
- **Model not found:** Verify `.gguf` exists inside `models/` and filename matches or is the only `.gguf` in `models/`.
- **Slow first response:** The initial prompt prefills the system prompt KV cache; subsequent turns are much faster.
- **No GPU:** NobodyWho automatically falls back to CPU if Vulkan is unavailable.
