extends Node
## Finds, verifies and (when missing) downloads the Genie's local GGUF model.
##
## Lookup order (first valid file wins, nothing is copied or downloaded twice):
##   1. Settings "custom model path" (player's choice; used as-is, labelled custom)
##   2. <game folder>/models/<file>   (offline distribution ZIP next to the .exe)
##   3. <project>/models/<file>       (running from the project / editor)
##   4. user://models/<file>          (writable cache used by exported builds)
## A file counts as valid when its size and SHA-256 match the pinned values below. The full
## hash runs once on a worker thread; afterwards path + size + modified time are remembered in
## user://ai_models/verified_models.cfg so later launches start instantly and need no network.
##
## When no valid file exists the pinned file is downloaded (ModelDownloader: HTTPS, resumable,
## checksum-verified, atomic rename) into the project's models/ folder when it is writable and
## the game runs from source, otherwise into user://models (never into the read-only PCK).
## Only this public file is fetched; no prompts, chats or audio ever leave the computer.

signal status_changed(status: Dictionary)
signal model_ready(path: String)

## Pinned model: Qwen2.5-1.5B-Instruct, Q4_K_M GGUF, from the official Qwen repository at a
## fixed commit. Apache-2.0. Size and SHA-256 come from the Hugging Face file metadata and were
## checked against the copy used during development.
const MODEL_SPEC := {
	"name": "Qwen2.5-1.5B-Instruct (Q4_K_M)",
	"filename": "qwen2.5-1.5b-instruct-q4_k_m.gguf",
	"url": "https://huggingface.co/Qwen/Qwen2.5-1.5B-Instruct-GGUF/resolve/a615a81362316d7b9f5a7a9c4313adfdf9b54588/qwen2.5-1.5b-instruct-q4_k_m.gguf",
	"sha256": "6a1a2eb6d15622bf3c96857206351ba97e1af16c30d7a74ee38970e434e9407e",
	"size": 1117320736,
	"license": "Apache-2.0",
}
const SETTINGS_PATH := "user://ai_settings.cfg"
const VERIFIED_PATH := "user://ai_models/verified_models.cfg"
const LOCK_STALE_MS := 20000
const RETRY_DELAYS_SEC: Array[float] = [5.0, 15.0, 45.0]

## States: unchecked | checking | verifying | missing | downloading | paused | failed | ready
var state := "unchecked"
## Downloads start by themselves on a normal launch; off in headless runs and tests.
var auto_download := true
## Set when the player pressed Cancel: no automatic restart until they press Download/Resume.
var paused_by_user := false

var spec: Dictionary = MODEL_SPEC.duplicate()
## Overrides for tests: candidate list, download folder, verified-cache file.
var candidate_override: Array = []
var download_dir_override := ""
var verified_path := VERIFIED_PATH
var allow_insecure_loopback := false
var space_probe: Callable
var connect_timeout_sec := 20.0
var stall_timeout_sec := 30.0
## Optional check before an automatic (not player-started) download: VoiceRuntime sets it so
## the Genie model waits while the smaller voice model downloads (one big download at a time).
var download_gate: Callable
var _gate_waiting := false

var _model_path := ""
var _model_origin := "" # custom | distribution | project | user
var _status := {}
var _downloader: ModelDownloader = null
var _verify_thread: Thread = null
var _verify_result := {}
var _verify_mutex := Mutex.new()
var _verify_cancel := false
var _retry_count := 0
var _retry_at_ms := 0
var _lock_path := ""
var _last_heartbeat_ms := 0
var _last_emit_ms := 0
var _banner: Node = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_load_settings()
	var args := OS.get_cmdline_user_args()
	if DisplayServer.get_name() == "headless" or "--no-model-download" in args or OS.get_environment("ALADDIN_NO_MODEL_DOWNLOAD") == "1":
		auto_download = false
	_set_state("unchecked")
	if DisplayServer.get_name() != "headless":
		_banner = ModelSetupBanner.new()
		_banner.name = "ModelSetupBanner"
		add_child(_banner)
		# Normal launch: look for the model right away (fast after the first verification).
		check_models.call_deferred()


func _exit_tree() -> void:
	shutdown()


## Stops background work (download or verification) and releases the lock. Keeps the .part.
func shutdown() -> void:
	if _downloader != null:
		_downloader.cancel()
		while _downloader.is_running():
			OS.delay_msec(10)
		_downloader.finish()
		_downloader = null
	_verify_mutex.lock()
	_verify_cancel = true
	_verify_mutex.unlock()
	if _verify_thread != null:
		_verify_thread.wait_to_finish()
		_verify_thread = null
	_release_lock()


# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

func get_status() -> Dictionary:
	return _status.duplicate()


func is_ready() -> bool:
	return state == "ready" and not _model_path.is_empty()


## Path of a verified (or player-chosen) model, "" while none is ready.
func get_model_path() -> String:
	return _model_path if state == "ready" else ""


func is_busy() -> bool:
	return state in ["checking", "verifying", "downloading"]


## Folder that receives a download: the project's models/ when running from source and
## writable, otherwise user://models.
func get_download_dir() -> String:
	if not download_dir_override.is_empty():
		return download_dir_override
	if not OS.has_feature("template"):
		var project_models := ProjectSettings.globalize_path("res://models")
		if _dir_writable(project_models):
			return project_models
	return ProjectSettings.globalize_path("user://models")


func get_download_target() -> String:
	return get_download_dir().path_join(str(spec["filename"]))


## Every place a model may already be, in priority order: [{path, origin}].
func get_candidates() -> Array:
	if not candidate_override.is_empty():
		return candidate_override.duplicate(true)
	var out: Array = []
	var custom := ""
	var sm := get_node_or_null("/root/SettingsManager")
	if sm != null:
		custom = str(sm.get("custom_model_path")).strip_edges()
	if not custom.is_empty():
		out.append({"path": ProjectSettings.globalize_path(custom) if custom.contains("://") else custom, "origin": "custom"})
	var fname := str(spec["filename"])
	var exe_dir := OS.get_executable_path().get_base_dir()
	if OS.has_feature("template") and not exe_dir.is_empty():
		out.append({"path": exe_dir.path_join("models").path_join(fname), "origin": "distribution"})
		out.append({"path": exe_dir.path_join(fname), "origin": "distribution"})
	if not OS.has_feature("template"):
		out.append({"path": ProjectSettings.globalize_path("res://models").path_join(fname), "origin": "project"})
	out.append({"path": ProjectSettings.globalize_path("user://models").path_join(fname), "origin": "user"})
	return out


## Looks for a valid model. Emits model_ready when one is found; otherwise reports "missing"
## and starts the automatic download when allowed. Await it to know the outcome.
func check_models() -> void:
	if is_busy():
		while is_busy() and state != "downloading":
			await get_tree().process_frame
		return
	_set_state("checking")
	var to_hash: Array = []
	for c in get_candidates():
		var p := str(c["path"])
		if not FileAccess.file_exists(p):
			continue
		if str(c["origin"]) == "custom":
			# The player picked this file on purpose: trust it, but say it is unverified.
			if ModelDownloader.has_gguf_magic(p):
				_accept(p, "custom")
				return
			continue
		if int(spec["size"]) > 0 and _size_of(p) != int(spec["size"]):
			continue
		if not ModelDownloader.has_gguf_magic(p):
			continue
		if _is_remembered_valid(p):
			_accept(p, str(c["origin"]))
			return
		to_hash.append(c)

	for c in to_hash:
		var ok := await _verify_async(str(c["path"]))
		if ok:
			_remember_valid(str(c["path"]))
			_accept(str(c["path"]), str(c["origin"]))
			return
		if state == "unchecked":
			return # shut down meanwhile

	_model_path = ""
	_set_state("missing")
	if auto_download and not paused_by_user:
		_auto_start()


## Starts (or resumes) the download. Returns {ok, error}. Safe to call repeatedly: a second
## call while one runs, or while another game instance downloads, is refused.
func start_download(manual: bool = true) -> Dictionary:
	if state == "ready":
		return {"ok": false, "error": "already_installed"}
	if state in ["downloading", "verifying", "checking"]:
		return {"ok": false, "error": "already_running"}
	if manual:
		paused_by_user = false
		_retry_count = 0
		_save_settings()
	_gate_waiting = false
	var target := get_download_target()
	if not _acquire_lock(target):
		_set_state("failed", {"error": "download_in_progress_elsewhere"})
		return {"ok": false, "error": "download_in_progress_elsewhere"}
	_downloader = ModelDownloader.new(str(spec["url"]), str(spec["sha256"]), int(spec["size"]), target)
	_downloader.allow_insecure_loopback = allow_insecure_loopback
	_downloader.connect_timeout_sec = connect_timeout_sec
	_downloader.stall_timeout_sec = stall_timeout_sec
	if space_probe.is_valid():
		_downloader.space_probe = space_probe
	_downloader.start()
	_retry_at_ms = 0
	_set_state("downloading", {"target": target})
	return {"ok": true, "error": ""}


## Stops the download, keeps the partial file for a later resume, and remembers the choice.
func cancel_download() -> void:
	_retry_at_ms = 0
	if _downloader != null and _downloader.is_running():
		paused_by_user = true
		_save_settings()
		_downloader.cancel()
	elif state in ["failed", "missing"]:
		paused_by_user = true
		_save_settings()
		_set_state("paused")


func retry() -> Dictionary:
	return start_download(true)


## Bytes of an interrupted download waiting to be resumed (0 when none).
func get_partial_bytes() -> int:
	var p := get_download_target() + ".part"
	return _size_of(p) if FileAccess.file_exists(p) else 0


# ---------------------------------------------------------------------------
# Polling
# ---------------------------------------------------------------------------

## An automatic start: waits (state stays missing/failed, "waiting_for" set) while the gate is closed.
func _auto_start() -> void:
	if not _gate_open():
		_gate_waiting = true
		_set_state(state, {"waiting_for": "voice_model"})
		return
	_gate_waiting = false
	start_download(false)


func _gate_open() -> bool:
	return not download_gate.is_valid() or bool(download_gate.call())


func _process(_delta: float) -> void:
	if _gate_waiting and _gate_open():
		_gate_waiting = false
		if state in ["missing", "failed"] and not paused_by_user:
			start_download(false)
	if _retry_at_ms > 0 and Time.get_ticks_msec() >= _retry_at_ms:
		_retry_at_ms = 0
		_auto_start()
	if _downloader == null:
		return
	var s := _downloader.snapshot()
	var phase := str(s.get("phase", ""))
	var now := Time.get_ticks_msec()
	if now - _last_heartbeat_ms > 5000:
		_write_lock()
	if phase in ["connecting", "downloading", "verifying"]:
		var st := "verifying" if phase == "verifying" else "downloading"
		if st != state or now - _last_emit_ms >= 200:
			_set_state(st, _progress_fields(s))
		return
	# Terminal phase
	_downloader.finish()
	_downloader = null
	_release_lock()
	match phase:
		"done":
			var target := get_download_target()
			_remember_valid(target)
			_retry_count = 0
			_accept(target, "user" if target.begins_with(ProjectSettings.globalize_path("user://")) else "project")
		"cancelled":
			_set_state("paused", _progress_fields(s))
		_:
			var code := str(s.get("error", "unknown"))
			var fields := _progress_fields(s)
			fields["error"] = code
			fields["error_detail"] = str(s.get("error_detail", ""))
			if ModelDownloader.is_transient(code) and _retry_count < RETRY_DELAYS_SEC.size() and not paused_by_user:
				var delay: float = RETRY_DELAYS_SEC[_retry_count]
				_retry_count += 1
				_retry_at_ms = Time.get_ticks_msec() + int(delay * 1000.0)
				fields["retry_in_sec"] = delay
				fields["retry_attempt"] = _retry_count
			_set_state("failed", fields)


func _progress_fields(s: Dictionary) -> Dictionary:
	return {
		"downloaded": int(s.get("downloaded", 0)),
		"total": int(s.get("total", spec["size"])),
		"speed_bps": float(s.get("speed_bps", 0.0)),
		"eta_sec": float(s.get("eta_sec", -1.0)),
		"verified_bytes": int(s.get("verified_bytes", 0)),
		"resumed_from": int(s.get("resumed_from", 0)),
		"restarted": bool(s.get("restarted", false)),
	}


# ---------------------------------------------------------------------------
# Internals
# ---------------------------------------------------------------------------

func _accept(path: String, origin: String) -> void:
	_model_path = path
	_model_origin = origin
	_set_state("ready", {"path": path, "origin": origin, "verified": origin != "custom"})
	model_ready.emit(path)


func _set_state(new_state: String, extra: Dictionary = {}) -> void:
	state = new_state
	_last_emit_ms = Time.get_ticks_msec()
	var s := {
		"state": new_state,
		"model_name": str(spec["name"]),
		"filename": str(spec["filename"]),
		"total": int(spec["size"]),
		"downloaded": 0,
		"path": _model_path if new_state == "ready" else "",
		"origin": _model_origin if new_state == "ready" else "",
		"paused_by_user": paused_by_user,
		"partial_bytes": 0,
	}
	if new_state in ["missing", "paused", "failed"]:
		s["partial_bytes"] = get_partial_bytes()
		s["downloaded"] = s["partial_bytes"]
	s.merge(extra, true)
	_status = s
	status_changed.emit(s.duplicate())


func _verify_async(path: String) -> bool:
	_set_state("verifying", {"path_checking": path, "verified_bytes": 0, "total": _size_of(path)})
	_verify_mutex.lock()
	_verify_result = {}
	_verify_cancel = false
	_verify_mutex.unlock()
	_verify_thread = Thread.new()
	_verify_thread.start(_verify_worker.bind(path))
	while true:
		await get_tree().process_frame
		_verify_mutex.lock()
		var r := _verify_result.duplicate()
		_verify_mutex.unlock()
		if bool(r.get("done", false)):
			break
		if Time.get_ticks_msec() - _last_emit_ms >= 200:
			_set_state("verifying", {"path_checking": path, "verified_bytes": int(r.get("progress", 0)), "total": _size_of(path)})
	if _verify_thread != null:
		_verify_thread.wait_to_finish()
		_verify_thread = null
	var digest := str(_verify_result.get("digest", ""))
	return not digest.is_empty() and digest == str(spec["sha256"]).to_lower()


func _verify_worker(path: String) -> void:
	var digest := ModelDownloader.sha256_file(path, _verify_should_stop, _verify_progress)
	_verify_mutex.lock()
	_verify_result["digest"] = digest
	_verify_result["done"] = true
	_verify_mutex.unlock()


func _verify_should_stop() -> bool:
	_verify_mutex.lock()
	var c := _verify_cancel
	_verify_mutex.unlock()
	return c


func _verify_progress(done: int) -> void:
	_verify_mutex.lock()
	_verify_result["progress"] = done
	_verify_mutex.unlock()


func _is_remembered_valid(path: String) -> bool:
	var cfg := ConfigFile.new()
	if cfg.load(verified_path) != OK:
		return false
	var key := path.md5_text()
	return str(cfg.get_value(key, "path", "")) == path \
		and int(cfg.get_value(key, "size", -1)) == _size_of(path) \
		and int(cfg.get_value(key, "mtime", -1)) == int(FileAccess.get_modified_time(path)) \
		and str(cfg.get_value(key, "sha256", "")) == str(spec["sha256"]).to_lower()


func _remember_valid(path: String) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(verified_path.get_base_dir()))
	var cfg := ConfigFile.new()
	cfg.load(verified_path)
	var key := path.md5_text()
	cfg.set_value(key, "path", path)
	cfg.set_value(key, "size", _size_of(path))
	cfg.set_value(key, "mtime", int(FileAccess.get_modified_time(path)))
	cfg.set_value(key, "sha256", str(spec["sha256"]).to_lower())
	cfg.save(verified_path)


## Cross-process guard: one "<target>.lock" file with the owner's pid and a heartbeat.
## A lock whose owner is gone or silent for LOCK_STALE_MS is taken over.
func _acquire_lock(target: String) -> bool:
	DirAccess.make_dir_recursive_absolute(target.get_base_dir())
	var lock := target + ".lock"
	if FileAccess.file_exists(lock):
		var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(lock))
		if data is Dictionary:
			var pid := int(data.get("pid", 0))
			var beat := int(data.get("heartbeat_unix_ms", 0))
			var fresh := int(Time.get_unix_time_from_system() * 1000.0) - beat < LOCK_STALE_MS
			if pid != OS.get_process_id() and fresh and OS.is_process_running(pid):
				return false
	_lock_path = lock
	_write_lock()
	return true


func _write_lock() -> void:
	if _lock_path.is_empty():
		return
	_last_heartbeat_ms = Time.get_ticks_msec()
	var f := FileAccess.open(_lock_path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"pid": OS.get_process_id(), "heartbeat_unix_ms": int(Time.get_unix_time_from_system() * 1000.0)}))


func _release_lock() -> void:
	if not _lock_path.is_empty() and FileAccess.file_exists(_lock_path):
		DirAccess.remove_absolute(_lock_path)
	_lock_path = ""


func _load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) != OK:
		return
	auto_download = bool(cfg.get_value("model", "auto_download", auto_download))
	paused_by_user = bool(cfg.get_value("model", "paused_by_user", paused_by_user))


func _save_settings() -> void:
	if not candidate_override.is_empty():
		return # tests never write the player's settings
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	cfg.set_value("model", "paused_by_user", paused_by_user)
	cfg.save(SETTINGS_PATH)


static func _size_of(path: String) -> int:
	var f := FileAccess.open(path, FileAccess.READ)
	return f.get_length() if f != null else -1


static func _dir_writable(dir: String) -> bool:
	if DirAccess.make_dir_recursive_absolute(dir) != OK and not DirAccess.dir_exists_absolute(dir):
		return false
	var probe := dir.path_join(".write_probe")
	var f := FileAccess.open(probe, FileAccess.WRITE)
	if f == null:
		return false
	f.close()
	DirAccess.remove_absolute(probe)
	return true
