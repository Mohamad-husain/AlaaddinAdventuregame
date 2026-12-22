extends Node
## Starts and manages the packaged local voice service (speech-to-text) for exported builds.
##
## Players only open the game: this autoload finds the bundled voice runtime ("genie-voice",
## shipped next to the game on Windows and inside the .app on macOS), starts it without a
## window, makes sure it is the instance it started (or one another game window started for
## the same user), asks it to prepare the Whisper model (download once, then offline), and
## stops it when the game quits. Everything runs in the background; the game is fully
## playable meanwhile and also when voice setup fails (typing always works).
##
## The service listens on 127.0.0.1 only, on a free port the operating system picks. Its
## registry file (<user data>/voice/voice-service.json) holds the port, the instance id and the
## per-session key every request must carry. The service also watches the game processes
## using it and exits by itself if they are gone (even after a crash). This node only ever
## stops a process it started itself. It never opens the microphone.
##
## Modes:
##   managed  - exported build with the bundled runtime (the normal player experience)
##   external - "-- --voice-port=N" or a source checkout: a service started by Run_Game.bat
##   off      - "--no-voice", headless runs (tests) or a build without the runtime

signal status_changed(status: Dictionary)

const REGISTRY_FILE := "voice-service.json"
const RUNTIME_NAME_WINDOWS := "genie-voice.exe"
const RUNTIME_NAME_POSIX := "genie-voice"
const EXIT_ALREADY_RUNNING := 3
const START_TIMEOUT_SEC := 90.0
const POLL_FAST_SEC := 1.0
const POLL_SLOW_SEC := 5.0
const OFFLINE_POLLS_BEFORE_RESTART := 3
const MAX_RESTARTS := 3
## Automatic retries of a failed model download (offline, damaged download, ...).
const AUTO_RETRY_SEC: Array[float] = [20.0, 60.0, 180.0, 600.0]
## The Whisper model (~486 MB) downloads before the Genie's Qwen model (~1.1 GB), one at a
## time; the Qwen download never waits longer than this for a slow service start.
const QWEN_GATE_MAX_SEC := 90.0
const SHUTDOWN_WAIT_SEC := 4.0
const RETRYABLE_ERRORS: Array[String] = ["offline", "download_failed", "integrity_failed", "start_failed",
	"start_timeout", "service_stopped", "load_failed", "disk_full"]

## off | managed | external
var mode := "off"
## disabled | unavailable | starting | waiting | downloading | loading | ready | error | stopped
var phase := "disabled"
var runtime_path := ""
var data_dir := ""
var last_error := ""
## Tests set this to false to start the service without asking it to download the model.
var auto_prepare := true

var _http: AIHttpClient = null
var _pid := -1 ## the process this game started (only this one is ever stopped by the game)
var _owned := false
var _instance := ""
var _port := 0
var _session := ""
var _connected := false
var _stt: Dictionary = {}
var _busy := false
var _next_poll_ms := 0
var _offline_polls := 0
var _restarts := 0
var _retry_count := 0
var _retry_at_ms := 0
var _start_ms := 0
var _prepare_sent := false
var _shutting_down := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_http = AIHttpClient.new()
	_http.name = "VoiceRuntimeHttp"
	add_child(_http)
	data_dir = ProjectSettings.globalize_path("user://voice")
	var uargs := OS.get_cmdline_user_args()
	var mgr := get_node_or_null("/root/LocalModelManager")
	if mgr != null:
		mgr.set("download_gate", Callable(self, "allows_model_download"))
	if "--no-voice" in uargs:
		_set_phase("disabled")
		return
	for a in uargs:
		if a.begins_with("--voice-port="):
			mode = "external"
	var headless := DisplayServer.get_name() == "headless"
	var forced := "--voice-runtime" in uargs or _smoke_voice_requested(uargs)
	if mode != "external":
		runtime_path = find_runtime()
		if not runtime_path.is_empty() and (not headless or forced):
			mode = "managed"
		elif not OS.has_feature("template") and not headless:
			mode = "external" # source checkout: Run_Game.bat starts the service from backend/
		else:
			mode = "off"
			_set_phase("disabled" if headless else "unavailable", "voice_runtime_missing" if not headless else "")
			return
	if mode == "managed":
		# Close the download gate now: LocalModelManager checks it in its first deferred call,
		# before _start() runs, and the voice model should download first.
		_start_ms = Time.get_ticks_msec()
		_set_phase("starting")
		_start.call_deferred()
	else:
		_connected = true
		_set_phase("starting")


static func _smoke_voice_requested(uargs: PackedStringArray) -> bool:
	for a in uargs:
		if a.begins_with("--smoke-test-voice"):
			return true
	return false


## Path of the bundled voice runtime, or "" when this build has none.
## ALADDIN_VOICE_RUNTIME (a full path) overrides it for tests and development.
static func find_runtime() -> String:
	var override := OS.get_environment("ALADDIN_VOICE_RUNTIME")
	if not override.is_empty():
		return override if FileAccess.file_exists(override) else ""
	if not OS.has_feature("template"):
		return ""
	for p in runtime_candidates(OS.get_name(), OS.get_executable_path(), Engine.get_architecture_name()):
		if FileAccess.file_exists(p):
			return p
	return ""


## Where an exported build keeps the runtime: Windows next to the .exe in voice/; macOS inside
## the app bundle, one native build per CPU (Contents/Resources/voice/<arm64|x86_64>/).
static func runtime_candidates(os_name: String, exe_path: String, arch: String) -> PackedStringArray:
	var exe_dir := exe_path.get_base_dir()
	var out := PackedStringArray()
	match os_name:
		"Windows":
			out.append(exe_dir.path_join("voice").path_join("genie-voice").path_join(RUNTIME_NAME_WINDOWS))
			out.append(exe_dir.path_join("voice").path_join(RUNTIME_NAME_WINDOWS))
		"macOS":
			var res := exe_dir.get_base_dir().path_join("Resources").path_join("voice")
			var a := "arm64" if arch in ["arm64", "aarch64"] else "x86_64"
			out.append(res.path_join(a).path_join("genie-voice").path_join(RUNTIME_NAME_POSIX))
		_:
			out.append(exe_dir.path_join("voice").path_join("genie-voice").path_join(RUNTIME_NAME_POSIX))
	return out


# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

func is_ready() -> bool:
	return phase == "ready"


func get_status() -> Dictionary:
	var done := int(_stt.get("downloaded_bytes", 0))
	var total := int(_stt.get("total_bytes", 0))
	return {
		"phase": phase,
		"mode": mode,
		"message": status_message(phase, _stt, last_error),
		"progress": (float(done) / float(total)) if (phase == "downloading" and total > 0) else -1.0,
		"downloaded_bytes": done,
		"total_bytes": total,
		"error": last_error,
		"can_retry": phase == "error" and mode == "managed",
		"owned": _owned,
		"pid": _pid if _owned else -1,
	}


## Player-facing text for each phase (also shown in the Genie screen and the setup banner).
static func status_message(p: String, stt: Dictionary = {}, error: String = "") -> String:
	match p:
		"starting", "loading":
			return "Preparing voice recognition..."
		"waiting":
			return "Preparing voice recognition... (starts after the Genie model download)"
		"downloading":
			if str(stt.get("state", "")) == "verifying":
				return "Checking the voice model..."
			if str(stt.get("phase", "")) == "waiting_retry":
				# The service could not reach the download server; it retries by itself.
				return "Downloading voice model... no internet connection, retrying in %d s. Typing works meanwhile." % maxi(1, ceili(float(stt.get("retry_in_sec", 0))))
			var done := float(stt.get("downloaded_bytes", 0))
			var total := float(stt.get("total_bytes", 0))
			if total > 0.0:
				return "Downloading voice model... %d%% (%s of %s)" % [int(100.0 * done / total),
					ModelSetupBanner.format_bytes(done), ModelSetupBanner.format_bytes(total)]
			return "Downloading voice model..."
		"ready":
			return "Voice ready."
		"error":
			return "Voice setup failed: %s." % error_text(error)
		"unavailable":
			if error == "voice_runtime_missing":
				return "Voice input is not included in this build. Typing works."
			return "Voice input: local voice service not running (start with Run_Game.bat). Typing works."
		"stopped":
			return "Voice input stopped."
		_:
			return "Voice input is turned off."


static func error_text(code: String) -> String:
	match code:
		"offline":
			return "no internet connection (needed once to download the voice model)"
		"disk_full":
			return "not enough free disk space (about 500 MB needed)"
		"integrity_failed":
			return "the voice model download was damaged"
		"download_failed":
			return "the voice model could not be downloaded"
		"load_failed":
			return "the voice model could not be loaded"
		"start_failed", "start_timeout", "service_stopped":
			return "the voice service could not start"
		"voice_runtime_incomplete":
			return "the voice runtime is incomplete; please re-extract the game"
		_:
			return code.replace("_", " ") if not code.is_empty() else "unknown error"


## "Retry voice setup": restarts the service if needed, otherwise retries the model download.
func retry() -> void:
	if mode != "managed" or _shutting_down:
		if mode == "external":
			_next_poll_ms = 0
		return
	_retry_at_ms = 0
	last_error = ""
	if not _connected:
		_restarts = 0
		if not _busy:
			_start()
		return
	_prepare_sent = false
	_set_phase("loading" if str(_stt.get("state", "")) == "installed" else "downloading")
	_send_prepare()


## The Genie's Qwen download waits while the (smaller) Whisper model downloads, so the two
## never compete for bandwidth and disk. LocalModelManager calls this before an automatic start.
func allows_model_download() -> bool:
	if mode != "managed":
		return true
	match phase:
		"starting":
			return Time.get_ticks_msec() - _start_ms > int(QWEN_GATE_MAX_SEC * 1000.0)
		"downloading":
			return false
	return true


## Stops using the service when the game quits; stops it if this game started it and no other
## game window still uses it. Bounded: never delays quitting by more than a few seconds.
func shutdown() -> void:
	if _shutting_down:
		return
	_shutting_down = true
	_retry_at_ms = 0
	if mode != "managed":
		return
	var remaining := -1
	if _connected and _port > 0:
		var r := await _http.request_json(HTTPClient.METHOD_POST, _url("/clients/detach"),
			{"pid": OS.get_process_id()}, 1.5, _headers())
		if bool(r.get("ok", false)):
			var parsed: Variant = JSON.parse_string(str(r.get("body", "")))
			if parsed is Dictionary:
				remaining = int(parsed.get("clients", -1))
	_http.cancel_all()
	_connected = false
	if _owned and _pid > 0 and remaining <= 0:
		var deadline := Time.get_ticks_msec() + int(SHUTDOWN_WAIT_SEC * 1000.0)
		while OS.is_process_running(_pid) and Time.get_ticks_msec() < deadline:
			await get_tree().create_timer(0.05, true, false, true).timeout
		if OS.is_process_running(_pid):
			OS.kill(_pid) # our own child only, and only after it was asked to stop
	_set_phase("stopped")


# ---------------------------------------------------------------------------
# Start / attach
# ---------------------------------------------------------------------------

func _start() -> void:
	if _busy or _shutting_down:
		return
	_busy = true
	_connected = false
	_prepare_sent = false
	_start_ms = Time.get_ticks_msec()
	_set_phase("starting")
	DirAccess.make_dir_recursive_absolute(data_dir)
	var ok := await _attach_existing()
	if not ok and not _shutting_down:
		ok = await _spawn()
	_busy = false
	if _shutting_down:
		return
	if ok:
		_on_connected()
	else:
		_fail(last_error if not last_error.is_empty() else "start_failed")


## Reuses a service another window of this game already started for this user.
func _attach_existing() -> bool:
	var reg := _read_registry()
	if reg.is_empty():
		return false
	_apply_registry(reg)
	if not await _verify_identity():
		return false
	var r := await _http.request_json(HTTPClient.METHOD_POST, _url("/clients/attach"),
		{"pid": OS.get_process_id()}, 3.0, _headers())
	if not bool(r.get("ok", false)):
		return false
	_owned = false
	_pid = -1
	return true


func _spawn() -> bool:
	for attempt in 3:
		_instance = _random_id()
		var args := PackedStringArray(["--data-dir", data_dir, "--port", "0",
			"--parent-pid", str(OS.get_process_id()), "--instance-id", _instance])
		var pid := OS.create_process(runtime_path, args, false) # no console window
		if pid <= 0:
			last_error = "start_failed"
			return false
		_pid = pid
		_owned = true
		var deadline := Time.get_ticks_msec() + int(START_TIMEOUT_SEC * 1000.0)
		while Time.get_ticks_msec() < deadline and not _shutting_down:
			await get_tree().create_timer(0.2, true, false, true).timeout
			var reg := _read_registry()
			if str(reg.get("instance", "")) == _instance:
				_apply_registry(reg)
				if await _verify_identity():
					return true
			if not OS.is_process_running(pid):
				var code := OS.get_process_exit_code(pid)
				_owned = false
				_pid = -1
				if code == EXIT_ALREADY_RUNNING:
					# Another game window started one a moment ago: use that one.
					await get_tree().create_timer(0.5, true, false, true).timeout
					if await _attach_existing():
						return true
					break # try spawning again
				last_error = "start_failed"
				return false
		if _shutting_down:
			return false
		if _owned and OS.is_process_running(_pid):
			OS.kill(_pid) # never answered in time; it was ours
			_owned = false
			_pid = -1
			last_error = "start_timeout"
			return false
	last_error = "start_failed"
	return false


func _verify_identity() -> bool:
	var r := await _http.request_json(HTTPClient.METHOD_GET, _url("/health"), null, 3.0)
	if not bool(r.get("ok", false)):
		return false
	var parsed: Variant = JSON.parse_string(str(r.get("body", "")))
	if not (parsed is Dictionary):
		return false
	if str(parsed.get("service", "")) != "genie-voice" or str(parsed.get("instance", "")) != _instance:
		return false
	if parsed.get("stt") is Dictionary:
		_stt = parsed["stt"]
	return true


func _on_connected() -> void:
	_connected = true
	_offline_polls = 0
	_ai().configure_voice_service(_url(""), _session, _instance)
	_update_from_stt(_stt)
	_next_poll_ms = 0


func _apply_registry(reg: Dictionary) -> void:
	_port = int(reg.get("port", 0))
	_session = str(reg.get("session", ""))
	_instance = str(reg.get("instance", ""))


func _read_registry() -> Dictionary:
	var path := data_dir.path_join(REGISTRY_FILE)
	if not FileAccess.file_exists(path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (parsed is Dictionary) or str(parsed.get("service", "")) != "genie-voice":
		return {}
	var port := int(parsed.get("port", 0))
	if port <= 0 or port > 65535 or not str(parsed.get("host", "")) in ["127.0.0.1", "::1", "localhost"]:
		return {} # only ever a loopback address
	return parsed


# ---------------------------------------------------------------------------
# Status polling
# ---------------------------------------------------------------------------

func _process(_delta: float) -> void:
	if _shutting_down or mode == "off":
		return
	var now := Time.get_ticks_msec()
	if _retry_at_ms > 0 and now >= _retry_at_ms:
		_retry_at_ms = 0
		retry()
	if _connected and not _busy and now >= _next_poll_ms:
		_poll()


func _poll() -> void:
	_busy = true
	var st: Dictionary = await _ai().check_voice_service()
	_busy = false
	if _shutting_down or str(st.get("state", "")) == "cancelled":
		return
	if str(st.get("state", "")) == "offline":
		_offline_polls += 1
		if mode == "external":
			_set_phase("unavailable")
		elif _offline_polls >= OFFLINE_POLLS_BEFORE_RESTART:
			_connected = false
			if _restarts < MAX_RESTARTS:
				_restarts += 1
				_start()
			else:
				_fail("service_stopped")
			return
	else:
		_offline_polls = 0
		_stt = st
		_update_from_stt(st)
	_next_poll_ms = Time.get_ticks_msec() + int((POLL_SLOW_SEC if phase in ["ready", "error", "unavailable"] else POLL_FAST_SEC) * 1000.0)


func _update_from_stt(st: Dictionary) -> void:
	var s := str(st.get("state", ""))
	match s:
		"ready":
			_retry_count = 0
			last_error = ""
			_set_phase("ready")
		"installed":
			if mode == "managed" and not _prepare_sent:
				_send_prepare() # load it: no network needed
			_set_phase("loading")
		"loading":
			_set_phase("loading")
		"downloading", "verifying":
			_set_phase("downloading")
		"missing":
			if mode != "managed":
				_set_phase("unavailable")
			elif _prepare_sent:
				_set_phase("downloading")
			elif _qwen_downloading() or not auto_prepare:
				_set_phase("waiting") # one big download at a time
			else:
				_send_prepare()
				_set_phase("downloading")
		"error":
			_prepare_sent = false
			_fail(str(st.get("error", "download_failed")))
		"unavailable":
			_fail("voice_runtime_incomplete")
		_:
			pass


func _send_prepare() -> void:
	_prepare_sent = true
	await _http.request_json(HTTPClient.METHOD_POST, _url("/stt/prepare"), {}, 3.0, _headers())


func _qwen_downloading() -> bool:
	var mgr := get_node_or_null("/root/LocalModelManager")
	return mgr != null and str(mgr.get("state")) in ["downloading", "verifying"]


func _fail(code: String) -> void:
	var changed := last_error != code or phase != "error"
	last_error = code
	if changed and code in RETRYABLE_ERRORS and _retry_count < AUTO_RETRY_SEC.size():
		_retry_at_ms = Time.get_ticks_msec() + int(AUTO_RETRY_SEC[_retry_count] * 1000.0)
		_retry_count += 1
	_set_phase("error")


func _set_phase(p: String, error: String = "") -> void:
	if not error.is_empty():
		last_error = error
	var changed := p != phase
	phase = p
	if changed or p == "downloading":
		status_changed.emit(get_status())


func _ai() -> Node:
	return get_node("/root/AIService")


func _url(path: String) -> String:
	return "http://127.0.0.1:%d%s" % [_port, path]


func _headers() -> PackedStringArray:
	return PackedStringArray(["X-Genie-Session: " + _session]) if not _session.is_empty() else PackedStringArray()


static func _random_id() -> String:
	return Crypto.new().generate_random_bytes(12).hex_encode()
