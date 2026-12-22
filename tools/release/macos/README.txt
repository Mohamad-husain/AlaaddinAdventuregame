ALADDIN: BATTLE OF AGRABAH - macOS Universal (Apple Silicon + Intel), version {VERSION}
=====================================================================================

OPEN THE GAME
  1. Double-click the ZIP to extract it (Finder / Archive Utility keeps the file permissions).
  2. Move "Aladdin Battle of Agrabah.app" to Applications (optional).
  3. Double-click the app. It is ad-hoc signed, NOT signed with an Apple Developer ID and NOT
     notarized (student project), so macOS Gatekeeper asks you to confirm the first launch:
       - macOS 15 Sequoia and later: open it once (it is blocked), then go to
         System Settings -> Privacy & Security, scroll down and click "Open Anyway".
       - macOS 14 and earlier: Control-click (right-click) the app -> Open -> Open.
     You never need to disable Gatekeeper or change system-wide security settings.
  That is all: no Python, no Terminal, no extra installers, no account and no API key.
  The app contains everything it needs, with native code for Apple silicon and for Intel.

WHAT HAPPENS ON THE FIRST LAUNCH (automatic, in the background)
  The game is playable straight away. Meanwhile it prepares the Genie by itself:
    1. Voice recognition: the built-in voice service starts inside the app, then downloads
       the Whisper speech model once (about 486 MB) and checks every file's SHA-256.
       The Genie screen shows "Preparing voice recognition...", "Downloading voice model...",
       then "Voice ready."
    2. Genie AI: after that, the Genie's language model (Qwen2.5-1.5B-Instruct, about
       1.12 GB) downloads once and is checked the same way. Until it is ready the Genie
       answers from its built-in Offline FAQ.
  The downloads run one after the other, resume after interruptions and retry by themselves.
  If voice setup fails (for example no internet), the Genie screen offers RETRY VOICE SETUP.
  After this one-time setup everything works offline. Nothing you say or type leaves the Mac.

  Downloaded models are stored in
      ~/Library/Application Support/Godot/app_userdata/Aladdin- Battle of Agrabah/
        voice/models   (speech model)        models   (Genie model)

VOICE INPUT AND MICROPHONE PERMISSION
  Open the Genie (main menu -> GENIE AI). When it says "Voice ready.", press MIC, speak in
  English or Arabic, and press MIC again; check the words, then press SEND. The microphone is
  only opened after you press MIC. The first time, macOS asks whether the game may use the
  microphone: choose "Allow". If you declined, the game says "Microphone permission required":
  open System Settings -> Privacy & Security -> Microphone, turn on
  "Aladdin Battle of Agrabah", then press MIC again.
  "Read replies aloud" uses the voices installed in macOS.

REQUIREMENTS
  A Mac with Apple silicon or Intel; the minimum macOS version is shown on the website and
  macOS itself refuses to start the app on an older system.
  Download: this ZIP (see the website for its size) plus about 1.6 GB of models on first
  launch (486 MB voice + 1.12 GB Genie). Free disk space: about 2.5 GB in total.
  8 GB RAM recommended for the Genie's local AI.

CONTROLS (Player 1)    A/D move, W jump, S crouch, F light, G heavy, H block, R special,
                       Left Shift dash, Space/E confirm, Esc pause.
Player 2               Arrows, J/K/L/U (light/heavy/block/special), Right Shift or / dash, Enter.

TROUBLESHOOTING
  - Voice stays on "Downloading voice model...": it needs internet once; it resumes by itself.
  - "Voice setup failed": press RETRY VOICE SETUP in the Genie screen.
  - Typing to the Genie always works, even while voice is being prepared or without internet.
  - Logs: ~/Library/Application Support/Godot/app_userdata/Aladdin- Battle of Agrabah/voice/voice-service.log

Source code and documentation: https://github.com/Mohamad-husain/AlaaddinAdventuregame
