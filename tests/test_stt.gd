extends SceneTree
## Speech-to-text tests (voice bonus). No microphone is needed: recording itself requires a
## person and is verified manually; everything around it is tested here.
## Optional live section: with the local voice service running on 127.0.0.1:8000
## (faster-whisper installed) and GENIE_STT_TEST_WAV_DIR pointing to en_q.wav / ar_q.wav
## (16 kHz mono spoken questions), real clips go through AIService -> voice service -> Whisper.
##
## Run: Godot_console --headless --path . --script res://tests/test_stt.gd

var ai: Node
var _passed := 0
var _failed := 0
var _skipped := 0


func _init() -> void:
	create_timer(150.0).timeout.connect(func():
		print("WATCHDOG: STT test exceeded 150 s")
		quit(2)
	)
	await process_frame
	ai = root.get_node("AIService")

	print("[recorder] WAV encoding and audio helpers")
	var samples := PackedFloat32Array([0.0, 0.5, -0.5, 1.0, -1.0, 2.0])
	var wav := SpeechRecorder.encode_wav(samples, 16000)
	_check(wav.size() == 44 + 12, "WAV size = header + 2 bytes per sample")
	_check(wav.slice(0, 4).get_string_from_ascii() == "RIFF" and wav.slice(8, 12).get_string_from_ascii() == "WAVE", "RIFF/WAVE header")
	_check(wav.decode_u16(20) == 1 and wav.decode_u16(22) == 1 and wav.decode_u32(24) == 16000 and wav.decode_u16(34) == 16, "PCM, mono, 16 kHz, 16-bit")
	_check(wav.decode_u32(40) == 12 and wav.decode_u32(4) == 36 + 12, "data and RIFF chunk sizes")
	_check(wav.decode_s16(44 + 2) == 16384 and wav.decode_s16(44 + 6) == 32767 and wav.decode_s16(44 + 10) == 32767, "samples scaled and clipped")

	var frames := PackedVector2Array()
	for i in 48000:
		frames.append(Vector2(0.2, 0.4))
	var mono := SpeechRecorder.resample_mono(frames, 48000.0, 16000.0)
	_check(mono.size() == 16000 and is_equal_approx(mono[100], 0.3), "48 kHz stereo -> 16 kHz mono (1 s, channels averaged)")
	_check(SpeechRecorder.resample_mono(PackedVector2Array(), 48000.0, 16000.0).is_empty(), "empty input -> empty output")
	var quiet := PackedFloat32Array([0.002, -0.001])
	var loud := SpeechRecorder.normalize(quiet, 0.002)
	_check(is_equal_approx(loud[0], 0.4) and is_equal_approx(loud[1], -0.2), "quiet audio normalized (gain capped at 200x)")
	_check(is_equal_approx(SpeechRecorder.normalize(PackedFloat32Array([0.9]), 0.9)[0], 0.9), "loud audio left unchanged")
	_check(SpeechRecorder.MAX_SECONDS == 15.0, "recording limited to 15 s")

	print("[recorder] never opens a microphone without a real audio device")
	_check(SpeechRecorder.input_enabled(), "audio/driver/enable_input is on")
	_check(SpeechRecorder.availability_error() == "no_audio_driver", "headless run reports no_audio_driver")
	var rec := SpeechRecorder.new()
	root.add_child(rec)
	_check(rec.start() == "no_audio_driver" and not rec.is_recording(), "start() refuses without a device")
	_check(rec.stop()["error"] == "not_recording", "stop() without start is harmless")
	rec.cancel()
	rec.queue_free()

	print("[service] transcription errors, timeout, cancel")
	var r: Dictionary = await ai.transcribe_speech(PackedByteArray(), "auto")
	_check(not r["ok"] and r["error"] == "invalid_audio", "empty audio rejected before any request")
	var big := PackedByteArray()
	big.resize(ai.STT_MAX_WAV_BYTES + 1)
	r = await ai.transcribe_speech(big, "en")
	_check(r["error"] == "invalid_audio", "oversized audio rejected before any request")

	var tone := _tone_wav(1.0)
	var saved_url: String = ai.voice_service_url
	ai.voice_service_url = "http://127.0.0.1:%d" % _closed_port()
	r = await ai.transcribe_speech(tone, "auto")
	_check(r["error"] in ["stt_backend_unavailable", "stt_timeout"], "no voice service -> clear error (%s)" % r["error"])
	ai.voice_service_url = "http://192.168.1.20:8000" # never allowed: audio must stay on this PC
	r = await ai.transcribe_speech(tone, "auto")
	_check(r["error"] == "stt_backend_unavailable", "non-loopback voice URL refused before any audio is sent")
	print("[service] model-not-ready answers from the voice service")
	var stub := TCPServer.new()
	stub.listen(0, "127.0.0.1")
	ai.voice_service_url = "http://127.0.0.1:%d" % stub.get_local_port()
	for case in [[503, "stt_model_downloading"], [503, "stt_model_missing"], [501, "stt_unavailable"]]:
		var pending := {"r": {}}
		var call := func(): pending["r"] = await ai.transcribe_speech(tone, "auto")
		call.call()
		await _answer_once(stub, case[0], JSON.stringify({"error": case[1]}))
		while pending["r"].is_empty():
			await process_frame
		_check(pending["r"]["error"] == case[1], "HTTP %d %s -> %s" % [case[0], case[1], pending["r"]["error"]])
	stub.stop()

	var silent := TCPServer.new()
	silent.listen(0, "127.0.0.1")
	ai.voice_service_url = "http://127.0.0.1:%d" % silent.get_local_port()
	var saved_timeout: float = ai.stt_timeout_sec
	ai.stt_timeout_sec = 0.6
	var t0 := Time.get_ticks_msec()
	r = await ai.transcribe_speech(tone, "auto")
	_check(r["error"] == "stt_timeout" and Time.get_ticks_msec() - t0 < 5000, "silent backend -> stt_timeout")
	ai.stt_timeout_sec = 10.0
	var state := {"r": {}}
	var runner := func(): state["r"] = await ai.transcribe_speech(tone, "auto")
	runner.call()
	await create_timer(0.2).timeout
	ai.cancel_transcription()
	while state["r"].is_empty():
		await process_frame
	_check(state["r"]["error"] == "cancelled", "cancel_transcription() resolves as cancelled")
	silent.stop()
	ai.stt_timeout_sec = saved_timeout
	ai.voice_service_url = saved_url

	print("[prompt] spoken Arabic spelling still finds the character")
	var a: Dictionary = GeniePrompt.analyze("ما هي القدرة الخاصة لعلا الديني", {})
	_check(a["intent"] == "special_ability" and a["entities"]["characters"].has("aladdin"), "'لعلا الديني' (Whisper spelling) -> Aladdin special ability")
	a = GeniePrompt.analyze("ما هي القدرة الخاصة لعلاء الدين؟", {})
	_check(a["entities"]["characters"].has("aladdin"), "correct spelling still works")

	print("[ui] Genie screen voice controls")
	ai.local_model_enabled = false
	var ui: Control = load("res://scenes/ai/GenieAssistant.tscn").instantiate()
	root.add_child(ui)
	await process_frame
	var btn_mic: Button = ui.get_node("%BtnMic")
	_check(btn_mic.disabled and btn_mic.tooltip_text.contains("audio device"), "MIC disabled with an explanation when no audio device")
	_check(ui.get_node("%MicLang").item_count == 3, "speech language picker: Auto / EN / AR")
	var bubbles_before: int = ui.get_node("%ChatList").get_child_count()
	ui._insert_transcript("What is Aladdin's special ability?")
	var input: LineEdit = ui.get_node("%PromptInput")
	_check(input.text == "What is Aladdin's special ability?", "transcript inserted into the input box")
	_check(ui.get_node("%ChatList").get_child_count() == bubbles_before and not ai.is_busy(), "transcript is NOT sent automatically")
	ui._insert_transcript("and Jafar?")
	_check(input.text == "What is Aladdin's special ability? and Jafar?", "second transcript appended to existing text")
	ui._insert_transcript("x".repeat(400))
	_check(input.text.length() == GeniePrompt.MAX_INPUT_CHARS, "input length limit kept")
	ui._mic_state = "transcribing"
	ui._cancel_mic()
	_check(ui._mic_state == "idle" and btn_mic.text == "MIC", "cancel returns the MIC button to idle")
	_check(ui.get_node("%TtsToggle") != null, "TTS toggle still present")
	ui.queue_free()
	await process_frame

	print("[live] voice service /stt with real speech clips (optional)")
	await _live_section()

	print("STT passed=%d failed=%d skipped=%d" % [_passed, _failed, _skipped])
	print("STT_RESULT=", "PASS" if _failed == 0 else "FAIL")
	quit(0 if _failed == 0 else 1)


func _live_section() -> void:
	var dir := OS.get_environment("GENIE_STT_TEST_WAV_DIR")
	var health: Dictionary = await ai.check_voice_service()
	print("    voice service: ", health)
	if not str(health.get("state", "")) in ["ready", "installed"] or dir.is_empty():
		_skipped += 1
		print("  SKIP live STT (needs the voice service on %s with the Whisper model, and GENIE_STT_TEST_WAV_DIR)" % ai.voice_service_url)
		return
	for c in [["en_q.wav", "auto", "en", "Aladdin"], ["ar_q.wav", "auto", "ar", "القدرة الخاصة"], ["ar_q.wav", "ar", "ar", "القدرة الخاصة"]]:
		var wav := FileAccess.get_file_as_bytes(dir.path_join(c[0]))
		var t0 := Time.get_ticks_msec()
		var r: Dictionary = await ai.transcribe_speech(wav, c[1])
		print("    %s (%s) -> %s [%s] %d ms" % [c[0], c[1], r.get("text"), r.get("language"), Time.get_ticks_msec() - t0])
		_check(r["ok"] and r["language"] == c[2] and str(r["text"]).contains(c[3]), "real %s clip (%s) transcribed" % [c[2], c[1]])
		if c[0] == "ar_q.wav" and r["ok"]:
			var a: Dictionary = GeniePrompt.analyze(r["text"], {})
			_check(a["language"] == "ar" and a["entities"]["characters"].has("aladdin"), "Arabic transcript understood as an Aladdin question")


## Accepts one connection on `server`, reads the request and answers with `status`/`body`.
func _answer_once(server: TCPServer, status: int, body: String) -> void:
	var deadline := Time.get_ticks_msec() + 5000
	while not server.is_connection_available() and Time.get_ticks_msec() < deadline:
		await process_frame
	if not server.is_connection_available():
		return
	var peer := server.take_connection()
	var got := PackedByteArray()
	while Time.get_ticks_msec() < deadline:
		peer.poll()
		var n := peer.get_available_bytes()
		if n > 0:
			got.append_array(peer.get_partial_data(n)[1])
			var text := got.get_string_from_utf8()
			var head_end := text.find("\r\n\r\n")
			if head_end >= 0:
				var m := RegEx.create_from_string("(?i)content-length:\\s*(\\d+)").search(text)
				if m == null or got.size() - (head_end + 4) >= int(m.get_string(1)):
					break
		await process_frame
	var out := "HTTP/1.1 %d X\r\nContent-Type: application/json\r\nContent-Length: %d\r\nConnection: close\r\n\r\n%s" % [status, body.to_utf8_buffer().size(), body]
	peer.put_data(out.to_utf8_buffer())
	await process_frame
	peer.disconnect_from_host()


func _tone_wav(seconds: float) -> PackedByteArray:
	var s := PackedFloat32Array()
	for i in int(seconds * 16000):
		s.append(0.3 * sin(TAU * 220.0 * i / 16000.0))
	return SpeechRecorder.encode_wav(s, 16000)


func _closed_port() -> int:
	var probe := TCPServer.new()
	probe.listen(0, "127.0.0.1")
	var port := probe.get_local_port()
	probe.stop()
	return port


func _check(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
		print("  PASS ", label)
	else:
		_failed += 1
		print("  FAIL ", label)
