# Aladdin: Battle of Agrabah v1.0.1

**Built-in voice support, set up automatically.** Download, extract, double-click the game: that is
all. Speak directly to the Genie or type your questions. Voice recognition is prepared
automatically on your first launch.

## What's new

- **Automatic voice recognition on Windows and macOS.** The game now ships its own self-contained,
  offline speech service and starts, checks and stops it by itself. No Python, no terminal, no
  launcher script, no extra software. (`Play_With_Voice.bat` and `Start with Voice.command` are gone.)
- **Automatic AI setup.** On the first launch the speech recognition model (486 MB) and then the
  Genie AI model (1.12 GB) download in the background, one after the other, with progress shown
  on the Genie screen. Downloads resume after interruptions, retry by themselves and are verified
  with SHA-256 checksums. You can play while they download.
- **Offline after setup.** Play, chat and use voice recognition locally after the initial downloads.
  Nothing you say or type leaves your computer.
- **Clear voice status** on the Genie screen: *Preparing voice recognition...*, *Downloading voice
  model...*, *Voice ready.*, *Microphone permission required.*, and a **RETRY VOICE SETUP** button.
- The microphone only turns on after you press **MIC**, and the operating system's microphone
  permission is respected (macOS asks once; choose *Allow*).
- macOS: native voice runtimes for both Apple silicon and Intel inside the Universal app.

Gameplay, Player VS AI, local and same-PC online multiplayer, the Genie's local AI (Qwen via
NobodyWho), Arabic and English, read-aloud and the Offline FAQ work as in v1.0.0.

## Downloads

<!-- release-assets:start -->
| File | Download size | SHA-256 |
|---|---|---|
| `Aladdin_Battle_of_Agrabah_Windows_x64.zip` | 204,068,392 bytes (204 MB) | `50efa8e1fbba5b5b8f52149e8b4f9fca478d722b8e0fa1533b3ddb4ec0152a2c` |
| `Aladdin_Battle_of_Agrabah_macOS.zip` | 296,831,702 bytes (297 MB) | `1ee9f5d8349afaff9f2bb55280df7ebeab883cb56059fd1e448aea5e92346240` |
<!-- release-assets:end -->

The ZIP is the complete game. On first launch it additionally downloads, once and automatically:
486 MB (speech recognition model) and 1.12 GB (Genie AI model). Allow about 2.5 GB of free disk
space in total; 8 GB of RAM is recommended.

## Install

**Windows 10/11 (64-bit):** right-click the ZIP → *Extract All*, open the folder and run
`AladdinBattleOfAgrabah.exe`. If *Windows protected your PC* (SmartScreen) appears, choose
*More info* → *Run anyway* (the game is not code-signed).

**macOS 14 or later (Apple silicon or Intel):** double-click the ZIP, then open
`Aladdin Battle of Agrabah.app`. It is ad-hoc signed and not notarized, so macOS asks for
confirmation once: on macOS 15 and later open it, then *System Settings → Privacy & Security →
Open Anyway*; on macOS 14 and earlier Control-click the app → *Open*. When you first press MIC,
choose *Allow* for the microphone.

Microphone access can be changed later in Windows *Settings → Privacy & security → Microphone*
(including *Let desktop apps access your microphone*) or macOS *System Settings → Privacy &
Security → Microphone*.

## Known limitations

- The first launch needs internet for the model downloads; until they finish the Genie answers
  from its Offline FAQ and the MIC button stays unavailable. Typing always works.
- macOS 14 or later is now required (v1.0.0 ran on macOS 11+ / 10.13+): the bundled speech
  libraries need it.
- The Windows ZIP is about twice as large as v1.0.0 because it contains the speech runtime.
- Whisper sometimes misspells Arabic names; you can edit the text before sending.
- The builds are not code-signed or notarized (student project).
