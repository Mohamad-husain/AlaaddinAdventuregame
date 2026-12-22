class_name AIHttpClient
extends Node
## Thin async JSON client over Godot's HTTPRequest with timeout, cancellation and
## normalized error codes. Used only for the local voice service on 127.0.0.1; it carries
## no credentials and the game makes no cloud AI requests.
##
## request_json() always resolves to:
##   {ok: bool, status: int, body: String, error: String, retry_after: float}
## error is "" on success, otherwise one of:
##   backend_unavailable, timeout, cancelled, auth_error, rate_limited,
##   invalid_request, upstream_error, server_error, http_<code>

signal _finished(request_key: int, result: Dictionary)

var _next_key: int = 0
var _active: Dictionary = {} # key -> HTTPRequest


func request_json(method: int, url: String, payload: Variant = null, timeout_sec: float = 12.0, extra_headers: PackedStringArray = PackedStringArray()) -> Dictionary:
	_next_key += 1
	var key := _next_key
	var req := HTTPRequest.new()
	req.timeout = timeout_sec
	req.use_threads = false # polled on the main loop; never blocks it and never outlives shutdown
	add_child(req)
	_active[key] = req
	req.request_completed.connect(func(result: int, code: int, headers: PackedStringArray, body: PackedByteArray):
		_finish(key, _to_result(result, code, headers, body))
	)
	var headers := PackedStringArray(["Content-Type: application/json", "Accept: application/json"])
	headers.append_array(extra_headers)
	var body_text := "" if payload == null else JSON.stringify(payload)
	var err := req.request(url, headers, method, body_text)
	if err != OK:
		_finish.call_deferred(key, {"ok": false, "status": 0, "body": "", "error": "backend_unavailable", "retry_after": 0.0})
	while true:
		var args: Array = await _finished
		if int(args[0]) == key:
			return args[1]
	return {}


## Cancels every in-flight request; awaiting callers resolve with error "cancelled".
func cancel_all() -> void:
	for key in _active.keys():
		var req: HTTPRequest = _active[key]
		if is_instance_valid(req):
			req.cancel_request()
		_finish(key, {"ok": false, "status": 0, "body": "", "error": "cancelled", "retry_after": 0.0})


func has_active_requests() -> bool:
	return not _active.is_empty()


func _finish(key: int, result: Dictionary) -> void:
	if not _active.has(key):
		return # already resolved (e.g. cancelled before the response arrived)
	var req: HTTPRequest = _active[key]
	_active.erase(key)
	if is_instance_valid(req):
		req.queue_free()
	_finished.emit(key, result)


static func _to_result(result: int, code: int, headers: PackedStringArray, body: PackedByteArray) -> Dictionary:
	var text := body.get_string_from_utf8()
	var out := {"ok": false, "status": code, "body": text, "error": "", "retry_after": 0.0}
	match result:
		HTTPRequest.RESULT_SUCCESS:
			pass
		HTTPRequest.RESULT_TIMEOUT:
			out["error"] = "timeout"
			return out
		HTTPRequest.RESULT_CANT_CONNECT, HTTPRequest.RESULT_CANT_RESOLVE, HTTPRequest.RESULT_CONNECTION_ERROR, HTTPRequest.RESULT_NO_RESPONSE, HTTPRequest.RESULT_TLS_HANDSHAKE_ERROR:
			out["error"] = "backend_unavailable"
			return out
		_:
			out["error"] = "backend_unavailable"
			return out
	if code >= 200 and code < 300:
		out["ok"] = true
		return out
	for h in headers:
		if h.to_lower().begins_with("retry-after:"):
			out["retry_after"] = float(h.substr(12).strip_edges())
	if code == 401 or code == 403:
		out["error"] = "auth_error"
	elif code == 429:
		out["error"] = "rate_limited"
	elif code == 400 or code == 413 or code == 422:
		out["error"] = "invalid_request"
	elif code == 502 or code == 503 or code == 504:
		out["error"] = "upstream_error"
	elif code >= 500:
		out["error"] = "server_error"
	else:
		out["error"] = "http_%d" % code
	return out
