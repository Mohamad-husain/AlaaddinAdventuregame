extends RefCounted
## Tiny HTTP/1.1 file server on 127.0.0.1 for download tests (no internet, no real model).
## Poll it every frame with poll(). Each route has a mode:
##   normal     200 / 206 with Range support
##   no_range   ignores Range (always 200 with the whole file)
##   slow       like normal, but sends `slow_bytes_per_poll` bytes per poll()
##   truncate   announces the full length, then closes halfway
##   silent     accepts the connection and never answers
##   wrong_size announces a Content-Length different from the real file
##   redirect   302 to `location`
##   status     answers with `status` (e.g. 404, 500) and no body

var server := TCPServer.new()
var port := 0
var routes := {} ## path -> {mode, data, location, status}
var log: Array = [] ## [{path, range}]
var slow_bytes_per_poll := 8192
var _conns: Array = []


func start() -> int:
	if server.listen(0, "127.0.0.1") != OK:
		return 0
	port = server.get_local_port()
	return port


func stop() -> void:
	for c in _conns:
		(c["peer"] as StreamPeerTCP).disconnect_from_host()
	_conns.clear()
	server.stop()


func url(path: String) -> String:
	return "http://127.0.0.1:%d%s" % [port, path]


func add_route(path: String, data: PackedByteArray, mode: String = "normal", extra: Dictionary = {}) -> void:
	var r := {"mode": mode, "data": data}
	r.merge(extra, true)
	routes[path] = r


func requests_for(path: String) -> Array:
	return log.filter(func(e): return e["path"] == path)


func poll() -> void:
	while server.is_connection_available():
		var peer := server.take_connection()
		_conns.append({"peer": peer, "buf": PackedByteArray(), "out": PackedByteArray(), "sent": 0, "limit": -1, "stage": "read", "slow": false})
	for c in _conns.duplicate():
		var peer: StreamPeerTCP = c["peer"]
		peer.poll()
		var st := peer.get_status()
		if st != StreamPeerTCP.STATUS_CONNECTED:
			_conns.erase(c)
			continue
		if c["stage"] == "read":
			var avail := peer.get_available_bytes()
			if avail > 0:
				var got: Array = peer.get_partial_data(avail)
				var buf: PackedByteArray = c["buf"] # value type: copy, append, store back
				buf.append_array(got[1])
				c["buf"] = buf
				var text := buf.get_string_from_ascii()
				if text.contains("\r\n\r\n"):
					_respond(c, text)
		elif c["stage"] == "write":
			var out: PackedByteArray = c["out"]
			var limit: int = c["limit"] if c["limit"] >= 0 else out.size()
			var budget := slow_bytes_per_poll if c["slow"] else 256 * 1024
			var end := mini(limit, int(c["sent"]) + budget)
			if int(c["sent"]) < end:
				var res: Array = peer.put_partial_data(out.slice(int(c["sent"]), end))
				if res[0] == OK:
					c["sent"] = int(c["sent"]) + int(res[1])
			if int(c["sent"]) >= limit:
				peer.disconnect_from_host()
				_conns.erase(c)


func _respond(c: Dictionary, request: String) -> void:
	var first := request.split("\r\n")[0]
	var path := first.split(" ")[1] if first.split(" ").size() > 1 else "/"
	var range_header := ""
	for line in request.split("\r\n"):
		if line.to_lower().begins_with("range:"):
			range_header = line.substr(6).strip_edges()
	log.append({"path": path, "range": range_header})
	if not routes.has(path):
		_write(c, "HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n", PackedByteArray())
		return
	var r: Dictionary = routes[path]
	var data: PackedByteArray = r.get("data", PackedByteArray())
	match str(r["mode"]):
		"silent":
			c["stage"] = "silent"
			return
		"redirect":
			_write(c, "HTTP/1.1 302 Found\r\nLocation: %s\r\nContent-Length: 0\r\nConnection: close\r\n\r\n" % str(r["location"]), PackedByteArray())
			return
		"status":
			_write(c, "HTTP/1.1 %d Error\r\nContent-Length: 0\r\nConnection: close\r\n\r\n" % int(r["status"]), PackedByteArray())
			return
	var start := 0
	if not range_header.is_empty() and str(r["mode"]) != "no_range" and range_header.begins_with("bytes="):
		var spec := range_header.substr(6)
		var s := spec.split("-")[0]
		if s.is_valid_int():
			start = int(s)
	if start >= data.size() and start > 0:
		_write(c, "HTTP/1.1 416 Range Not Satisfiable\r\nContent-Range: bytes */%d\r\nContent-Length: 0\r\nConnection: close\r\n\r\n" % data.size(), PackedByteArray())
		return
	var body := data.slice(start)
	var announced := body.size()
	if str(r["mode"]) == "wrong_size":
		announced = body.size() + 12345
	var head := ""
	if start > 0:
		head = "HTTP/1.1 206 Partial Content\r\nContent-Range: bytes %d-%d/%d\r\n" % [start, data.size() - 1, data.size()]
	else:
		head = "HTTP/1.1 200 OK\r\n"
	head += "Content-Type: application/octet-stream\r\nContent-Length: %d\r\nAccept-Ranges: bytes\r\nConnection: close\r\n\r\n" % announced
	_write(c, head, body)
	if str(r["mode"]) == "truncate":
		c["limit"] = head.to_ascii_buffer().size() + body.size() / 2
	c["slow"] = str(r["mode"]) == "slow"


func _write(c: Dictionary, head: String, body: PackedByteArray) -> void:
	var out := head.to_ascii_buffer()
	out.append_array(body)
	c["out"] = out
	c["sent"] = 0
	c["stage"] = "write"
