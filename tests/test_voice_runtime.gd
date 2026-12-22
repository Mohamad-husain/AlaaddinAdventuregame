extends SceneTree
## Automatic voice runtime tests (VoiceRuntime autoload + LocalModelManager download gate).
##
## Unit part: runtime locations per OS/CPU, player-facing status messages, the one-download-
## at-a-time rule between the Whisper and Qwen models (with a real loopback download).
## Live part (needs the packaged runtime; skipped otherwise): starts genie-voice exactly as the
## exported game does, checks identity + session key, recovers after the service is killed,
## shuts it down and checks that no process is left. The Whisper model is never downloaded
## here (auto_prepare = false); test_stt.gd / the exported smoke test cover transcription.
##
## Run: Godot_console --headless --path . --script res://tests/test_voice_runtime.gd
## Live part: set ALADDIN_VOICE_RUNTIME to genie-voice(.exe), or build it first
## (tools/release/voice/build_voice_runtime.py writes build/voice-runtime/dist/genie-voice/).

const Runtime := preload("res://autoload/VoiceRuntime.gd")
const Manager := preload("res://autoload/LocalModelManager.gd")
const Server := preload("res://tests/fixtures/local_http_fixture_server.gd")

var _passed := 0
var _failed := 0
var _skipped := 0
var ai: Node


func _init() -> void:
	create_timer(300.0).timeout.connect(func():
		print("WATCHDOG: voice runtime test exceeded 300 s")
		quit(2)
	)
	await process_frame
	ai = root.get_node("AIService")
	print("=== Voice runtime tests ===")
	_test_locations()
	_test_messages()
	await _test_gate()
	await _test_live()
	print("VOICE_RUNTIME passed=%d failed=%d skipped=%d" % [_passed, _failed, _skipped])
	var ok := _failed == 0 and _passed > 0 # a suite that ran no checks is a failure
	print("VOICE_RUNTIME_RESULT=", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)


func _check(ok: bool, what: String) -> void:
	if ok:
		_passed += 1
		print("  PASS ", what)
	else:
		_failed += 1
		print("  FAIL ", what)


func _test_locations() -> void:
	print("[paths] where exported builds keep the runtime")
	var w := Runtime.runtime_candidates("Windows", "C:/Games/Aladdin/AladdinBattleOfAgrabah.exe", "x86_64")
	_check(w[0] == "C:/Games/Aladdin/voice/genie-voice/genie-voice.exe" and w.has("C:/Games/Aladdin/voice/genie-voice.exe"), "Windows: next to the .exe in voice/")
	var exe := "/Applications/Aladdin Battle of Agrabah.app/Contents/MacOS/Aladdin Battle of Agrabah"
	var arm := Runtime.runtime_candidates("macOS", exe, "arm64")
	var intel := Runtime.runtime_candidates("macOS", exe, "x86_64")
	_check(arm[0] == "/Applications/Aladdin Battle of Agrabah.app/Contents/Resources/voice/arm64/genie-voice/genie-voice", "macOS Apple silicon: native arm64 runtime inside the app")
	_check(intel[0] == "/Applications/Aladdin Battle of Agrabah.app/Contents/Resources/voice/x86_64/genie-voice/genie-voice", "macOS Intel: native x86_64 runtime inside the app")
	var vr: Node = root.get_node("VoiceRuntime")
	_check(vr.mode == "off" and vr.phase == "disabled", "headless runs (tests) never start the voice runtime")
	_check(OS.has_feature("template") or Runtime.find_runtime() == OS.get_environment("ALADDIN_VOICE_RUNTIME") or Runtime.find_runtime() == "", "source runs use the runtime only when ALADDIN_VOICE_RUNTIME names one")


func _test_messages() -> void:
	print("[ui] player-facing voice setup messages")
	_check(Runtime.status_message("starting") == "Preparing voice recognition...", "starting -> 'Preparing voice recognition...'")
	_check(Runtime.status_message("loading") == "Preparing voice recognition...", "loading -> 'Preparing voice recognition...'")
	var dl := Runtime.status_message("downloading", {"state": "downloading", "downloaded_bytes": 243106186, "total_bytes": 486212372})
	_check(dl.begins_with("Downloading voice model... 50%") and dl.contains("486.2 MB"), "downloading -> 'Downloading voice model... 50%' with sizes (" + dl + ")")
	_check(Runtime.status_message("downloading", {"state": "verifying"}) == "Checking the voice model...", "verifying -> checking message")
	var wait := Runtime.status_message("downloading", {"state": "downloading", "phase": "waiting_retry", "retry_in_sec": 29.4, "downloaded_bytes": 0, "total_bytes": 486212372})
	_check(wait.begins_with("Downloading voice model...") and wait.contains("no internet connection") and wait.contains("30 s"), "offline retry -> says it retries ('%s')" % wait)
	_check(Runtime.status_message("ready") == "Voice ready.", "ready -> 'Voice ready.'")
	_check(Runtime.status_message("error", {}, "offline").contains("no internet connection"), "offline error explained")
	_check(Runtime.status_message("error", {}, "disk_full").contains("disk space"), "disk full explained")
	_check(Runtime.status_message("waiting").contains("after the Genie model download"), "waiting explained")
	_check(Runtime.status_message("unavailable", {}, "voice_runtime_missing").contains("Typing works"), "a build without the runtime still says typing works")
	var genie: GDScript = load("res://scripts/ai/GenieAssistant.gd")
	_check(genie._mic_message("microphone_error").begins_with("Microphone permission required"), "mic open failure -> 'Microphone permission required'")
	_check(genie._mic_message("mic_blocked").contains("Privacy"), "blocked mic points to the OS privacy setting")
	_check(not genie._mic_message("stt_backend_unavailable").contains("Play_With_Voice") and not genie._mic_message("stt_backend_unavailable").contains(".command"), "no message mentions the old voice launchers")


func _test_gate() -> void:
	print("[downloads] the Whisper and Qwen models download one at a time")
	var vr: Node = Runtime.new()
	vr.name = "GateRuntime"
	root.add_child(vr)
	await process_frame
	vr.mode = "managed"
	vr.phase = "starting"
	vr._start_ms = Time.get_ticks_msec()
	_check(not vr.allows_model_download(), "Qwen waits while the voice service starts")
	vr._start_ms = Time.get_ticks_msec() - 120000
	_check(vr.allows_model_download(), "...but never longer than %d s" % int(Runtime.QWEN_GATE_MAX_SEC))
	vr.phase = "downloading"
	_check(not vr.allows_model_download(), "Qwen waits while the voice model downloads")
	for p in ["ready", "error", "loading", "waiting"]:
		vr.phase = p
		_check(vr.allows_model_download(), "Qwen may download when voice is '%s'" % p)
	vr.mode = "external"
	vr.phase = "downloading"
	_check(vr.allows_model_download(), "a developer-started service never holds the Qwen download")

	# Real LocalModelManager with a fixture download on 127.0.0.1.
	var srv = Server.new()
	srv.start()
	var data := PackedByteArray()
	data.resize(512 * 1024)
	data.encode_u32(0, 0x46554747) # "GGUF"
	srv.add_route("/model.gguf", data)
	var dir := ProjectSettings.globalize_path("user://test_voice_runtime_gate")
	DirAccess.make_dir_recursive_absolute(dir)
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(f))
	var m: Node = Manager.new()
	m.name = "GateManager"
	root.add_child(m)
	m.auto_download = true
	m.paused_by_user = false
	m.allow_insecure_loopback = true
	m.candidate_override = [{"path": dir.path_join("model.gguf"), "origin": "user"}]
	m.download_dir_override = dir
	m.verified_path = dir.path_join("verified.cfg")
	m.spec = {"name": "fixture", "filename": "model.gguf", "url": srv.url("/model.gguf"),
		"sha256": _sha(data), "size": data.size(), "license": "test"}
	vr.mode = "managed"
	vr.phase = "downloading"
	m.download_gate = Callable(vr, "allows_model_download")
	await m.check_models()
	await process_frame
	_check(m.state == "missing" and m.get_status().get("waiting_for", "") == "voice_model", "automatic Qwen download waits for the voice model (state %s)" % m.state)
	for i in 30:
		srv.poll()
		await process_frame
	_check(m.state == "missing", "still waiting while the voice model downloads")
	vr.phase = "ready"
	var deadline := Time.get_ticks_msec() + 20000
	while m.state != "ready" and Time.get_ticks_msec() < deadline:
		srv.poll() # the fixture server answers only when polled
		await process_frame
	_check(m.state == "ready", "Qwen download starts by itself once the voice model is done (state %s)" % m.state)
	# A player's explicit Download press is never held back.
	m.shutdown()
	DirAccess.remove_absolute(dir.path_join("model.gguf"))
	DirAccess.remove_absolute(dir.path_join("verified.cfg"))
	m.state = "unchecked"
	vr.phase = "downloading"
	m.auto_download = false
	await m.check_models()
	var r: Dictionary = m.start_download(true)
	_check(bool(r["ok"]) and m.state == "downloading", "a manual Download press starts at once")
	m.shutdown()
	m.queue_free()
	vr.queue_free()
	srv.stop()
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(f))
	DirAccess.remove_absolute(dir)


func _sha(bytes: PackedByteArray) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(bytes)
	return ctx.finish().hex_encode()


func _test_live() -> void:
	print("[live] packaged voice runtime lifecycle")
	var exe := OS.get_environment("ALADDIN_VOICE_RUNTIME")
	if exe.is_empty():
		var name := "genie-voice.exe" if OS.get_name() == "Windows" else "genie-voice"
		exe = ProjectSettings.globalize_path("res://").path_join("build/voice-runtime/dist/genie-voice").path_join(name)
	if not FileAccess.file_exists(exe):
		_skipped += 1
		print("  SKIP live runtime test (no packaged runtime at %s)" % exe)
		return
	var data := ProjectSettings.globalize_path("user://test_voice_runtime_live")
	DirAccess.make_dir_recursive_absolute(data)
	var vr: Node = Runtime.new()
	vr.name = "LiveRuntime"
	root.add_child(vr)
	await process_frame
	vr.mode = "managed"
	vr.runtime_path = exe
	vr.data_dir = data
	vr.auto_prepare = false
	var phases: Array[String] = []
	vr.status_changed.connect(func(s): phases.append(str(s["phase"])))
	var t0 := Time.get_ticks_msec()
	vr._start()
	var deadline := Time.get_ticks_msec() + 120000
	while not vr._connected and vr.phase != "error" and Time.get_ticks_msec() < deadline:
		await process_frame
	print("    started in %d ms, phases %s" % [Time.get_ticks_msec() - t0, phases])
	_check(vr._connected and phases.has("starting"), "runtime started and connected (%s)" % vr.last_error)
	var st: Dictionary = vr.get_status()
	var pid := int(st["pid"])
	_check(bool(st["owned"]) and pid > 0 and OS.is_process_running(pid), "the game owns the process it started (pid %d)" % pid)
	var reg: Dictionary = vr._read_registry()
	_check(int(reg.get("port", 0)) > 0 and str(reg.get("host", "")) == "127.0.0.1", "listens on a free loopback port (%d)" % int(reg.get("port", 0)))
	_check(ai.voice_service_url == "http://127.0.0.1:%d" % int(reg.get("port", 0)) and ai.voice_session_key == str(reg.get("session", "x")), "AIService uses the service's address and session key")
	var health: Dictionary = await ai.check_voice_service()
	_check(str(health.get("state", "")) in ["missing", "installed"], "identity verified through /health (stt %s)" % health.get("state"))

	# Requests without the session key are refused.
	var http := AIHttpClient.new()
	root.add_child(http)
	var r: Dictionary = await http.request_json(HTTPClient.METHOD_POST, ai.voice_service_url + "/stt/prepare", {}, 3.0)
	_check(int(r["status"]) == 401, "requests without the session key are refused (%d)" % int(r["status"]))
	# Another program answering on the registered port is not accepted as our service.
	ai.voice_instance_id = "someone-else"
	health = await ai.check_voice_service()
	_check(str(health.get("state", "")) == "offline" and str(health.get("error", "")) == "not_the_voice_service", "a service with another instance id is rejected")
	ai.voice_instance_id = vr._instance

	# Crash recovery: the service is killed; the game notices and starts a new one.
	OS.kill(pid)
	deadline = Time.get_ticks_msec() + 60000
	while (not vr._connected or int(vr.get_status()["pid"]) == pid) and Time.get_ticks_msec() < deadline:
		await process_frame
	var pid2 := int(vr.get_status()["pid"])
	_check(vr._connected and pid2 > 0 and pid2 != pid and OS.is_process_running(pid2), "killed service is restarted automatically (new pid %d)" % pid2)

	# Clean shutdown: detach, the service exits by itself, registry removed, nothing left.
	t0 = Time.get_ticks_msec()
	await vr.shutdown()
	var took := Time.get_ticks_msec() - t0
	_check(not OS.is_process_running(pid2), "service stopped when the game quit (%d ms)" % took)
	_check(took < 6000, "shutdown is bounded (< 6 s)")
	await create_timer(0.5).timeout
	_check(not FileAccess.file_exists(data.path_join("voice-service.json")), "registry removed")
	_check(vr.phase == "stopped", "status: stopped")
	http.queue_free()
	vr.queue_free()
