extends SceneTree
## Local model provisioning tests (LocalModelManager + ModelDownloader).
## Uses a 3 MB fixture served by an in-process HTTP server on 127.0.0.1: the real ~1.1 GB
## model is never downloaded and no external server is contacted. Everything is written to
## user://test_model_provisioning/ and removed afterwards; the player's settings are untouched.
##
## Run: Godot_console --headless --path . --script res://tests/test_model_provisioning.gd

const Server := preload("res://tests/fixtures/local_http_fixture_server.gd")
const Manager := preload("res://autoload/LocalModelManager.gd")
const FIXTURE_SIZE := 3 * 1024 * 1024 + 123

var _passed := 0
var _failed := 0
var _skipped := 0
var srv
var data := PackedByteArray()
var sha := ""
var base := ""
var frames := 0


func _init() -> void:
	create_timer(180.0).timeout.connect(func():
		print("WATCHDOG: provisioning test exceeded 180 s")
		quit(2)
	)
	await process_frame
	print("=== Local model provisioning tests ===")
	base = ProjectSettings.globalize_path("user://test_model_provisioning")
	_rmdir(base)
	DirAccess.make_dir_recursive_absolute(base)
	_make_fixture()
	srv = Server.new()
	_check(srv.start() > 0, "fixture HTTP server listening on 127.0.0.1")
	srv.add_route("/model.gguf", data)
	srv.add_route("/norange.gguf", data, "no_range")
	srv.add_route("/slow.gguf", data, "slow")
	srv.add_route("/truncate.gguf", data, "truncate")
	srv.add_route("/silent.gguf", data, "silent")
	srv.add_route("/wrongsize.gguf", data, "wrong_size")
	srv.add_route("/missing.gguf", PackedByteArray(), "status", {"status": 404})
	srv.add_route("/redirect.gguf", PackedByteArray(), "redirect", {"location": "/model.gguf"})

	await _test_unit_helpers()
	await _test_missing_detection()
	await _test_successful_download()
	await _test_existing_valid_detection()
	await _test_corrupted_existing_model()
	await _test_checksum_rejection()
	await _test_partial_resume()
	await _test_resume_unsupported_restart()
	await _test_cancel_and_retry()
	await _test_duplicate_prevention()
	await _test_offline_and_faq()
	await _test_timeouts_and_errors()
	await _test_space_and_https()
	await _test_real_default_paths()

	srv.stop()
	_rmdir(base)
	print("\nMODEL_PROVISIONING passed=%d failed=%d skipped=%d" % [_passed, _failed, _skipped])
	print("MODEL_PROVISIONING_RESULT=", "PASS" if _failed == 0 else "FAIL")
	quit(0 if _failed == 0 else 1)


func _process(_delta: float) -> bool:
	frames += 1
	if srv != null:
		srv.poll()
	return false


# ---------------------------------------------------------------------------

func _test_unit_helpers() -> void:
	print("[unit] URL parsing, Content-Range, hashing")
	var p := ModelDownloader._parse_url("https://huggingface.co/a/b/c.gguf")
	_check(p["scheme"] == "https" and p["host"] == "huggingface.co" and p["port"] == 443 and p["path"] == "/a/b/c.gguf", "HTTPS URL parsed")
	_check(ModelDownloader._parse_url("ftp://x/y").is_empty(), "non-HTTP URL rejected")
	_check(ModelDownloader._resolve_location("https://a.com/x/y", "/z") == "https://a.com:443/z", "relative redirect resolved")
	_check(ModelDownloader._content_range_start("bytes 100-999/1000") == 100, "Content-Range start parsed")
	var f := base.path_join("hash.bin")
	_write(f, data)
	_check(ModelDownloader.sha256_file(f) == sha, "chunked SHA-256 matches in-memory SHA-256")
	_check(ModelDownloader.has_gguf_magic(f), "GGUF magic detected")
	DirAccess.remove_absolute(f)
	_check(ModelSetupBanner.format_bytes(1117320736) == "1.12 GB" and ModelSetupBanner.format_eta(90) == "2 min left", "size and ETA formatting")
	var d := ModelSetupBanner.describe({"state": "downloading", "downloaded": 500, "total": 1000, "speed_bps": 2e6, "eta_sec": 30})
	_check(str(d["line"]).contains("50%") and str(d["detail"]).contains("2.0 MB/s") and str(d["detail"]).contains("30 s left") and is_equal_approx(float(d["fraction"]), 0.5), "progress text: percent, speed, time left")
	_check(str(ModelSetupBanner.describe({"state": "failed", "error": "checksum_mismatch"})["line"]).contains("integrity"), "failure text explains the checksum error")


func _test_missing_detection() -> void:
	print("[detect] missing model")
	var m := _manager("missing", "/model.gguf")
	var before: int = srv.log.size()
	await m.check_models()
	_check(m.state == "missing" and m.get_model_path().is_empty(), "no file -> state missing, no path")
	_check(srv.log.size() == before, "auto-download off -> no request made")
	_free(m)


func _test_successful_download() -> void:
	print("[download] success, progress, non-blocking")
	var m := _manager("ok", "/slow.gguf")
	srv.slow_bytes_per_poll = 256 * 1024
	var seen := {"progress": false, "ready_path": "", "max_total": 0}
	m.status_changed.connect(func(s):
		if s["state"] == "downloading" and int(s["downloaded"]) > 0:
			seen["progress"] = true
			seen["max_total"] = maxi(int(seen["max_total"]), int(s["total"]))
	)
	m.model_ready.connect(func(p): seen["ready_path"] = p)
	await m.check_models()
	var f0 := frames
	var t0 := Time.get_ticks_msec()
	var r: Dictionary = m.start_download()
	_check(r["ok"], "download started")
	var longest := await _wait_state(m, ["ready", "failed"], 30.0)
	var target: String = m.get_download_target()
	_check(m.state == "ready" and m.get_model_path() == target, "download finished and model is ready (%s)" % m.state)
	_check(ModelDownloader.sha256_file(target) == sha, "downloaded file matches the pinned SHA-256")
	_check(not FileAccess.file_exists(target + ".part") and not FileAccess.file_exists(target + ".lock"), "no .part or .lock left behind")
	_check(seen["progress"] and seen["max_total"] == FIXTURE_SIZE, "progress reported with the correct total size")
	_check(seen["ready_path"] == target, "model_ready emitted with the final path")
	_check(frames - f0 > 5 and longest < 250, "main loop kept running during the download (%d frames, longest frame %d ms, %d ms total)" % [frames - f0, longest, Time.get_ticks_msec() - t0])
	srv.slow_bytes_per_poll = 8192
	_free(m)


func _test_existing_valid_detection() -> void:
	print("[detect] existing valid model, remembered verification")
	var m := _manager("ok", "/model.gguf")
	var states: Array = []
	m.status_changed.connect(func(s): states.append(s["state"]))
	var before: int = srv.log.size()
	await m.check_models()
	_check(m.state == "ready" and srv.log.size() == before, "valid model found again; no request to the server")
	_check(not states.has("verifying"), "second launch skips hashing (verified cache by path+size+mtime)")
	_free(m)
	DirAccess.remove_absolute(base.path_join("ok/verified.cfg"))
	m = _manager("ok", "/model.gguf")
	states = []
	m.status_changed.connect(func(s): states.append(s["state"]))
	await m.check_models()
	_check(m.state == "ready" and states.has("verifying"), "without the cache the file is re-verified by SHA-256, then ready")
	_free(m)


func _test_corrupted_existing_model() -> void:
	print("[detect] corrupted model is not used, kept aside on replacement")
	var dir := base.path_join("corrupt")
	DirAccess.make_dir_recursive_absolute(dir)
	var bad := data.duplicate()
	bad[FIXTURE_SIZE / 2] = (bad[FIXTURE_SIZE / 2] + 1) % 256 # same size, GGUF magic, wrong content
	_write(dir.path_join("model.gguf"), bad)
	var m := _manager("corrupt", "/model.gguf")
	await m.check_models()
	_check(m.state == "missing", "same-size file with a wrong hash is rejected")
	var trunc := data.slice(0, 1000)
	_write(dir.path_join("model.gguf"), trunc)
	await m.check_models()
	_check(m.state == "missing", "wrong-size file is rejected without hashing")
	m.start_download()
	await _wait_state(m, ["ready", "failed"], 30.0)
	_check(m.state == "ready" and ModelDownloader.sha256_file(dir.path_join("model.gguf")) == sha, "replacement downloaded and verified")
	_check(_files(dir).any(func(n): return n.begins_with("model.gguf.invalid-")), "the invalid file was moved aside, not silently deleted")
	_free(m)


func _test_checksum_rejection() -> void:
	print("[download] incorrect checksum")
	var m := _manager("badsum", "/model.gguf")
	m.spec["sha256"] = "0".repeat(64)
	await m.check_models()
	m.start_download()
	await _wait_state(m, ["ready", "failed"], 30.0)
	var target: String = m.get_download_target()
	_check(m.state == "failed" and m.get_status()["error"] == "checksum_mismatch", "checksum mismatch -> failed (checksum_mismatch)")
	_check(not FileAccess.file_exists(target) and not FileAccess.file_exists(target + ".part"), "bad file never promoted; the corrupt .part is removed")
	_check(m.get_model_path().is_empty(), "no model path offered after a failed check")
	_free(m)


func _test_partial_resume() -> void:
	print("[download] resume an interrupted download (HTTP Range)")
	var dir := base.path_join("resume")
	DirAccess.make_dir_recursive_absolute(dir)
	_write(dir.path_join("model.gguf.part"), data.slice(0, 1024 * 1024))
	var m := _manager("resume", "/model.gguf")
	await m.check_models()
	_check(m.get_status()["partial_bytes"] == 1024 * 1024, "status reports the partial bytes waiting to resume")
	var n0: int = srv.requests_for("/model.gguf").size()
	m.start_download()
	await _wait_state(m, ["ready", "failed"], 30.0)
	var reqs: Array = srv.requests_for("/model.gguf").slice(n0)
	_check(reqs.size() == 1 and reqs[0]["range"] == "bytes=1048576-", "Range request sent from the partial size (%s)" % str(reqs))
	_check(m.state == "ready" and ModelDownloader.sha256_file(dir.path_join("model.gguf")) == sha, "resumed file verifies")
	_free(m)

	print("[download] truncated connection keeps the partial file")
	m = _manager("trunc", "/truncate.gguf")
	await m.check_models()
	m.start_download()
	await _wait_state(m, ["failed", "ready"], 30.0)
	var st: Dictionary = m.get_status()
	_check(m.state == "failed" and st["error"] == "connection_lost", "dropped connection -> connection_lost (%s)" % st.get("error"))
	_check(st.has("retry_in_sec") and int(st["partial_bytes"]) > 0, "automatic retry scheduled; partial kept (%d bytes)" % int(st["partial_bytes"]))
	m.cancel_download()
	_check(m.state == "paused", "cancel stops the scheduled retry")
	m.spec["url"] = srv.url("/model.gguf")
	m.start_download()
	await _wait_state(m, ["ready", "failed"], 30.0)
	_check(m.state == "ready", "retry after an interruption resumes and completes")
	_free(m)


func _test_resume_unsupported_restart() -> void:
	print("[download] server without Range support -> safe restart")
	var dir := base.path_join("norange")
	DirAccess.make_dir_recursive_absolute(dir)
	_write(dir.path_join("model.gguf.part"), data.slice(0, 500000))
	var m := _manager("norange", "/norange.gguf")
	await m.check_models()
	m.start_download()
	var restarted := {"v": false}
	m.status_changed.connect(func(s):
		if bool(s.get("restarted", false)):
			restarted["v"] = true
	)
	await _wait_state(m, ["ready", "failed"], 30.0)
	_check(m.state == "ready" and restarted["v"], "200 instead of 206 -> restarted from zero and verified")
	_free(m)


func _test_cancel_and_retry() -> void:
	print("[download] cancel and retry")
	var m := _manager("cancel", "/slow.gguf")
	await m.check_models()
	m.start_download()
	var deadline := Time.get_ticks_msec() + 10000
	while int(m.get_status().get("downloaded", 0)) < 100000 and Time.get_ticks_msec() < deadline:
		await process_frame
	m.cancel_download()
	await _wait_state(m, ["paused", "ready", "failed"], 10.0)
	var target: String = m.get_download_target()
	_check(m.state == "paused" and m.paused_by_user, "cancel -> paused and remembered")
	_check(FileAccess.file_exists(target + ".part") and not FileAccess.file_exists(target), "partial kept, nothing promoted")
	_check(not FileAccess.file_exists(target + ".lock"), "lock released after cancel")
	m.auto_download = true
	await m.check_models()
	_check(m.state == "missing" and m.paused_by_user, "a paused download is not restarted automatically (even with auto-download on)")
	m.auto_download = false
	srv.slow_bytes_per_poll = 256 * 1024
	m.retry()
	await _wait_state(m, ["ready", "failed"], 30.0)
	_check(m.state == "ready" and not m.paused_by_user, "retry resumes and completes")
	srv.slow_bytes_per_poll = 8192
	_free(m)


func _test_duplicate_prevention() -> void:
	print("[download] duplicate downloads are refused")
	var m := _manager("dup", "/slow.gguf")
	await m.check_models()
	_check(m.start_download()["ok"], "first start accepted")
	var second: Dictionary = m.start_download()
	_check(not second["ok"] and second["error"] == "already_running", "second start while running -> already_running")
	m.cancel_download()
	await _wait_state(m, ["paused"], 10.0)
	_free(m)
	if OS.get_name() != "Windows":
		_skip("cross-process lock test uses a Windows helper process")
		return
	var pid := OS.create_process("cmd.exe", ["/c", "ping -n 6 127.0.0.1 >nul"])
	var lock: String = base.path_join("dup/model.gguf.lock")
	_write_text(lock, JSON.stringify({"pid": pid, "heartbeat_unix_ms": int(Time.get_unix_time_from_system() * 1000.0)}))
	m = _manager("dup", "/model.gguf")
	await m.check_models()
	var r: Dictionary = m.start_download()
	_check(not r["ok"] and r["error"] == "download_in_progress_elsewhere", "another live game instance holds the lock -> refused")
	_write_text(lock, JSON.stringify({"pid": pid, "heartbeat_unix_ms": 1000}))
	r = m.start_download()
	_check(r["ok"], "stale lock (no heartbeat) is taken over")
	await _wait_state(m, ["ready", "failed"], 30.0)
	_check(m.state == "ready", "download after taking over a stale lock completes")
	OS.kill(pid)
	_free(m)


func _test_offline_and_faq() -> void:
	print("[offline] no network: clear failure, FAQ still answers")
	var m := _manager("offline", "/model.gguf")
	m.spec["url"] = "http://127.0.0.1:%d/model.gguf" % _closed_port()
	await m.check_models()
	m.start_download()
	await _wait_state(m, ["failed"], 30.0)
	var st: Dictionary = m.get_status()
	_check(m.state == "failed" and st["error"] in ["network_unreachable", "connect_timeout"], "unreachable server -> network failure (%s; Windows reports a refused loopback port as a connect timeout)" % st.get("error"))
	_check(st.has("retry_in_sec"), "transient failure schedules an automatic retry")
	m.cancel_download()
	_free(m)

	var ai: Node = root.get_node("AIService")
	ai.local_model_enabled = true
	ai.rate_limiter.reset()
	ai.cache.clear()
	var real: Node = root.get_node("LocalModelManager")
	var saved_state: String = real.state
	real._set_state("downloading") # simulate a download in progress for the real autoload
	var r: Dictionary = await ai.ask("Tell me about Jafar.")
	_check(r["status"] == "ok" and r["response"]["source"] == "faq", "while the model downloads, the Offline FAQ answers")
	_check(str(r["response"]["meta"].get("local_ai", "")) == "downloading", "FAQ answer records why Local AI was not used")
	_check(AIResponseSchema.describe_source("faq", {}) == "Offline FAQ — non-AI", "FAQ answers are labelled non-AI")
	real._set_state(saved_state)


func _test_timeouts_and_errors() -> void:
	print("[download] timeouts and server errors")
	var m := _manager("silent", "/silent.gguf")
	m.stall_timeout_sec = 1.0
	await m.check_models()
	var t0 := Time.get_ticks_msec()
	m.start_download()
	await _wait_state(m, ["failed"], 15.0)
	_check(m.state == "failed" and m.get_status()["error"] == "stall_timeout" and Time.get_ticks_msec() - t0 < 6000, "silent server -> stall_timeout in ~1 s")
	m.cancel_download()
	_free(m)
	for case in [["/missing.gguf", "http_404"], ["/wrongsize.gguf", "size_mismatch"]]:
		m = _manager("err" + case[1], case[0])
		await m.check_models()
		m.start_download()
		await _wait_state(m, ["failed", "ready"], 15.0)
		_check(m.state == "failed" and m.get_status()["error"] == case[1] and not m.get_status().has("retry_in_sec"), "%s -> %s, no automatic retry" % [case[0], case[1]])
		_free(m)
	m = _manager("redirect", "/redirect.gguf")
	await m.check_models()
	m.start_download()
	await _wait_state(m, ["ready", "failed"], 15.0)
	_check(m.state == "ready", "redirect followed to the real file")
	_free(m)


func _test_space_and_https() -> void:
	print("[download] disk space and HTTPS enforcement")
	var m := _manager("space", "/model.gguf")
	m.space_probe = func(_d): return 1000
	await m.check_models()
	var before: int = srv.log.size()
	m.start_download()
	await _wait_state(m, ["failed"], 10.0)
	_check(m.get_status()["error"] == "insufficient_space" and srv.log.size() == before, "not enough disk space -> insufficient_space, nothing requested")
	_free(m)
	m = _manager("https", "/model.gguf")
	m.allow_insecure_loopback = false
	await m.check_models()
	m.start_download()
	await _wait_state(m, ["failed"], 10.0)
	_check(m.get_status()["error"] == "insecure_url", "plain HTTP is refused outside loopback test mode")
	_free(m)


func _test_real_default_paths() -> void:
	print("[paths] default locations")
	var real: Node = root.get_node("LocalModelManager")
	_check(not real.auto_download, "headless/test runs never start the real 1.1 GB download")
	_check(str(real.MODEL_SPEC["url"]).begins_with("https://huggingface.co/Qwen/") and str(real.MODEL_SPEC["sha256"]).length() == 64 and int(real.MODEL_SPEC["size"]) == 1117320736, "pinned HTTPS URL, SHA-256 and size")
	var cands: Array = real.get_candidates()
	var origins := cands.map(func(c): return c["origin"])
	_check(origins.has("project") and origins.back() == "user", "candidates: project models/ then user://models (editor run)")
	_check(real.get_download_dir() == ProjectSettings.globalize_path("res://models"), "editor runs download into the project's models/ folder")
	_check(not str(real.get_download_dir()).begins_with("res://"), "download path is a real folder, never inside a PCK")


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

func _manager(name: String, route: String) -> Node:
	var m: Node = Manager.new()
	m.name = "TestModelManager_" + name
	root.add_child(m)
	var dir := base.path_join(name)
	DirAccess.make_dir_recursive_absolute(dir)
	m.auto_download = false
	m.paused_by_user = false
	m.allow_insecure_loopback = true
	m.candidate_override = [{"path": dir.path_join("model.gguf"), "origin": "user"}]
	m.download_dir_override = dir
	m.verified_path = dir.path_join("verified.cfg")
	m.spec = {"name": "fixture", "filename": "model.gguf", "url": srv.url(route), "sha256": sha, "size": FIXTURE_SIZE, "license": "test"}
	m.connect_timeout_sec = 5.0
	m.stall_timeout_sec = 5.0
	return m


func _free(m: Node) -> void:
	m.shutdown()
	m.queue_free()


## Waits for one of `states`; returns the longest frame time seen (ms).
func _wait_state(m: Node, states: Array, timeout: float) -> int:
	var deadline := Time.get_ticks_msec() + int(timeout * 1000.0)
	var last := Time.get_ticks_msec()
	var longest := 0
	await process_frame
	while not states.has(m.state) and Time.get_ticks_msec() < deadline:
		await process_frame
		var now := Time.get_ticks_msec()
		longest = maxi(longest, now - last)
		last = now
	return longest


func _make_fixture() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	data.resize(FIXTURE_SIZE)
	for i in FIXTURE_SIZE:
		data[i] = rng.randi() & 0xFF
	data[0] = 0x47; data[1] = 0x47; data[2] = 0x55; data[3] = 0x46 # "GGUF"
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(data)
	sha = ctx.finish().hex_encode()


func _write(path: String, bytes: PackedByteArray) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(bytes)
	f.close()


func _write_text(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


func _files(dir: String) -> Array:
	return Array(DirAccess.get_files_at(dir))


func _rmdir(dir: String) -> void:
	if not DirAccess.dir_exists_absolute(dir):
		return
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(f))
	for d in DirAccess.get_directories_at(dir):
		_rmdir(dir.path_join(d))
	DirAccess.remove_absolute(dir)


func _closed_port() -> int:
	var t := TCPServer.new()
	t.listen(0, "127.0.0.1")
	var p := t.get_local_port()
	t.stop()
	return p


func _check(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
		print("  PASS ", label)
	else:
		_failed += 1
		print("  FAIL ", label)


func _skip(label: String) -> void:
	_skipped += 1
	print("  SKIP ", label)
