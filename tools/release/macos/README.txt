ALADDIN: BATTLE OF AGRABAH - macOS Universal (Apple Silicon + Intel), version {VERSION}
=====================================================================================

IMPORTANT - NOT YET TESTED ON A REAL MAC
  This build was exported with the official Godot 4.7.2 macOS template from a Windows PC.
  Its bundle structure, architectures and native libraries were inspected, but the team has
  not yet run it on a Mac. Please report problems on the GitHub repository.

OPEN THE GAME
  1. Double-click the ZIP to extract it (use Finder/Archive Utility so file permissions are kept).
  2. Move "Aladdin Battle of Agrabah.app" to Applications (optional).
  3. The app is ad-hoc signed, NOT signed with an Apple Developer ID and NOT notarized
     (student project). macOS Gatekeeper will block the first launch:
       - macOS 15 Sequoia and later: open it once (it is blocked), then go to
         System Settings -> Privacy & Security, scroll down and click "Open Anyway".
       - macOS 14 and earlier: Control-click (right-click) the app -> Open -> Open.
     Advanced alternative (Terminal), only for this app:
         xattr -dr com.apple.quarantine "/path/to/Aladdin Battle of Agrabah.app"
     You never need to disable Gatekeeper or change system-wide security settings.

  Optional voice input: double-click "Start with Voice.command" (same Gatekeeper steps the
  first time). It starts the game and, if Python 3.9-3.13 is installed, sets up the local
  speech service in ~/Library/Application Support/AladdinBattleOfAgrabah/voice. macOS asks
  for microphone permission the first time you press MIC. Without Python the game and typed
  Genie chat work normally. "Read replies aloud" uses the voices installed in macOS.

REQUIREMENTS
  macOS 11 Big Sur or later on Apple Silicon; macOS 10.13 or later on Intel (the local AI
  engine may need a newer macOS - see "Known limitations" on the website).
  Genie local AI: about 1.2 GB free disk space and 8 GB RAM recommended.

GENIE LOCAL AI - FIRST LAUNCH
  The Genie's language model (Qwen2.5-1.5B-Instruct, about 1.12 GB) is NOT in this ZIP. On
  first launch the game downloads it once (internet needed), checks its SHA-256 and stores it in
      ~/Library/Application Support/Godot/app_userdata/Aladdin- Battle of Agrabah/models
  You can play meanwhile; the Genie answers from its Offline FAQ until the model is ready.
  Afterwards the Genie works fully offline. No account, cloud service or API key is used.

CONTROLS (Player 1)    A/D move, W jump, S crouch, F light, G heavy, H block, R special,
                       Left Shift dash, Space/E confirm, Esc pause.
Player 2               Arrows, J/K/L/U (light/heavy/block/special), Right Shift or / dash, Enter.

Source code and documentation: https://github.com/Mohamad-husain/AlaaddinAdventuregame
