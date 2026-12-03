extends Node
## Genie AI orchestrator.
##
## Pipeline for every question:
##   input validation -> analysis (language/intent/entities) -> verified answer for exact-fact intents
##   -> response cache -> client rate limit -> provider chain -> sanitizing + grounding check
##   -> structured response (AIResponseSchema) -> cache store
##
## Provider chain by mode:
##   "local"  : Local NobodyWho model -> Offline FAQ
##   "online" : HTTP backend (FastAPI proxy) -> Local NobodyWho -> Offline FAQ
##   "auto"   : same as online, but skips the backend while it is known to be down
## The Godot client never holds API keys: the backend owns them (see backend/README.md).

# --- Original signals (kept for existing consumers such as GameManager smoke tests) ---
signal model_loading_started
signal model_loaded(model_path: String)
signal model_load_failed(reason: String)
signal generation_started
signal token_received(token: String)
signal generation_completed(full_text: String)
signal generation_failed(reason: String)
signal generation_cancelled
signal history_cleared

# --- Request-scoped signals (carry request_id so the UI can ignore stale results) ---
signal request_started(request_id: int, info: Dictionary)
signal request_progress(request_id: int, partial_text: String, provider: String)
signal request_completed(request_id: int, response: Dictionary)
signal request_cancelled(request_id: int)
signal request_rejected(reason: String, retry_after_ms: int)
signal provider_fallback(request_id: int, from_provider: String, reason: String)
signal backend_status_changed(status: Dictionary)

const MAX_INPUT_CHARS: int = GeniePrompt.MAX_INPUT_CHARS
const MAX_RESPONSE_CHARS: int = 1200 # hard cap on raw streamed characters
const CONTEXT_SIZE: int = 2048
const GENIE_SYSTEM_PROMPT: String = GeniePrompt.SYSTEM_PROMPT
const AI_SETTINGS_PATH := "user://ai_settings.cfg"
const PROVIDER_MODES: Array[String] = ["local", "online", "auto"]
const DEFAULT_BACKEND_URL := "http://127.0.0.1:8000"
const BACKEND_RETRY_COOLDOWN_MS := 30000
## Blocks Chinese/Japanese/Korean characters and Markdown markers at the sampler level.
const OUTPUT_REGEX := "[^\\p{Han}\\p{Hiragana}\\p{Katakana}\\p{Hangul}*#`_|]*"

# --- Configurable settings (persisted in user://ai_settings.cfg, never in the repo) ---
var provider_mode: String = "local"
var backend_url: String = DEFAULT_BACKEND_URL
var local_timeout_sec: float = 25.0
var online_timeout_sec: float = 12.0
var health_timeout_sec: float = 3.0
## Runtime switch: when false the provider chain never uses the local model (tests, low-end PCs).
var local_model_enabled: bool = true

var cache := AIResponseCache.new(64, 600.0)
var rate_limiter := AIRateLimiter.new(1.5, 8, 60.0)

var _model: Variant = null
var _chat: Variant = null
var _loaded_path: String = ""
var _is_loading: bool = false
var _is_generating: bool = false
var _cancel_requested: bool = false
var _last_error: String = ""
var _conversation_turns: Array[Dictionary] = []
var _last_analysis: Dictionary = {}

var _busy: bool = false
var _request_counter: int = 0
var _active_request_id: int = -1
var _local_gen_rid: int = -1
var _local_timed_out: bool = false
var _http: AIHttpClient = null
var _backend_down_until_ms: int = 0
var _backend_status: Dictionary = {"state": "unknown"}

# --- Speech-to-text (optional voice bonus; transcribed locally by the backend) ---
## The first request also loads the Whisper model on the backend, hence the generous limit.
var stt_timeout_sec: float = 60.0
const STT_MAX_WAV_BYTES := 44 + 16000 * 2 * 16 # ~16 s of 16 kHz mono 16-bit audio
var _stt_http: AIHttpClient = null
var _stt_token: int = 0


func _ready() -> void:
	_load_ai_settings()
	if SettingsManager != null and not SettingsManager.settings_changed.is_connected(_on_game_settings_changed):
		SettingsManager.settings_changed.connect(_on_game_settings_changed)


# ---------------------------------------------------------------------------
# Status
# ---------------------------------------------------------------------------

func is_plugin_available() -> bool:
	return ClassDB.class_exists("NobodyWhoModel") and ClassDB.class_exists("NobodyWhoChat")


func is_model_loaded() -> bool:
	return _model != null and _chat != null


func is_loading() -> bool:
	return _is_loading


func is_generating() -> bool:
	return _is_generating


## True while any question is being answered (local generation or HTTP request).
func is_busy() -> bool:
	return _busy


func get_loaded_model_path() -> String:
	return _loaded_path


func get_last_error() -> String:
	return _last_error


func get_backend_status() -> Dictionary:
	return _backend_status.duplicate()


func get_active_request_id() -> int:
	return _active_request_id


# ---------------------------------------------------------------------------
# Settings
# ---------------------------------------------------------------------------

func set_provider_mode(mode: String) -> void:
	if not PROVIDER_MODES.has(mode):
		return
	provider_mode = mode
	_backend_down_until_ms = 0
	_save_ai_settings()


func set_backend_url(url: String) -> void:
	var u := url.strip_edges().trim_suffix("/")
	if not (u.begins_with("http://") or u.begins_with("https://")):
		return
	backend_url = u
	_backend_down_until_ms = 0
	_save_ai_settings()


func _load_ai_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(AI_SETTINGS_PATH) != OK:
		return
	var mode := str(cfg.get_value("ai", "provider_mode", provider_mode))
	if PROVIDER_MODES.has(mode):
		provider_mode = mode
	var url := str(cfg.get_value("ai", "backend_url", backend_url)).strip_edges().trim_suffix("/")
	if url.begins_with("http://") or url.begins_with("https://"):
		backend_url = url
	local_timeout_sec = clampf(float(cfg.get_value("ai", "local_timeout_sec", local_timeout_sec)), 5.0, 120.0)
	online_timeout_sec = clampf(float(cfg.get_value("ai", "online_timeout_sec", online_timeout_sec)), 3.0, 60.0)


func _save_ai_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.load(AI_SETTINGS_PATH)
	cfg.set_value("ai", "provider_mode", provider_mode)
	cfg.set_value("ai", "backend_url", backend_url)
	cfg.set_value("ai", "local_timeout_sec", local_timeout_sec)
	cfg.set_value("ai", "online_timeout_sec", online_timeout_sec)
	cfg.save(AI_SETTINGS_PATH)


func _on_game_settings_changed() -> void:
	# Key bindings may have changed: cached answers could describe old controls.
	cache.clear()


# ---------------------------------------------------------------------------
# Model loading (NobodyWho v13)
# ---------------------------------------------------------------------------

func resolve_model_path() -> String:
	var candidates: Array[String] = []
	if SettingsManager != null and not SettingsManager.custom_model_path.strip_edges().is_empty():
		candidates.append(SettingsManager.custom_model_path.strip_edges())

	var exe_dir := OS.get_executable_path().get_base_dir()
	if not exe_dir.is_empty():
		candidates.append(exe_dir.path_join("models").path_join(Constants.DEFAULT_MODEL_FILENAME))
		candidates.append(exe_dir.path_join(Constants.DEFAULT_MODEL_FILENAME))

	candidates.append(ProjectSettings.globalize_path("res://models/" + Constants.DEFAULT_MODEL_FILENAME))
	candidates.append(ProjectSettings.globalize_path("user://models/" + Constants.DEFAULT_MODEL_FILENAME))

	for raw_p in candidates:
		var p := ProjectSettings.globalize_path(raw_p) if raw_p.begins_with("res://") or raw_p.begins_with("user://") else raw_p
		if FileAccess.file_exists(p):
			return p

	# Fallback: scan res://models, exe/models, user://models for any .gguf file
	var dirs_to_scan: Array[String] = [
		exe_dir.path_join("models") if not exe_dir.is_empty() else "",
		ProjectSettings.globalize_path("res://models"),
		ProjectSettings.globalize_path("user://models"),
	]
	for d in dirs_to_scan:
		if d.is_empty() or not DirAccess.dir_exists_absolute(d):
			continue
		var dir := DirAccess.open(d)
		if dir == null:
			continue
		dir.list_dir_begin()
		var fname := dir.get_next()
		while not fname.is_empty():
			if not dir.current_is_dir() and fname.to_lower().ends_with(".gguf"):
				dir.list_dir_end()
				return d.path_join(fname)
			fname = dir.get_next()
		dir.list_dir_end()

	return ""


func is_model_available() -> bool:
	return is_plugin_available() and not resolve_model_path().is_empty()


func load_model(override_path: String = "") -> bool:
	if not is_plugin_available():
		_last_error = "NobodyWho GDExtension is not loaded."
		model_load_failed.emit(_last_error)
		return false
	if _is_loading:
		# Another caller is already loading: wait for it instead of failing.
		while _is_loading:
			await get_tree().process_frame
		return is_model_loaded()

	var target_path := override_path.strip_edges() if not override_path.strip_edges().is_empty() else resolve_model_path()
	if target_path.begins_with("res://") or target_path.begins_with("user://"):
		target_path = ProjectSettings.globalize_path(target_path)

	if target_path.is_empty() or not FileAccess.file_exists(target_path):
		_last_error = "No GGUF model file found. Place a .gguf model in models/ (e.g. %s)." % Constants.DEFAULT_MODEL_FILENAME
		model_load_failed.emit(_last_error)
		return false

	if is_model_loaded() and _loaded_path == target_path:
		return true

	release_model()
	_is_loading = true
	_last_error = ""
	model_loading_started.emit()

	var model_cfg := {
		"use_gpu": true,
	}
	# Resolve optional GDExtension classes dynamically so the game can still start
	# when the native NobodyWho library has not been installed yet.
	var loaded_model = await ClassDB.class_call_static("NobodyWhoModel", "create", target_path, model_cfg)
	if loaded_model == null:
		_is_loading = false
		_last_error = "Failed to load GGUF model from: %s" % target_path
		model_load_failed.emit(_last_error)
		return false

	var chat_cfg := {
		"system_prompt": GeniePrompt.SYSTEM_PROMPT,
		"n_ctx": CONTEXT_SIZE,
		"n_threads": 4,
		"sampler": _build_sampler(),
		"context_shift": {
			"keep_first_turns": 1,
			"keep_last_turns": 4,
			"target": 0.6,
		},
	}
	var loaded_chat = await ClassDB.class_call_static("NobodyWhoChat", "create", loaded_model, chat_cfg)
	if loaded_chat == null:
		_is_loading = false
		_last_error = "Model loaded, but failed to initialize NobodyWhoChat context."
		model_load_failed.emit(_last_error)
		return false

	_model = loaded_model
	_chat = loaded_chat
	_loaded_path = target_path
	_is_loading = false
	model_loaded.emit(_loaded_path)
	return true


## Low temperature for factual answers, DRY + repeat penalties against loops, and a
## regex constraint that forbids CJK characters and Markdown markers in the output.
func _build_sampler() -> Variant:
	var builder: Object = ClassDB.instantiate("NobodyWhoSamplerBuilder")
	var b = builder.temperature(0.25).top_p(0.9, 1).penalties(64, 1.08, 0.0, 0.0)
	var breakers: Array[String] = ["\n", ".", "!", "?", "؟", ":"]
	var with_dry = b.dry(0.8, 1.75, 2, 256, breakers)
	if with_dry != null:
		b = with_dry
	var constrained = b.regex(OUTPUT_REGEX)
	if constrained != null:
		b = constrained
	return b.dist()


func release_model() -> void:
	if _is_generating and _chat != null:
		_chat.stop_generation()
	_is_generating = false
	_cancel_requested = false
	_chat = null
	_model = null
	_loaded_path = ""


# ---------------------------------------------------------------------------
# Public question API
# ---------------------------------------------------------------------------

## Legacy API: returns only the reply text ("" when rejected or cancelled).
func ask_genie(raw_prompt: String) -> String:
	var r := await ask(raw_prompt)
	if str(r.get("status", "")) == "ok":
		return str(r["response"].get("reply", ""))
	return ""


## Main API. Returns {status: ok|cancelled|rejected, request_id, response?, reason?}.
func ask(raw_prompt: String) -> Dictionary:
	var question := GeniePrompt.clean_input(raw_prompt)
	if question.is_empty():
		return _reject("empty_input", 0)

	if _busy:
		if _cancel_requested:
			await _wait_until_idle(3.0)
		if _busy:
			return _reject("busy", 0)

	_request_counter += 1
	var rid := _request_counter
	_active_request_id = rid
	_busy = true
	_cancel_requested = false
	var t0 := Time.get_ticks_msec()

	var analysis := GeniePrompt.analyze(question, _last_analysis)
	var lang := str(analysis["language"])
	var intent := str(analysis["intent"])
	request_started.emit(rid, {"language": lang, "intent": intent, "follow_up": analysis["follow_up"]})

	var response: Dictionary = {}

	# 1) Exact-fact intents: answer straight from verified game data.
	if GeniePrompt.is_verified_intent(intent):
		response = _knowledge_response(analysis, "knowledge", {"reason": "verified_intent"})

	# 2) Cache (only for questions that do not depend on conversation history).
	var cache_key := ""
	if response.is_empty() and not bool(analysis["follow_up"]):
		cache_key = _cache_key(analysis)
		var cached: Variant = cache.get_entry(cache_key)
		if cached is Dictionary:
			response = cached
			response["meta"]["cached_from"] = response["source"]
			response["source"] = "cache"

	# 3) Client-side rate limit before spending any compute or API quota.
	if response.is_empty():
		var rl := rate_limiter.check()
		if not bool(rl["allowed"]):
			_end_request(rid)
			return _reject("rate_limited", int(rl["retry_after_ms"]), rid)
		rate_limiter.record()

	# 4) Provider chain.
	if response.is_empty():
		for provider in _provider_chain():
			if _is_stale(rid):
				break
			var result: Dictionary
			match provider:
				"online":
					result = await _run_online(rid, question, analysis)
				"local":
					result = await _run_local(rid, question, analysis)
				_:
					result = {"ok": true, "response": _knowledge_response(analysis, "faq", {"reason": "fallback"})}
			if bool(result.get("cancelled", false)) or _is_stale(rid) or _cancel_requested:
				response = {}
				break
			if bool(result.get("ok", false)):
				response = result["response"]
				break
			var reason := str(result.get("error", "unknown"))
			_log("request %d: provider %s failed (%s), falling back" % [rid, provider, reason])
			provider_fallback.emit(rid, provider, reason)
			if provider == "local":
				generation_failed.emit(reason)

	if _is_stale(rid) or response.is_empty():
		_end_request(rid)
		request_cancelled.emit(rid)
		generation_cancelled.emit()
		return {"status": "cancelled", "request_id": rid}

	# 5) Finalize: schema check, history, cache.
	response["meta"]["request_id"] = rid
	response["meta"]["latency_ms"] = Time.get_ticks_msec() - t0
	if response["suggested_questions"].is_empty():
		response["suggested_questions"] = GameKnowledge.get_suggestions(intent, lang)
	var check := AIResponseSchema.validate(response)
	if not bool(check["ok"]):
		_log("request %d: invalid response (%s), using FAQ" % [rid, ", ".join(check["errors"])])
		response = _knowledge_response(analysis, "faq", {"reason": "schema_invalid", "request_id": rid})

	if not cache_key.is_empty() and ["local", "online", "online_mock"].has(str(response["source"])):
		cache.put(cache_key, response)

	_remember_turn(question, str(response["reply"]), analysis)
	_log("request %d: %s intent=%s lang=%s %dms" % [rid, response["source"], intent, lang, int(response["meta"]["latency_ms"])])
	_end_request(rid)
	request_completed.emit(rid, response)
	generation_completed.emit(str(response["reply"]))
	return {"status": "ok", "request_id": rid, "response": response}


## Stops the current answer (local generation or HTTP request). Safe to call anytime.
func cancel_generation() -> void:
	if not _busy and not _is_generating:
		return
	_cancel_requested = true
	if _chat != null and _is_generating:
		_chat.stop_generation()
	if _http != null:
		_http.cancel_all()


## Cancels any in-flight answer, invalidates it, and forgets the conversation.
func clear_conversation() -> void:
	# Invalidate first: cancelling resumes the awaiting caller synchronously, and that
	# caller may start a new request before this function continues.
	_active_request_id = -1
	cancel_generation()
	await _wait_until_idle(3.0)
	_conversation_turns.clear()
	_last_analysis = {}
	if _chat != null and not _is_generating:
		await _chat.reset_history()
	history_cleared.emit()


## Structured Offline FAQ answer (verified data, never labeled as AI).
func get_faq_response(question: String) -> Dictionary:
	var analysis := GeniePrompt.analyze(GeniePrompt.clean_input(question), {})
	var resp := _knowledge_response(analysis, "faq", {"reason": "user_requested"})
	resp["suggested_questions"] = GameKnowledge.get_suggestions(str(analysis["intent"]), str(analysis["language"]))
	return resp


## Legacy text FAQ helper (kept for existing tests/consumers).
func get_fallback_faq_response(question: String) -> String:
	var resp := get_faq_response(question)
	return "[Offline FAQ Fallback — verified game data, not AI]\n" + str(resp["reply"])


# ---------------------------------------------------------------------------
# Backend health
# ---------------------------------------------------------------------------

func check_backend_health() -> Dictionary:
	var r := await _get_http().request_json(HTTPClient.METHOD_GET, backend_url + "/health", null, health_timeout_sec)
	if str(r.get("error", "")) == "cancelled":
		return {"state": "cancelled", "url": backend_url}
	var status := {"state": "offline", "error": str(r.get("error", "")), "url": backend_url}
	if bool(r.get("ok", false)):
		var parsed: Variant = JSON.parse_string(str(r.get("body", "")))
		if parsed is Dictionary and str(parsed.get("status", "")) == "ok" and not bool(parsed.get("ready", true)):
			# Backend runs but its AI provider (e.g. Gemini) has no key: skip it without spending requests.
			status = {"state": "offline", "error": "provider_key_missing", "provider": str(parsed.get("provider", "")), "url": backend_url}
		elif parsed is Dictionary and str(parsed.get("status", "")) == "ok":
			status = {
				"state": "online",
				"provider": str(parsed.get("provider", "")),
				"model": str(parsed.get("model", "")),
				"url": backend_url,
			}
			_backend_down_until_ms = 0
		else:
			status = {"state": "offline", "error": "malformed_health_response", "url": backend_url}
	if status["state"] != "online":
		_backend_down_until_ms = Time.get_ticks_msec() + BACKEND_RETRY_COOLDOWN_MS
	_backend_status = status
	backend_status_changed.emit(status)
	return status


# ---------------------------------------------------------------------------
# Speech-to-text (voice bonus)
# ---------------------------------------------------------------------------

## Sends a short WAV (16 kHz mono 16-bit, from SpeechRecorder) to the local backend's /stt
## endpoint, which transcribes it on this machine with faster-whisper. Never touches the chat.
## Returns {ok, text, language, error, retry_after}. error codes: invalid_audio,
## stt_unavailable (backend has no faster-whisper), stt_backend_unavailable, stt_timeout,
## stt_busy, audio_too_long, audio_too_short, no_speech, cancelled, stt_failed.
func transcribe_speech(wav: PackedByteArray, language: String = "auto") -> Dictionary:
	if wav.size() <= 44 or wav.size() > STT_MAX_WAV_BYTES:
		return _stt_fail("invalid_audio")
	if not ["auto", "en", "ar"].has(language):
		language = "auto"
	_stt_token += 1
	var token := _stt_token
	var payload := {
		"audio_wav_base64": Marshalls.raw_to_base64(wav),
		"language": language,
		"client_request_id": "stt-%d" % token,
	}
	var r := await _get_stt_http().request_json(HTTPClient.METHOD_POST, backend_url + "/stt", payload, stt_timeout_sec)
	if token != _stt_token or str(r.get("error", "")) == "cancelled":
		return _stt_fail("cancelled")
	if not bool(r.get("ok", false)):
		var code := ""
		var err_body := str(r.get("body", "")).strip_edges()
		if err_body.begins_with("{"):
			var parsed_err: Variant = JSON.parse_string(err_body)
			if parsed_err is Dictionary:
				code = str(parsed_err.get("error", ""))
		match int(r.get("status", 0)):
			501:
				code = "stt_unavailable"
			413:
				code = "audio_too_long"
			429:
				code = "stt_busy"
			504:
				code = "stt_timeout"
		if code.is_empty():
			match str(r.get("error", "")):
				"timeout":
					code = "stt_timeout"
				"backend_unavailable":
					code = "stt_backend_unavailable"
				_:
					code = "stt_failed"
		var out := _stt_fail(code)
		out["retry_after"] = float(r.get("retry_after", 0.0))
		return out
	var data: Variant = JSON.parse_string(str(r.get("body", "")))
	if not (data is Dictionary) or typeof(data.get("text")) != TYPE_STRING:
		return _stt_fail("stt_failed")
	# Same cleaning and length limit as typed input; the player reviews it before sending.
	var text := GeniePrompt.clean_input(str(data["text"]))
	if text.is_empty():
		return _stt_fail("no_speech")
	var lang := str(data.get("language", ""))
	if not ["en", "ar"].has(lang):
		lang = GeniePrompt.detect_language(text)
	return {"ok": true, "text": text, "language": lang, "error": "", "retry_after": 0.0}


## Abandons an in-flight transcription; its result is discarded.
func cancel_transcription() -> void:
	_stt_token += 1
	if _stt_http != null and is_instance_valid(_stt_http):
		_stt_http.cancel_all()


func _stt_fail(code: String) -> Dictionary:
	return {"ok": false, "text": "", "language": "", "error": code, "retry_after": 0.0}


func _get_stt_http() -> AIHttpClient:
	if _stt_http == null or not is_instance_valid(_stt_http):
		_stt_http = AIHttpClient.new()
		_stt_http.name = "AISttHttpClient"
		add_child(_stt_http)
	return _stt_http


# ---------------------------------------------------------------------------
# Providers
# ---------------------------------------------------------------------------

func _provider_chain() -> Array[String]:
	var chain: Array[String] = []
	var backend_cooling := Time.get_ticks_msec() < _backend_down_until_ms
	if provider_mode == "online" and not backend_cooling:
		chain.append("online")
	elif provider_mode == "auto" and not backend_cooling:
		chain.append("online")
	if local_model_enabled and is_model_available():
		chain.append("local")
	chain.append("faq")
	return chain


func _run_local(rid: int, question: String, analysis: Dictionary) -> Dictionary:
	if not is_model_available():
		return {"ok": false, "error": "model_unavailable"}
	if not is_model_loaded():
		var ok: bool = await load_model()
		if not ok:
			return {"ok": false, "error": "model_load_failed"}
	if _is_stale(rid):
		return {"cancelled": true}

	var history := GeniePrompt.build_history(_conversation_turns, analysis)
	await _chat.set_chat_history(history)
	var message := GeniePrompt.build_user_message(question, analysis)

	_is_generating = true
	_local_gen_rid = rid
	_local_timed_out = false
	generation_started.emit()
	var stream = await _chat.ask(message)
	if stream == null:
		_is_generating = false
		return {"ok": false, "error": "stream_start_failed"}

	get_tree().create_timer(local_timeout_sec, true, false, true).timeout.connect(func():
		if _is_generating and _local_gen_rid == rid:
			_local_timed_out = true
			if _chat != null:
				_chat.stop_generation()
	)

	var acc := ""
	var stopped_early := false
	while true:
		if _cancel_requested or _is_stale(rid):
			_chat.stop_generation()
			stopped_early = true
			break
		var tok = await stream.next_token()
		if tok == null:
			break
		var piece := str(tok)
		acc += piece
		token_received.emit(piece)
		request_progress.emit(rid, GeniePrompt.sanitize_partial(acc), "local")
		if acc.length() >= MAX_RESPONSE_CHARS or GeniePrompt.count_complete_sentences(acc) >= GeniePrompt.MAX_REPLY_SENTENCES:
			_chat.stop_generation()
			stopped_early = true
			break
	if stopped_early:
		# Drain so the chat context is idle before the next request.
		var guard := 0
		while guard < 2048 and (await stream.next_token()) != null:
			guard += 1
	_is_generating = false
	_local_gen_rid = -1

	if _cancel_requested or _is_stale(rid):
		return {"cancelled": true}

	var reply := GeniePrompt.sanitize_final(acc)
	var meta := {"provider": "nobodywho", "model": _loaded_path.get_file()}
	if _local_timed_out:
		meta["timed_out"] = true
		if reply.is_empty():
			return {"ok": false, "error": "timeout"}
	return {"ok": true, "response": _checked_llm_response(reply, analysis, "local", meta)}


func _run_online(rid: int, question: String, analysis: Dictionary) -> Dictionary:
	var lang := str(analysis["language"])
	var intent := str(analysis["intent"])
	var payload := {
		"message": question,
		"language": lang,
		"intent": intent,
		"facts": GameKnowledge.get_facts(intent, analysis["entities"], lang),
		"history": GeniePrompt.build_history(_conversation_turns, analysis),
		"knowledge_version": GameKnowledge.KNOWLEDGE_VERSION,
		"client_request_id": str(rid),
	}
	request_progress.emit(rid, "", "online")
	# A quick /health probe first when the backend state is unknown, so an absent backend
	# costs ~health_timeout_sec instead of the full chat timeout.
	if str(_backend_status.get("state", "unknown")) != "online":
		var health := await check_backend_health()
		if _is_stale(rid) or _cancel_requested or str(health.get("state", "")) == "cancelled":
			return {"cancelled": true}
		if str(health.get("state", "")) != "online":
			return {"ok": false, "error": "backend_unavailable"}
	var r := await _get_http().request_json(HTTPClient.METHOD_POST, backend_url + "/chat", payload, online_timeout_sec)
	if str(r.get("error", "")) == "cancelled" or _is_stale(rid):
		return {"cancelled": true}
	if not bool(r.get("ok", false)):
		var err := str(r.get("error", "unknown"))
		# The backend says why (e.g. upstream_auth_error, upstream_quota_exhausted); show that.
		var detail := err
		var body := str(r.get("body", "")).strip_edges()
		if body.begins_with("{"):
			var eb: Variant = JSON.parse_string(body)
			if eb is Dictionary and typeof(eb.get("error")) == TYPE_STRING:
				detail = str(eb["error"])
		if err in ["backend_unavailable", "timeout", "upstream_error", "server_error"]:
			_backend_down_until_ms = Time.get_ticks_msec() + BACKEND_RETRY_COOLDOWN_MS
			_backend_status = {"state": "offline", "error": detail, "url": backend_url}
			backend_status_changed.emit(_backend_status)
		elif err == "rate_limited":
			# Provider quota / rate limit: pause online requests instead of retrying every question.
			var wait_ms := maxi(BACKEND_RETRY_COOLDOWN_MS, int(float(r.get("retry_after", 0.0)) * 1000.0))
			_backend_down_until_ms = Time.get_ticks_msec() + wait_ms
			_backend_status = {"state": "offline", "error": detail, "url": backend_url}
			backend_status_changed.emit(_backend_status)
		return {"ok": false, "error": detail, "retry_after": r.get("retry_after", 0.0)}
	var parsed := AIResponseSchema.from_backend_json(str(r.get("body", "")), intent)
	if not bool(parsed["ok"]):
		return {"ok": false, "error": "malformed_response"}
	var resp: Dictionary = parsed["response"]
	var reply := GeniePrompt.sanitize_final(str(resp["reply"]))
	var checked := _checked_llm_response(reply, analysis, str(resp["source"]), resp["meta"])
	if checked["source"] != "knowledge" and not resp["suggested_questions"].is_empty():
		checked["suggested_questions"] = resp["suggested_questions"]
	return {"ok": true, "response": checked}


## Applies the grounding check; an answer that fails it is replaced with verified data
## (and labeled as such), so an unverified model claim is never shown as fact.
func _checked_llm_response(reply: String, analysis: Dictionary, source: String, meta: Dictionary) -> Dictionary:
	var check := GeniePrompt.validate_reply(reply, analysis)
	if not bool(check["ok"]):
		_log("grounding check rejected %s answer: %s" % [source, check["reason"]])
		var m := meta.duplicate()
		m["replaced_reason"] = check["reason"]
		m["rejected_source"] = source
		return _knowledge_response(analysis, "knowledge", m)
	return AIResponseSchema.make(reply, str(analysis["language"]), str(analysis["intent"]), source, [], meta)


func _knowledge_response(analysis: Dictionary, source: String, meta: Dictionary) -> Dictionary:
	var lang := str(analysis["language"])
	var intent := str(analysis["intent"])
	var text := GameKnowledge.get_verified_answer(intent, analysis["entities"], lang)
	return AIResponseSchema.make(text, lang, intent, source, GameKnowledge.get_suggestions(intent, lang), meta)


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

func _cache_key(analysis: Dictionary) -> String:
	return AIResponseCache.make_key([
		analysis["normalized"],
		analysis["language"],
		analysis["intent"],
		JSON.stringify(analysis["entities"], "", true),
		provider_mode,
		GameKnowledge.get_fingerprint(),
	])


func _remember_turn(question: String, reply: String, analysis: Dictionary) -> void:
	_conversation_turns.append({"role": "user", "content": question})
	_conversation_turns.append({"role": "assistant", "content": reply})
	while _conversation_turns.size() > GeniePrompt.MAX_HISTORY_TURNS * 2:
		_conversation_turns.pop_front()
	_last_analysis = analysis


func _is_stale(rid: int) -> bool:
	return rid != _active_request_id


func _end_request(_rid: int) -> void:
	# Only one request can be in flight (ask() refuses or waits while busy), so the
	# request that ends is always the one that owns the busy flag.
	_busy = false
	_cancel_requested = false


func _wait_until_idle(max_sec: float) -> void:
	var deadline := Time.get_ticks_msec() + int(max_sec * 1000.0)
	while (_busy or _is_generating) and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame


func _reject(reason: String, retry_after_ms: int, rid: int = -1) -> Dictionary:
	request_rejected.emit(reason, retry_after_ms)
	return {"status": "rejected", "request_id": rid, "reason": reason, "retry_after_ms": retry_after_ms}


func _get_http() -> AIHttpClient:
	if _http == null or not is_instance_valid(_http):
		_http = AIHttpClient.new()
		_http.name = "AIHttpClient"
		add_child(_http)
	return _http


func _log(msg: String) -> void:
	print("[AIService] ", msg)
