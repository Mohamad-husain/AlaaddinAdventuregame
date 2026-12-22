ALADDIN: BATTLE OF AGRABAH - Windows x64 (version {VERSION})
==============================================================

PLAY
  1. Extract the whole ZIP to a normal folder (for example Documents\Aladdin).
     Do not run the game from inside the ZIP viewer.
  2. Double-click  AladdinBattleOfAgrabah.exe
     If Windows SmartScreen says "Windows protected your PC", click
     "More info" -> "Run anyway". The game is not code-signed (student project).
  That is all: no Python, no extra installers, no terminal, no account and no API key.

WHAT HAPPENS ON THE FIRST LAUNCH (automatic, in the background)
  The game is playable straight away. Meanwhile it prepares the Genie by itself:
    1. Voice recognition: the built-in voice service starts (no window), then downloads the
       Whisper speech model once (about 486 MB) and checks every file's SHA-256.
       The Genie screen shows "Preparing voice recognition...", "Downloading voice model...",
       then "Voice ready."
    2. Genie AI: after that, the Genie's language model (Qwen2.5-1.5B-Instruct, about
       1.12 GB) downloads once and is checked the same way. Until it is ready the Genie
       answers from its built-in Offline FAQ.
  The two downloads run one after the other so they do not slow each other down. Both resume
  where they stopped if the game is closed or the connection drops, and retry by themselves.
  If voice setup fails (for example no internet), the Genie screen offers RETRY VOICE SETUP.
  After this one-time setup everything works offline: matches, the Genie chat and voice
  recognition all run on this PC. Nothing you say or type is sent anywhere.

  Files the game downloads are stored in your user folder, not next to the game:
      %APPDATA%\Godot\app_userdata\Aladdin- Battle of Agrabah\voice\models   (speech model)
      %APPDATA%\Godot\app_userdata\Aladdin- Battle of Agrabah\models         (Genie model)
  (Advanced: qwen2.5-1.5b-instruct-q4_k_m.gguf placed in a "models" folder next to the
  .exe is used instead of downloading it.)

VOICE INPUT AND MICROPHONE PERMISSION
  Open the Genie (main menu -> GENIE AI). When it says "Voice ready.", press MIC, speak in
  English or Arabic, and press MIC again. The words appear in the text box for you to check
  before you press SEND. The microphone is only opened after you press MIC.
  If the game says "Microphone permission required", open Windows Settings ->
  Privacy & security -> Microphone and turn on "Microphone access" and
  "Let desktop apps access your microphone", then press MIC again.
  "Read replies aloud" uses the voices installed in Windows.

REQUIREMENTS
  Windows 10 or 11, 64-bit (x86_64). OpenGL 3.3 capable graphics.
  Download: this ZIP (see the website for its size) plus about 1.6 GB of models on first
  launch (486 MB voice + 1.12 GB Genie). Free disk space: about 2.5 GB in total.
  8 GB RAM recommended for the Genie's local AI.

CONTROLS (Player 1)    A/D move, W jump, S crouch, F light, G heavy, H block, R special,
                       Left Shift dash, Space/E confirm, Esc pause, F11 fullscreen.
Player 2               Arrows, Numpad 1/2/3/0 (or J/K/L/U), Right Shift dash, Enter confirm.

PLAY ONLINE
  Start the game twice on the same PC. Window 1: Play -> Play Online -> Create Room.
  Window 2: Play -> Play Online, type the 6-digit code -> Join Room.
  (Both windows share one voice service.)

TROUBLESHOOTING
  - Voice stays on "Downloading voice model...": it needs internet once; it resumes by itself.
  - "Voice setup failed": press RETRY VOICE SETUP in the Genie screen (or on the setup card).
  - Antivirus software may scan voice\genie-voice\genie-voice.exe the first time; allow it.
  - Typing to the Genie always works, even while voice is being prepared or without internet.
  - Logs: %APPDATA%\Godot\app_userdata\Aladdin- Battle of Agrabah\voice\voice-service.log

FILES
  AladdinBattleOfAgrabah.exe   the game (start this)
  AladdinBattleOfAgrabah.pck   game data
  libnobodywho-godot-x86_64-pc-windows-msvc-release.dll   local AI engine (NobodyWho)
  voice\genie-voice\           built-in voice service (started by the game; no Python needed)
  LICENSES\                    third-party licences (voice-runtime\ lists the bundled parts)

Source code and documentation: https://github.com/Mohamad-husain/AlaaddinAdventuregame
