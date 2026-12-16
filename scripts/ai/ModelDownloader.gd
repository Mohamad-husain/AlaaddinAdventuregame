class_name ModelDownloader
extends RefCounted
## Streams one large file (the GGUF model) to disk on a worker thread, then verifies it.
##
## - HTTPS only (plain HTTP is accepted solely for 127.0.0.1 test fixtures, opt-in).
## - Streams straight into "<final>.part"; memory use stays at one read chunk.
## - Resumes an existing .part with an HTTP Range request when the server answers 206 with
##   the matching Content-Range; restarts from zero when the server ignores Range (200).
## - Follows HTTPS redirects (the Hugging Face resolve URL redirects to its CDN).
## - Checks free disk space, the announced size, and finally the SHA-256 (read back in
##   4 MiB chunks, never the whole file in memory) before an atomic rename to the final name.
##   A different file already at the final name is kept as "<final>.invalid-<time>".
## - Connect and stall timeouts; cancel() is honoured within ~50 ms and keeps the .part
##   so a later start() resumes it.
##
## The owner polls snapshot() from the main thread (nothing here touches the scene tree)
## and calls finish() once the phase is terminal (done | failed | cancelled).

const READ_CHUNK := 256 * 1024
const HASH_CHUNK := 4 * 1024 * 1024
const FLUSH_EVERY := 32 * 1024 * 1024
const USER_AGENT := "AladdinBattleOfAgrabah-ModelSetup/1.0"
## Error codes worth an automatic retry (network hiccups). Everything else needs the player.
const TRANSIENT_ERRORS: Array[String] = ["network_unreachable", "connect_timeout", "stall_timeout", "connection_lost", "server_error", "tls_error"]

var url := ""
var expected_sha256 := ""
var expected_size := 0 ## bytes; 0 = unknown (then only the checksum decides)
var final_path := ""
var partial_path := ""
var allow_insecure_loopback := false ## tests only: allows http://127.0.0.1
var connect_timeout_sec := 20.0
var stall_timeout_sec := 30.0
var max_redirects := 8
var free_space_margin := 64 * 1024 * 1024
## Optional override returning free bytes for the target folder (tests); -1 = unknown.
var space_probe: Callable

var _thread: Thread = null
var _mutex := Mutex.new()
var _cancel := false
var _status := {}


func _init(p_url: String = "", p_sha256: String = "", p_size: int = 0, p_final_path: String = "") -> void:
	url = p_url
	expected_sha256 = p_sha256.to_lower()
	expected_size = p_size
	final_path = p_final_path
	partial_path = p_final_path + ".part" if not p_final_path.is_empty() else ""
	_reset_status()


func start() -> bool:
	if is_running():
		return false
	if _thread != null:
		_thread.wait_to_finish()
	_cancel = false
	_reset_status()
	_update({"phase": "connecting"})
	_thread = Thread.new()
	_thread.start(_worker)
	return true


func cancel() -> void:
	_mutex.lock()
	_cancel = true
	_mutex.unlock()


func is_running() -> bool:
	return _thread != null and _thread.is_alive()


func is_terminal() -> bool:
	return str(snapshot().get("phase", "")) in ["done", "failed", "cancelled", "idle"]


## Joins the worker thread once it has finished. Safe to call repeatedly.
func finish() -> void:
	if _thread != null and not _thread.is_alive():
		_thread.wait_to_finish()
		_thread = null


func snapshot() -> Dictionary:
	_mutex.lock()
	var s := _status.duplicate()
	_mutex.unlock()
	return s


static func is_transient(error_code: String) -> bool:
	return TRANSIENT_ERRORS.has(error_code)


## SHA-256 of a file read in chunks (lowercase hex). "" when the file cannot be read.
## `should_stop` (optional) is polled between chunks; `on_progress(done_bytes)` likewise.
static func sha256_file(path: String, should_stop: Callable = Callable(), on_progress: Callable = Callable()) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	var done := 0
	var length := f.get_length()
	while done < length:
		if should_stop.is_valid() and bool(should_stop.call()):
			return ""
		var buf := f.get_buffer(mini(HASH_CHUNK, length - done))
		if buf.is_empty():
			return ""
		ctx.update(buf)
		done += buf.size()
		if on_progress.is_valid():
			on_progress.call(done)
	return ctx.finish().hex_encode()


## True when the file starts with the GGUF magic bytes (cheap corruption check).
static func has_gguf_magic(path: String) -> bool:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null or f.get_length() < 4:
		return false
	return f.get_buffer(4).get_string_from_ascii() == "GGUF"


# ---------------------------------------------------------------------------
# Worker thread
# ---------------------------------------------------------------------------

func _reset_status() -> void:
	_mutex.lock()
	_status = {
		"phase": "idle", # connecting | downloading | verifying | done | failed | cancelled
		"downloaded": 0,
		"total": expected_size,
		"speed_bps": 0.0,
		"eta_sec": -1.0,
		"verified_bytes": 0,
		"resumed_from": 0,
		"restarted": false,
		"http_status": 0,
		"error": "",
		"error_detail": "",
		"used_range": false,
	}
	_mutex.unlock()


func _update(values: Dictionary) -> void:
	_mutex.lock()
	_status.merge(values, true)
	_mutex.unlock()


func _cancelled() -> bool:
	_mutex.lock()
	var c := _cancel
	_mutex.unlock()
	return c


func _fail(code: String, detail: String = "") -> void:
	_update({"phase": "failed", "error": code, "error_detail": detail, "speed_bps": 0.0, "eta_sec": -1.0})


func _worker() -> void:
	if final_path.is_empty() or url.is_empty():
		_fail("invalid_config")
		return
	var dir := final_path.get_base_dir()
	if DirAccess.make_dir_recursive_absolute(dir) != OK and not DirAccess.dir_exists_absolute(dir):
		_fail("target_not_writable", dir)
		return

	var offset := 0
	if FileAccess.file_exists(partial_path):
		offset = _file_size(partial_path)
		if expected_size > 0 and offset > expected_size:
			DirAccess.remove_absolute(partial_path)
			offset = 0
	_update({"resumed_from": offset, "downloaded": offset})

	if expected_size <= 0 or offset < expected_size:
		var need := (expected_size - offset if expected_size > 0 else 0) + free_space_margin
		var free := _free_space(dir)
		if free >= 0 and free < need:
			_fail("insufficient_space", "%d bytes free, %d needed" % [free, need])
			return
		var result := _download(offset)
		if result != "ok":
			return # status already set (failed or cancelled)

	_verify_and_promote()


func _download(offset: int) -> String:
	var current_url := url
	var redirects := 0
	var range_attempts := 0
	while true:
		if _cancelled():
			_update({"phase": "cancelled"})
			return "cancelled"
		var parts := _parse_url(current_url)
		if parts.is_empty():
			_fail("invalid_url", current_url)
			return "failed"
		if parts["scheme"] != "https" and not (allow_insecure_loopback and parts["host"] in ["127.0.0.1", "localhost"]):
			_fail("insecure_url", "only HTTPS downloads are allowed")
			return "failed"

		var http := HTTPClient.new()
		http.read_chunk_size = READ_CHUNK
		var tls: TLSOptions = TLSOptions.client() if parts["scheme"] == "https" else null
		var err := http.connect_to_host(parts["host"], parts["port"], tls)
		if err != OK:
			_fail("network_unreachable", "connect error %d" % err)
			return "failed"
		var conn := _wait_status(http, [HTTPClient.STATUS_RESOLVING, HTTPClient.STATUS_CONNECTING], connect_timeout_sec)
		if conn != "ok":
			http.close()
			return conn
		if http.get_status() != HTTPClient.STATUS_CONNECTED:
			var st := http.get_status()
			http.close()
			_fail("tls_error" if st == HTTPClient.STATUS_TLS_HANDSHAKE_ERROR else "network_unreachable", "status %d" % st)
			return "failed"

		var headers := PackedStringArray(["User-Agent: " + USER_AGENT, "Accept: */*", "Accept-Encoding: identity"])
		if offset > 0:
			headers.append("Range: bytes=%d-" % offset)
			_update({"used_range": true})
		err = http.request(HTTPClient.METHOD_GET, parts["path"], headers)
		if err != OK:
			http.close()
			_fail("network_unreachable", "request error %d" % err)
			return "failed"
		var req := _wait_status(http, [HTTPClient.STATUS_REQUESTING], stall_timeout_sec)
		if req != "ok":
			http.close()
			return req
		if not http.has_response():
			http.close()
			_fail("connection_lost", "no response")
			return "failed"

		var code := http.get_response_code()
		var rh := http.get_response_headers_as_dictionary()
		var h := {}
		for k in rh.keys():
			h[str(k).to_lower()] = str(rh[k])
		_update({"http_status": code})

		if code in [301, 302, 303, 307, 308]:
			http.close()
			redirects += 1
			if redirects > max_redirects or not h.has("location"):
				_fail("too_many_redirects" if redirects > max_redirects else "bad_redirect")
				return "failed"
			current_url = _resolve_location(current_url, h["location"])
			continue

		if code == 416:
			http.close()
			# Range not satisfiable: the .part is complete or stale. Let verification decide
			# when it is already the expected size, otherwise start over once.
			if expected_size > 0 and offset == expected_size:
				return "ok"
			range_attempts += 1
			if range_attempts > 1:
				_fail("http_416")
				return "failed"
			DirAccess.remove_absolute(partial_path)
			offset = 0
			_update({"restarted": true, "downloaded": 0})
			continue

		var append := false
		if code == 206:
			var cr := h.get("content-range", "") as String
			var start_byte := _content_range_start(cr)
			if start_byte != offset:
				http.close()
				range_attempts += 1
				if range_attempts > 1:
					_fail("bad_content_range", cr)
					return "failed"
				DirAccess.remove_absolute(partial_path)
				offset = 0
				_update({"restarted": true, "downloaded": 0})
				continue
			append = true
		elif code == 200:
			if offset > 0:
				_update({"restarted": true}) # server ignored Range: safe restart from zero
			offset = 0
		elif code >= 500:
			http.close()
			_fail("server_error", "HTTP %d" % code)
			return "failed"
		else:
			http.close()
			_fail("http_%d" % code)
			return "failed"

		var body_len := int(h.get("content-length", "-1")) if str(h.get("content-length", "")).is_valid_int() else -1
		var total := offset + body_len if body_len >= 0 else expected_size
		if expected_size > 0 and body_len >= 0 and total != expected_size:
			http.close()
			_fail("size_mismatch", "server announced %d bytes, expected %d" % [total, expected_size])
			return "failed"
		_update({"total": total if total > 0 else expected_size, "downloaded": offset})
		var r := _stream_body(http, offset, append, body_len)
		http.close()
		return r
	return "failed"


func _stream_body(http: HTTPClient, offset: int, append: bool, body_len: int) -> String:
	var f: FileAccess
	if append and FileAccess.file_exists(partial_path):
		f = FileAccess.open(partial_path, FileAccess.READ_WRITE)
		if f != null:
			f.seek_end()
	else:
		f = FileAccess.open(partial_path, FileAccess.WRITE)
	if f == null:
		_fail("target_not_writable", partial_path)
		return "failed"

	var downloaded := offset
	var received := 0
	var since_flush := 0
	var last_data := Time.get_ticks_msec()
	var samples: Array = [[Time.get_ticks_msec(), downloaded]]
	var last_report := 0
	_update({"phase": "downloading"})
	while http.get_status() == HTTPClient.STATUS_BODY:
		if _cancelled():
			f.close()
			_update({"phase": "cancelled", "downloaded": downloaded, "speed_bps": 0.0, "eta_sec": -1.0})
			return "cancelled"
		http.poll()
		var chunk := http.read_response_body_chunk()
		var now := Time.get_ticks_msec()
		if chunk.is_empty():
			if now - last_data > int(stall_timeout_sec * 1000.0):
				f.close()
				_fail("stall_timeout", "no data for %.0f s" % stall_timeout_sec)
				return "failed"
			OS.delay_usec(2000)
			continue
		last_data = now
		f.store_buffer(chunk)
		downloaded += chunk.size()
		received += chunk.size()
		since_flush += chunk.size()
		if since_flush >= FLUSH_EVERY:
			f.flush()
			since_flush = 0
		if expected_size > 0 and downloaded > expected_size:
			f.close()
			DirAccess.remove_absolute(partial_path)
			_fail("size_mismatch", "received more than the expected %d bytes" % expected_size)
			return "failed"
		if now - last_report >= 200:
			last_report = now
			samples.append([now, downloaded])
			while samples.size() > 2 and now - int(samples[0][0]) > 5000:
				samples.pop_front()
			var span := (now - int(samples[0][0])) / 1000.0
			var speed := (downloaded - int(samples[0][1])) / span if span >= 1.0 else 0.0
			var total := int(snapshot().get("total", 0))
			var eta := (total - downloaded) / speed if speed > 0.0 and total > 0 else -1.0
			_update({"downloaded": downloaded, "speed_bps": speed, "eta_sec": eta})
	f.flush()
	f.close()
	_update({"downloaded": downloaded, "speed_bps": 0.0, "eta_sec": -1.0})
	if body_len >= 0 and received < body_len:
		_fail("connection_lost", "received %d of %d bytes" % [received, body_len])
		return "failed"
	if expected_size > 0 and downloaded < expected_size:
		_fail("connection_lost", "file incomplete (%d of %d bytes)" % [downloaded, expected_size])
		return "failed"
	return "ok"


func _verify_and_promote() -> void:
	_update({"phase": "verifying", "verified_bytes": 0, "speed_bps": 0.0, "eta_sec": -1.0})
	var size := _file_size(partial_path)
	if expected_size > 0 and size != expected_size:
		DirAccess.remove_absolute(partial_path)
		_fail("size_mismatch", "downloaded %d bytes, expected %d" % [size, expected_size])
		return
	var digest := sha256_file(partial_path, _cancelled, func(done: int): _update({"verified_bytes": done}))
	if _cancelled():
		_update({"phase": "cancelled"})
		return
	if digest.is_empty():
		_fail("verify_read_error", partial_path)
		return
	if not expected_sha256.is_empty() and digest != expected_sha256:
		# A corrupted download cannot be resumed: discard it so the retry starts clean.
		DirAccess.remove_absolute(partial_path)
		_fail("checksum_mismatch", "got " + digest)
		return
	if FileAccess.file_exists(final_path):
		var backup := "%s.invalid-%d" % [final_path, int(Time.get_unix_time_from_system())]
		if DirAccess.rename_absolute(final_path, backup) != OK:
			_fail("promote_failed", "could not move the old file aside")
			return
	if DirAccess.rename_absolute(partial_path, final_path) != OK:
		_fail("promote_failed", final_path)
		return
	_update({"phase": "done", "sha256": digest, "downloaded": size})


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

func _wait_status(http: HTTPClient, waiting: Array, timeout_sec: float) -> String:
	var deadline := Time.get_ticks_msec() + int(timeout_sec * 1000.0)
	while http.get_status() in waiting:
		if _cancelled():
			_update({"phase": "cancelled"})
			return "cancelled"
		if Time.get_ticks_msec() > deadline:
			_fail("connect_timeout" if waiting.has(HTTPClient.STATUS_CONNECTING) else "stall_timeout")
			return "failed"
		http.poll()
		OS.delay_usec(5000)
	var st := http.get_status()
	if st in [HTTPClient.STATUS_CANT_RESOLVE, HTTPClient.STATUS_CANT_CONNECT, HTTPClient.STATUS_CONNECTION_ERROR]:
		_fail("network_unreachable", "status %d" % st)
		return "failed"
	if st == HTTPClient.STATUS_TLS_HANDSHAKE_ERROR:
		_fail("tls_error")
		return "failed"
	return "ok"


func _free_space(dir: String) -> int:
	if space_probe.is_valid():
		return int(space_probe.call(dir))
	var d := DirAccess.open(dir)
	if d == null:
		return -1
	return d.get_space_left()


static func _file_size(path: String) -> int:
	var f := FileAccess.open(path, FileAccess.READ)
	return f.get_length() if f != null else 0


static func _content_range_start(header: String) -> int:
	# "bytes 100-999/1000"
	var h := header.strip_edges().to_lower()
	if not h.begins_with("bytes "):
		return -1
	var dash := h.find("-")
	if dash < 0:
		return -1
	var s := h.substr(6, dash - 6).strip_edges()
	return int(s) if s.is_valid_int() else -1


## {scheme, host, port, path} or {} when the URL is not http(s).
static func _parse_url(u: String) -> Dictionary:
	var scheme := ""
	var rest := ""
	if u.begins_with("https://"):
		scheme = "https"
		rest = u.substr(8)
	elif u.begins_with("http://"):
		scheme = "http"
		rest = u.substr(7)
	else:
		return {}
	var slash := rest.find("/")
	var hostport := rest if slash < 0 else rest.substr(0, slash)
	var path := "/" if slash < 0 else rest.substr(slash)
	var host := hostport
	var port := 443 if scheme == "https" else 80
	var colon := hostport.rfind(":")
	if colon > 0 and hostport.substr(colon + 1).is_valid_int():
		host = hostport.substr(0, colon)
		port = int(hostport.substr(colon + 1))
	if host.is_empty():
		return {}
	return {"scheme": scheme, "host": host, "port": port, "path": path}


static func _resolve_location(base: String, location: String) -> String:
	if location.begins_with("http://") or location.begins_with("https://"):
		return location
	var p := _parse_url(base)
	if p.is_empty():
		return location
	var origin := "%s://%s:%d" % [p["scheme"], p["host"], p["port"]]
	if location.begins_with("/"):
		return origin + location
	var base_path: String = p["path"].get_base_dir()
	return origin + base_path.path_join(location)
