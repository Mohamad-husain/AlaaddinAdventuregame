## Aladdin: Battle of Agrabah v1.0.0

A 2D 1v1 arcade fighting game set in Agrabah, built with Godot 4.7.2. It includes four fighters, four arenas, Player VS AI (Easy, Medium and Hard), local multiplayer, two-window Play Online, and a Genie AI assistant that runs on your own computer.

Website: https://mohamad-husain.github.io/AlaaddinAdventuregame/

### Downloads

| File | Platform | Size | SHA-256 |
|---|---|---|---|
| `Aladdin_Battle_of_Agrabah_Windows_x64.zip` | Windows 10/11, x86_64 | 102.6 MB (102,627,856 bytes) | `bd2cee8b3f233971df4178b328d82ec43aae551d3c499501cf1b867f881893c9` |
| `Aladdin_Battle_of_Agrabah_macOS.zip` | macOS, Universal (Apple Silicon + Intel) | 153.0 MB (153,005,290 bytes) | `c3af01a15fe51806c09e3b3ffb256a96593ca408114cf4c56ffe0914ad031e54` |

`SHA256SUMS.txt` lists the same checksums.

### Getting started

- **Windows:** extract the ZIP and double-click `AladdinBattleOfAgrabah.exe`. If SmartScreen appears, click *More info → Run anyway*, because the game is not code-signed. For optional voice input (needs Python 3.9–3.13), use `Play_With_Voice.bat`.
- **macOS:** extract the ZIP with Finder and open `Aladdin Battle of Agrabah.app`. The app is ad-hoc signed but **not notarized**. On macOS 15 or later, allow it under *System Settings → Privacy & Security → Open Anyway*; on macOS 14 or earlier, Control-click the app and choose *Open*. For optional voice input, use `Start with Voice.command`.
- **Genie local AI:** on first launch the game downloads the Qwen2.5-1.5B-Instruct model (about 1.12 GB) once, checks its SHA-256, and stores it in your user folder. Until the download finishes, the Genie answers from its offline FAQ. After that it works fully offline, with no account, cloud service or API key.

### Known limitations

- **The macOS build has not been tested on a real Mac.** It was exported on Windows with the official Godot macOS template, and its bundle, architectures, native libraries and signatures were inspected there.
- Play Online connects two game windows **on the same computer**. There is no internet matchmaking.
- Voice input requires a local Python 3.9–3.13 installation. Read-aloud uses the voices installed on the system.
- The local 1.5B model can still phrase answers imperfectly, especially in Arabic. Its answers are checked against verified game data, and match rules, controls and the fighter and arena lists are always answered from that data.
