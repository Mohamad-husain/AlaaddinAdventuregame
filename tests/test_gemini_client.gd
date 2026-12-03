extends SceneTree
## Client-side Gemini handling, tested against a tiny local HTTP stub that answers like the
## backend does with GENIE_PROVIDER=gemini. No real backend, key or network is used.
##
## Run: Godot_console --headless --path . --script res://tests/test_gemini_client.gd

var ai: Node
var _passed := 0
var _failed := 0
var _server := TCPServer.new()
var _peers: Array = []
## What the stub returns: {"health": [code, body], "chat": [code, body, extra_headers]}
var _routes := {}
var _chat_hits := 0


func _init() -> void:
	create_timer(90.0).timeout.connect(func():
		print("WATCHDOG: Gemini client test exceeded 90 s")
		quit(2)
	)
	await process_frame
	ai = root.get_node("AIService")
	_server.listen(0, "127.0.0.1")
	var url := "http://127.0.0.1:%d" % _server.get_local_port()
	_serve_forever()

	var saved_url: String = ai.backend_url
	ai.backend_url = url
	ai.provider_mode = "online" # set directly: never overwrite saved settings
	ai.local_model_enabled = false

	print("[labels] real Gemini answers are named; others keep their labels")
	var meta := {"provider": "gemini", "model": "gemini-3.5-flash-lite"}
	_check(AIResponseSchema.describe_source("online", meta) == "Online AI — Google Gemini (gemini-3.5-flash-lite)", "online + gemini -> 'Online AI — Google Gemini (model)'")
	_check(AIResponseSchema.describe_source("cache", {"cached_from": "online", "provider": "gemini", "model": "m"}) == "Cache — Online AI — Google Gemini (m)", "cached Gemini answer says Cache and Gemini")
	_check(AIResponseSchema.describe_source("online_mock", {"provider": "mock"}).contains("not a real LLM"), "mock still labeled not a real LLM")
	_check(AIResponseSchema.describe_source("local", {"provider": "nobodywho"}) == "Local AI", "local label unchanged")
	_check(AIResponseSchema.describe_source("faq", {}) == "Offline FAQ (non-AI)", "FAQ label unchanged")

	print("[pipeline] Gemini answer through AIService")
	_routes = {
		"health": [200, {"status": "ok", "provider": "gemini", "model": "gemini-3.5-flash-lite", "ready": true, "version": "1.0.0"}],
		"chat": [200, {"reply": "Aladdin's special ability is a Wind Magic projectile that deals 22 damage.", "language": "en",
			"intent": "special_ability", "suggested_questions": ["How do I win a match?"], "provider": "gemini", "model": "gemini-3.5-flash-lite",
			"source": "local"}], # a bogus "source" claim must be ignored
	}
	_reset()
	var r: Dictionary = await ai.ask("What is Aladdin's special ability?")
	var resp: Dictionary = r.get("response", {})
	_check(resp.get("source") == "online", "backend provider=gemini -> source 'online' (model's own 'source' claim ignored)")
	_check(resp.get("meta", {}).get("provider") == "gemini" and resp["meta"].get("model") == "gemini-3.5-flash-lite", "provider and model kept in meta")
	_check(AIResponseSchema.describe_source(resp["source"], resp["meta"]).contains("Google Gemini"), "UI label names Google Gemini")
	r = await ai.ask("What is Aladdin's special ability?")
	_check(r["response"]["source"] == "cache" and _chat_hits == 1, "repeat question served from cache, no second backend call")

	_routes["chat"] = [200, {"reply": "Aladdin deals 999 damage with his special.", "language": "en", "intent": "special_ability",
		"suggested_questions": [], "provider": "gemini", "model": "gemini-3.5-flash-lite"}]
	_reset()
	r = await ai.ask("Tell me Aladdin's special ability damage")
	_check(r["response"]["source"] == "knowledge" and r["response"]["meta"].get("rejected_source") == "online", "Gemini answer with an invented number replaced by verified data")

	print("[key missing] backend running without GEMINI_API_KEY")
	_routes = {"health": [200, {"status": "ok", "provider": "gemini", "model": "gemini-3.5-flash-lite", "ready": false}],
		"chat": [502, {"error": "upstream_not_configured"}]}
	_reset()
	var h: Dictionary = await ai.check_backend_health()
	_check(h["state"] == "offline" and h["error"] == "provider_key_missing", "health ready=false -> offline / provider_key_missing")
	r = await ai.ask("Tell me about Jafar.")
	_check(r["response"]["source"] == "faq" and _chat_hits == 0, "no /chat request is spent; answer falls back (FAQ here, local model when present)")

	print("[quota] 429 from Gemini pauses online requests")
	_routes = {"health": [200, {"status": "ok", "provider": "gemini", "model": "gemini-3.5-flash-lite", "ready": true}],
		"chat": [429, {"error": "upstream_quota_exhausted"}, "Retry-After: 45\r\n"]}
	_reset()
	var fallback := {"reason": ""}
	var cb := func(_rid, _from, reason): fallback["reason"] = reason
	ai.provider_fallback.connect(cb)
	r = await ai.ask("Tell me about Jasmine.")
	_check(r["response"]["source"] == "faq" and fallback["reason"] == "upstream_quota_exhausted", "quota error falls back and reports upstream_quota_exhausted")
	_check(ai.get_backend_status().get("error") == "upstream_quota_exhausted", "backend status shows the quota error")
	ai.rate_limiter.reset()
	ai.cache.clear()
	var hits_before := _chat_hits
	r = await ai.ask("Tell me about the Royal Palace arena.")
	_check(_chat_hits == hits_before and r["response"]["source"] == "faq", "next question does not call Gemini during the back-off")

	print("[auth] invalid key")
	_routes["chat"] = [502, {"error": "upstream_auth_error"}]
	_reset()
	fallback["reason"] = ""
	r = await ai.ask("Tell me about Genie.")
	_check(r["response"]["source"] == "faq" and fallback["reason"] == "upstream_auth_error", "invalid key -> fallback with upstream_auth_error")
	_check(ai.get_backend_status().get("state") == "offline", "backend marked offline for the cooldown")
	ai.provider_fallback.disconnect(cb)

	ai.backend_url = saved_url
	ai.provider_mode = "local"
	_server.stop()
	print("GEMINI_CLIENT passed=%d failed=%d" % [_passed, _failed])
	print("GEMINI_CLIENT_RESULT=", "PASS" if _failed == 0 else "FAIL")
	quit(0 if _failed == 0 else 1)


func _reset() -> void:
	ai.rate_limiter.reset()
	ai.cache.clear()
	ai._backend_down_until_ms = 0
	ai._backend_status = {"state": "unknown"}
	_chat_hits = 0


# --- minimal HTTP/1.1 stub ------------------------------------------------------------

func _serve_forever() -> void:
	while _server.is_listening():
		while _server.is_connection_available():
			_peers.append({"peer": _server.take_connection(), "buf": PackedByteArray()})
		for p in _peers.duplicate():
			var peer: StreamPeerTCP = p["peer"]
			peer.poll()
			var n := peer.get_available_bytes()
			if n > 0:
				p["buf"].append_array(peer.get_data(n)[1])
			var text: String = p["buf"].get_string_from_utf8()
			var head_end := text.find("\r\n\r\n")
			if head_end == -1:
				continue
			var length := 0
			for line in text.substr(0, head_end).split("\r\n"):
				if line.to_lower().begins_with("content-length:"):
					length = int(line.substr(15).strip_edges())
			if p["buf"].size() < head_end + 4 + length:
				continue
			var path := text.get_slice(" ", 1)
			var route: Array = _routes.get("chat" if path == "/chat" else "health", [404, {}])
			if path == "/chat":
				_chat_hits += 1
			var body := JSON.stringify(route[1])
			var extra: String = route[2] if route.size() > 2 else ""
			var reply := "HTTP/1.1 %d X\r\nContent-Type: application/json\r\nContent-Length: %d\r\nConnection: close\r\n%s\r\n%s" % [route[0], body.to_utf8_buffer().size(), extra, body]
			peer.put_data(reply.to_utf8_buffer())
			peer.disconnect_from_host()
			_peers.erase(p)
		await process_frame


func _check(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
		print("  PASS ", label)
	else:
		_failed += 1
		print("  FAIL ", label)
