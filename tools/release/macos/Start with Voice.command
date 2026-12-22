#!/bin/bash
# Aladdin: Battle of Agrabah - start the game with optional local voice input (macOS).
# Starts the game at once, then (if python3 3.9-3.13 is available) prepares and starts the local
# speech-to-text service on 127.0.0.1. Everything it creates lives in
# ~/Library/Application Support/AladdinBattleOfAgrabah/voice. The game never needs this script:
# you can also open the .app directly (voice input is then off; typed Genie chat still works).
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
APP="$(find "$HERE" -maxdepth 1 -name '*.app' -type d | head -n 1)"
if [ -z "$APP" ]; then echo "The game .app was not found next to this script. Extract the whole ZIP first."; exit 1; fi
BIN_NAME="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$APP/Contents/Info.plist" 2>/dev/null)"
BIN="$APP/Contents/MacOS/$BIN_NAME"
SERVICE_DIR="$HERE/voice/service"
DATA_DIR="$HOME/Library/Application Support/AladdinBattleOfAgrabah/voice"
VENV="$DATA_DIR/.venv"
LOG="$DATA_DIR/voice-service.log"
mkdir -p "$DATA_DIR"

health() { curl -s --max-time 1.5 "http://127.0.0.1:$1/health" 2>/dev/null | grep -q '"genie-voice"'; }
port_busy() { lsof -nP -iTCP:"$1" -sTCP:LISTEN >/dev/null 2>&1; }

PORT=""; RUNNING=0
for p in $(seq 8000 8010); do
  if health "$p"; then PORT="$p"; RUNNING=1; break; fi
  if ! port_busy "$p"; then PORT="$p"; break; fi
done

echo "-> Starting Aladdin: Battle of Agrabah"
if [ -n "$PORT" ]; then "$BIN" -- "--voice-port=$PORT" & else "$BIN" & fi
GAME_PID=$!

SERVICE_PID=""
if [ "$RUNNING" = "1" ]; then
  echo "   A local voice service is already running on 127.0.0.1:$PORT; reusing it."
elif [ -n "$PORT" ]; then
  PY=""
  for c in python3.12 python3.11 python3.13 python3.10 python3.9 python3; do
    if command -v "$c" >/dev/null 2>&1 && "$c" -c 'import sys; sys.exit(0 if (3,9) <= sys.version_info[:2] <= (3,13) else 1)' 2>/dev/null; then PY="$(command -v "$c")"; break; fi
  done
  if [ -z "$PY" ]; then
    echo "   Voice input is off: Python 3.9-3.13 was not found. The game and typed Genie chat work without it."
    echo "   To enable it, install Python 3.12 from https://www.python.org/downloads/macos/ and run this again."
  else
    if ! "$VENV/bin/python" -c 'import fastapi, uvicorn, pydantic, numpy, faster_whisper' 2>/dev/null; then
      echo "-> Preparing voice packages (first time only, about 200 MB; needs internet)"
      [ -x "$VENV/bin/python" ] || "$PY" -m venv "$VENV"
      "$VENV/bin/python" -m pip install --disable-pip-version-check --quiet -r "$SERVICE_DIR/requirements.txt"
    fi
    if "$VENV/bin/python" -c 'import fastapi, uvicorn, pydantic, numpy, faster_whisper' 2>/dev/null; then
      echo "-> Starting the local voice service on 127.0.0.1:$PORT"
      PYTHONDONTWRITEBYTECODE=1 "$VENV/bin/python" "$SERVICE_DIR/main.py" --host 127.0.0.1 --port "$PORT" --prepare --log-file "$LOG" &
      SERVICE_PID=$!
    else
      echo "   Installing the voice packages failed; voice input stays off. Typing still works."
    fi
  fi
fi

echo ""
echo "Have fun! Keep this window open; closing the game also stops the voice service."
wait "$GAME_PID"
if [ -n "$SERVICE_PID" ]; then kill "$SERVICE_PID" 2>/dev/null; echo "   Local voice service stopped."; fi
