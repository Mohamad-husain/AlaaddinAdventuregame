ALADDIN: BATTLE OF AGRABAH - Windows x64 (version {VERSION})
==============================================================

PLAY
  1. Extract the whole ZIP to a normal folder (for example Documents\Aladdin).
     Do not run the game from inside the ZIP viewer.
  2. Double-click  AladdinBattleOfAgrabah.exe
     If Windows SmartScreen says "Windows protected your PC", click
     "More info" -> "Run anyway". The game is not code-signed (student project).

  Optional voice input (push-to-talk speech recognition for the Genie):
     Double-click  Play_With_Voice.bat  instead. It starts the game, then sets up the
     local speech service in %LOCALAPPDATA%\AladdinBattleOfAgrabah\voice if
     Python 3.9-3.13 is installed (https://www.python.org/downloads/). Without Python
     the game and the typed Genie chat work normally. Keep its window open while playing.

REQUIREMENTS
  Windows 10 or 11, 64-bit (x86_64). OpenGL 3.3 capable graphics.
  Genie local AI: about 1.2 GB free disk space and 8 GB RAM recommended.

GENIE LOCAL AI - FIRST LAUNCH
  The Genie assistant runs a language model (Qwen2.5-1.5B-Instruct, about 1.12 GB) on this
  PC. It is NOT included in this ZIP. On the first launch the game downloads it once in the
  background (internet needed), checks its SHA-256, and stores it in
      %APPDATA%\Godot\app_userdata\Aladdin- Battle of Agrabah\models
  You can play while it downloads; until then the Genie answers from its built-in Offline FAQ.
  After that the Genie works fully offline. No account, cloud service or API key is used.
  (Advanced: you can also place qwen2.5-1.5b-instruct-q4_k_m.gguf in a "models" folder next
  to the .exe.)

CONTROLS (Player 1)    A/D move, W jump, S crouch, F light, G heavy, H block, R special,
                       Left Shift dash, Space/E confirm, Esc pause, F11 fullscreen.
Player 2               Arrows, Numpad 1/2/3/0 (or J/K/L/U), Right Shift dash, Enter confirm.

PLAY ONLINE
  Start the game twice on the same PC. Window 1: Play -> Play Online -> Create Room.
  Window 2: Play -> Play Online, type the 6-digit code -> Join Room.

FILES
  AladdinBattleOfAgrabah.exe   the game
  AladdinBattleOfAgrabah.pck   game data
  libnobodywho-godot-x86_64-pc-windows-msvc-release.dll   local AI engine (NobodyWho)
  Play_With_Voice.bat, voice\   optional voice-input launcher and local speech service
  LICENSES\                     third-party licenses

Source code and documentation: https://github.com/Mohamad-husain/AlaaddinAdventuregame
