#!/bin/bash
# Validates the finished macOS release ZIP on the Mac it runs on (Apple silicon or Intel).
#   validate_macos.sh <Aladdin_Battle_of_Agrabah_macOS.zip> <folder with en_q.wav [ar_q.wav]> <log folder>
# Run on a clean runner: the first launch downloads both models like a player's first launch.
# Uses sudo only for pfctl (to cut the network for the offline check) on a CI runner.
set -uo pipefail
ZIP=$1; WAV=$2; LOGS=$3
mkdir -p "$LOGS"
ARCH=$(uname -m)
FAILS=0
pass() { echo "PASS $*"; }
fail() { echo "FAIL $*"; FAILS=$((FAILS + 1)); }
check() { local what=$1; shift; if "$@" >/dev/null 2>&1; then pass "$what"; else fail "$what"; fi; }

W=$(mktemp -d)
ditto -x -k "$ZIP" "$W"   # like double-clicking the ZIP in Finder (Archive Utility)
APP="$W/Aladdin Battle of Agrabah.app"
PLIST="$APP/Contents/Info.plist"
EXE="$APP/Contents/MacOS/$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$PLIST")"
RT="$APP/Contents/Resources/voice/$ARCH/genie-voice/genie-voice"
DATA="$HOME/Library/Application Support/Godot/app_userdata/Aladdin- Battle of Agrabah"
echo "== macOS $(sw_vers -productVersion) on $ARCH; app: $APP"

echo "== package checks"
check "game executable is executable" test -x "$EXE"
check "native $ARCH voice runtime is executable" test -x "$RT"
check "game executable is universal (arm64 + x86_64)" bash -c "lipo -archs \"$EXE\" | grep -q arm64 && lipo -archs \"$EXE\" | grep -q x86_64"
check "voice runtime is native $ARCH" bash -c "lipo -archs \"$RT\" | grep -qw $ARCH"
check "signature valid (codesign --verify --deep --strict)" codesign --verify --deep --strict "$APP"
check "Info.plist declares microphone usage" bash -c "/usr/libexec/PlistBuddy -c 'Print :NSMicrophoneUsageDescription' \"$PLIST\""
check "app has the audio-input entitlement" bash -c "codesign -d --entitlements - --xml \"$APP\" 2>/dev/null | grep -q audio-input"
check "no Windows files or old launchers in the ZIP" bash -c "! unzip -Z1 \"$ZIP\" | grep -Eiq '\\.(exe|dll|pyd|bat|ps1|command)$'"
check "no Python sources outside the runtime archive" bash -c "! unzip -Z1 \"$ZIP\" | grep -Eq '(^|/)(main|stt|model_store|lifecycle)\\.py$'"
echo "   min macOS: $(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersionByArchitecture' "$PLIST" 2>/dev/null | tr -s ' \n' ' ')"
echo "   Gatekeeper assessment (informational; ad-hoc signed, not notarized, so expected to be rejected until the player confirms 'Open Anyway'):"
spctl -a -vv -t exec "$APP" 2>&1 | sed 's/^/     /' || true
"$RT" --self-test > "$LOGS/runtime_self_test.json" 2>&1
check "voice runtime self-test inside the app (CTranslate2, ONNX VAD, PyAV, TLS)" grep -q '"ok": true' "$LOGS/runtime_self_test.json"
check "the voice runtime runs without any system Python" bash -c "! otool -L \"$RT\" | grep -Eiq '/(Library|usr/local|opt/homebrew)/.*[Pp]ython'"

no_leftovers() { sleep 3; ! pgrep -f "Resources/voice/.*/genie-voice" >/dev/null; }

WAVS="$WAV/en_q.wav"; [ -f "$WAV/ar_q.wav" ] && WAVS="$WAVS,$WAV/ar_q.wav"
smoke() {  # name, timeout, extra args...
  local name=$1 to=$2; shift 2
  local t0=$SECONDS
  local svclog="$DATA/voice/voice-service.log" before=0
  [ -f "$svclog" ] && before=$(wc -l < "$svclog")  # the service appends to one log across launches
  perl -e 'alarm shift; exec @ARGV' "$to" "$EXE" "$@" > "$LOGS/$name.log" 2>&1; local rc=$?  # macOS has no timeout(1)
  echo "   $name: exit $rc after $((SECONDS - t0)) s"; grep -E "SMOKE_(VOICE|QWEN|AI|TEST)_(READY|OK|TEXT|RESULT)|SMOKE_TEST_RESULT|SMOKE_VOICE_TEXT" "$LOGS/$name.log" | sed 's/^/     /'
  if [ -f "$svclog" ]; then  # keep only the lines this run wrote (whole file if it was rotated)
    if [ "$(wc -l < "$svclog")" -ge "$before" ]; then tail -n +$((before + 1)) "$svclog"; else cat "$svclog"; fi > "$LOGS/$name.voice-service.log"
  fi
  if [ $rc -ne 0 ]; then  # show where it stopped (exit 142 = killed by the time limit)
    echo "   --- last game lines ($name)"; grep -E "SMOKE_|ERROR|error" "$LOGS/$name.log" | tail -12 | sed 's/^/     /'
    echo "   --- last voice service lines ($name)"; tail -15 "$LOGS/$name.voice-service.log" 2>/dev/null | sed 's/^/     /'
  fi
  return $rc
}

echo "== first launch: voice runtime + Whisper download, then Qwen download, AI answer, transcription"
rm -rf "$DATA"
if smoke first_launch 3600 --headless -- --smoke-test-voice="$WAVS" --smoke-full; then pass "first launch (automatic setup of both models)"; else fail "first launch"; fi
# Whisper may write the name differently for a synthetic voice; any key word of the question counts.
check "English speech recognized" grep -qiE "file=en_q.wav ok=true lang=en .*text=.*(aladdin|special|ability)" "$LOGS/first_launch.log"
if [ -f "$WAV/ar_q.wav" ]; then check "Arabic speech recognized" grep -q "file=ar_q.wav ok=true lang=ar" "$LOGS/first_launch.log"; fi
check "voice model downloaded before the Genie model (one at a time)" bash -c "v=\$(grep -o 'SMOKE_VOICE_READY=true t=[0-9.]*' '$LOGS/first_launch.log' | cut -d= -f3); q=\$(grep -o 'SMOKE_QWEN_READY=true t=[0-9.]*' '$LOGS/first_launch.log' | cut -d= -f3); [ -n \"\$v\" ] && [ -n \"\$q\" ] && awk \"BEGIN{exit !(\$v < \$q)}\""
check "models stored in the user's Application Support folder" test -f "$DATA/voice/models/faster-whisper-small-536b0662742c/installed.json"
check "no voice process left after quitting" no_leftovers

echo "== offline relaunch (network blocked with pf)"
if sudo -n true 2>/dev/null; then
  # pf "quick" rules stop at the first match. The previous rule order dropped loopback too, which
  # cut the game off from its own voice service on 127.0.0.1 (a real offline Mac keeps loopback).
  # "set skip on lo0" leaves loopback unfiltered; every other interface is blocked both ways.
  printf '%s\n' "set skip on lo0" "block drop quick inet all" "block drop quick inet6 all" > "$W/pf.conf"
  sudo pfctl -E -f "$W/pf.conf" 2>&1 | grep -v "ALTQ" | sed 's/^/   pf: /'
  if curl -s -m 5 https://huggingface.co >/dev/null || curl -s -m 5 https://github.com >/dev/null; then
    fail "external network is still reachable; offline check not valid"
  else
    pass "external network blocked (huggingface.co, github.com unreachable)"
  fi
  check "loopback (127.0.0.1) still works under the offline rules" python3 -c "
import socket
s = socket.socket(); s.bind(('127.0.0.1', 0)); s.listen(1)
c = socket.create_connection(('127.0.0.1', s.getsockname()[1]), timeout=3); c.close()"
  # Record any non-loopback socket the game or the voice service opens while offline.
  : > "$LOGS/offline_connections.log"
  ( while [ ! -f "$W/stop_watch" ]; do
      lsof -nP -i 2>/dev/null | awk 'NR > 1 && tolower($1) ~ /^(genie|aladdin)/' \
        | grep -vE '127\.0\.0\.1|\[::1\]|localhost|\*:\*|\(LISTEN\)' >> "$LOGS/offline_connections.log"
      sleep 1
    done ) &
  WATCH=$!
  if smoke offline 600 --headless -- --smoke-test-voice="$WAVS" --smoke-full; then pass "offline relaunch: AI + voice work without internet"; else fail "offline relaunch"; fi
  touch "$W/stop_watch"; wait "$WATCH" 2>/dev/null
  if [ -s "$LOGS/offline_connections.log" ]; then
    fail "no external connection attempts while offline"; sort -u "$LOGS/offline_connections.log" | head -10 | sed 's/^/     /'
  else
    pass "no external connection attempts while offline (game + voice service)"
  fi
  check "offline run used the installed models (no download started)" bash -c "test -s '$LOGS/offline.voice-service.log' && grep -q 'voice service ready' '$LOGS/offline.voice-service.log' && ! grep -q 'downloading Whisper model' '$LOGS/offline.voice-service.log'"
  sudo pfctl -d >/dev/null 2>&1
  check "no voice process left after the offline run" no_leftovers
else
  echo "   SKIP offline check (no passwordless sudo for pfctl)"
fi

echo "== repeated start and stop"
for i in 1 2 3; do
  if smoke "repeat_$i" 300 --headless -- --smoke-test-voice="$WAV/en_q.wav"; then pass "start/stop $i"; else fail "start/stop $i"; fi
  check "no voice process left after run $i" no_leftovers
done

echo "== the voice service stops by itself when the game is killed"
"$EXE" --headless -- --smoke-test-voice="$WAV/en_q.wav" --smoke-voice-timeout=600 > "$LOGS/killed.log" 2>&1 &
GPID=$!
for _ in $(seq 1 120); do [ -f "$DATA/voice/voice-service.json" ] && break; sleep 0.5; done
sleep 1
VPID=$(pgrep -f "Resources/voice/.*/genie-voice" | head -1)
kill -9 "$GPID" 2>/dev/null; wait "$GPID" 2>/dev/null
for _ in $(seq 1 20); do pgrep -f "Resources/voice/.*/genie-voice" >/dev/null || break; sleep 0.5; done
if [ -n "$VPID" ] && ! kill -0 "$VPID" 2>/dev/null; then pass "service $VPID exited after the game was killed"; else fail "service still running after the game was killed"; pkill -f "Resources/voice/.*/genie-voice"; fi

echo "== windowed launch (as when the player double-clicks the app)"
if smoke windowed 300 -- --smoke-test-voice="$WAV/en_q.wav"; then pass "windowed launch with voice"; else fail "windowed launch (see windowed.log; CI virtual display may lack OpenGL)"; fi
check "no voice process left after the windowed run" no_leftovers

echo "== RESULT: $FAILS failure(s) on $ARCH"
exit $FAILS
