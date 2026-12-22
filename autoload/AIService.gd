extends Node
## Genie AI orchestrator. Fully local: no cloud service, account or API key is involved.
##
## Pipeline for every question:
##   input validation -> analysis (language/intent/entities) -> verified answer for exact-fact intents
##   -> response cache -> client rate limit -> Local NobodyWho (Qwen GGUF) inference
##   -> sanitizing + grounding check -> structured response (AIResponseSchema) -> cache store
##
## When the local model is missing, downloading, initializing, times out or gives an answer that
## fails the grounding check, the deterministic Offline FAQ / verified game guide answers instead
## (clearly labelled non-AI). The model file itself is found, verified and downloaded by the
## LocalModelManager autoload. Speech-to-text goes to the local voice service on 127.0.0.1 only.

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
signal voice_status_changed(status: Dictionary)

const MAX_INPUT_CHARS: int = GeniePrompt.MAX_INPUT_CHARS
const MAX_RESPONSE_CHARS: int = 1200 # hard cap on raw streamed characters
const CONTEXT_SIZE: int = 2048
const GENIE_SYSTEM_PROMPT: String = GeniePrompt.SYSTEM_PROMPT
const AI_SETTINGS_PATH := "user://ai_settings.cfg"
const DEFAULT_VOICE_PORT := 8000
const LOOPBACK_HOSTS: Array[String] = ["127.0.0.1", "localhost", "[::1]"]
## Blocks Chinese/Japanese/Korean characters and Markdown markers at the sampler level.
const OUTPUT_REGEX := "[^\\p{Han}\\p{Hiragana}\\p{Katakana}\\p{Hangul}*#`_|]*"

# --- Configurable settings (persisted in user://ai_settings.cfg, never in the repo) ---
## Local voice (speech-to-text) service. Always a loopback address; the launcher may pass
## another port with "-- --voice-port=N".
var voice_service_url: String = "http://127.0.0.1:%d" % DEFAULT_VOICE_PORT
var local_timeout_sec: float = 25.0
var health_timeout_sec: float = 3.0
## Runtime switch: when false the local model is never used (tests, low-end PCs).
var local_model_enabled: bool = true
## Load the model automatically once it is installed (not during a match).
var auto_initialize: bool = true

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
var _pending_auto_load: bool = false
## NobodyWho create() tasks (model or chat) still running. They cannot be cancelled, and the
## engine hangs or crashes if it shuts down while one is pending, so quitting waits for them.
var _native_tasks: int = 0
var _shutting_down: bool = false
const SHUTDOWN_WAIT_SEC := 20.0
var _voice_status: Dictionary = {"state": "unknown"}
## Set by VoiceRuntime for the packaged service: requests carry the key, and /health must
## report this instance id (anything else on that port is not our service).
var voice_session_key: String = ""
var voice_instance_id: String = ""
var _voice_http: AIHttpClient = null

# --- Speech-to-text (transcribed on this PC by the local voice service) ---
## The first request also loads the Whisper model in the service, hence the generous limit.
var stt_timeout_sec: float = 60.0
const STT_MAX_WAV_BYTES := 44 + 16000 * 2 * 16 # ~16 s of 16 kHz mono 16-bit audio
var _stt_http: AIHttpClient = null
var _stt_token: int = 0


func _ready() -> void:
	_load_ai_settings()
	_apply_cmdline_voice_port()
	if SettingsManager != null and not SettingsManager.settings_changed.is_connected(_on_game_settings_changed):
		SettingsManager.settings_changed.connect(_on_game_settings_changed)
	var mgr := _manager()
	if mgr != null:
		mgr.model_ready.connect(_on_model_ready)
	_connect_scene_manager.call_deferred()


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


func get_voice_status() -> Dictionary:
	return _voice_status.duplicate()


## Used by VoiceRuntime once it has started (or found) the packaged voice service: where it
## listens, the per-session key it requires, and the instance id that proves it is ours.
func configure_voice_service(url: String, session_key: String, instance_id: String) -> bool:
	if not set_voice_service_url(url):
		return false
	voice_session_key = session_key
	voice_instance_id = instance_id
	return true


## Header list for requests to the voice service (empty when it needs no session key).
func voice_headers() -> PackedStringArray:
	if voice_session_key.is_empty():
		return PackedStringArray()
	return PackedStringArray(["X-Genie-Session: " + voice_session_key])


## One status for the UI: plugin_missing | checking | verifying | missing | downloading |
## paused | failed | initializing | ready | installed (found but not loaded yet) | disabled.
func get_local_ai_status() -> Dictionary:
	var mgr := _manager()
	var s: Dictionary = mgr.get_status() if mgr != null else {"state": "missing"}
	if not local_model_enabled:
		s["state"] = "disabled"
	elif not is_plugin_available():
		s["state"] = "plugin_missing"
	elif is_model_loaded():
		s["state"] = "ready"
		s["path"] = _loaded_path
	elif _is_loading:
		s["state"] = "initializing"
	elif str(s.get("state", "")) == "ready":
		s["state"] = "installed"
	if not _last_error.is_empty() and str(s.get("state", "")) == "installed":
		s["load_error"] = _last_error
	return s


func get_active_request_id() -> int:
	return _active_request_id


# ---------------------------------------------------------------------------
# Settings
# ---------------------------------------------------------------------------

## Accepts only http://<loopback>:<port>; anything else is refused (returns false).
func set_voice_service_url(url: String) -> bool:
	var u := url.strip_edges().trim_suffix("/")
	if not is_loopback_url(u):
		return false
	voice_service_url = u
	return true


static func is_loopback_url(u: String) -> bool:
	if not u.begins_with("http://"):
		return false
	var rest := u.substr(7)
	var slash := rest.find("/")
	var hostport := rest if slash < 0 else rest.substr(0, slash)
	var host := hostport
	if hostport.begins_with("["):
		host = hostport.substr(0, hostport.find("]") + 1)
	elif hostport.contains(":"):
		host = hostport.substr(0, hostport.rfind(":"))
	return LOOPBACK_HOSTS.has(host.to_lower())


## Reads only the local tuning values. Settings from older versions (provider mode, cloud
## backend URL) are ignored and left untouched in the file.
func _load_ai_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(AI_SETTINGS_PATH) != OK:
		return
	local_timeout_sec = clampf(float(cfg.get_value("ai", "local_timeout_sec", local_timeout_sec)), 5.0, 120.0)
	var voice := str(cfg.get_value("voice", "service_url", "")).strip_edges().trim_suffix("/")
	if is_loopback_url(voice):
		voice_service_url = voice


func _apply_cmdline_voice_port() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--voice-port="):
			var p := a.substr(13)
			if p.is_valid_int() and int(p) > 0 and int(p) < 65536:
				voice_service_url = "http://127.0.0.1:%d" % int(p)


func _on_game_settings_changed() -> void:
	# Key bindings may have changed: cached answers could describe old controls.
	cache.clear()


func _manager() -> Node:
	return get_node_or_null("/root/LocalModelManager")


func _connect_scene_manager() -> void:
	var sm := get_node_or_null("/root/SceneManager")
	if sm != null and not sm.screen_changed.is_connected(_on_screen_changed):
		sm.screen_changed.connect(_on_screen_changed)


func _in_match() -> bool:
	var sm := get_node_or_null("/root/SceneManager")
	return sm != null and int(sm.get("current_screen")) == int(Constants.ScreenId.GAMEPLAY)


## A verified model just became available (found at startup or finished downloading):
## initialize it right away, unless a match is running (then right after the match).
func _on_model_ready(_path: String) -> void:
	if _shutting_down or not auto_initialize or not local_model_enabled or not is_plugin_available() or is_model_loaded() or _is_loading:
		return
	if _in_match():
		_pending_auto_load = true
		return
	load_model()


func _on_screen_changed(_screen_id: int) -> void:
	if _pending_auto_load and not _in_match():
		_pending_auto_load = false
		_on_model_ready("")


# ---------------------------------------------------------------------------
# Model loading (NobodyWho v13)
# ---------------------------------------------------------------------------

## Path of the verified local model ("" while it is missing, downloading or being checked).
## Finding and verifying the file is LocalModelManager's job; partial or unverified
## downloads are never returned here.
func resolve_model_path() -> String:
	var mgr := _manager()
	return mgr.get_model_path() if mgr != null else ""


func is_model_available() -> bool:
	return is_plugin_available() and not resolve_model_path().is_empty()


func load_model(override_path: String = "") -> bool:
	if not is_plugin_available():
		_last_error = "NobodyWho GDExtension is not loaded."
		model_load_failed.emit(_last_error)
		return false
	if _shutting_down:
		return false
	if _is_loading:
		# Another caller is already loading: wait for it instead of failing.
		while _is_loading:
			await get_tree().process_frame
		return is_model_loaded()

	var target_path := override_path.strip_edges()
	if target_path.is_empty():
		var mgr := _manager()
		if mgr != null and str(mgr.state) in ["unchecked", "checking", "verifying"]:
			_is_loading = true # report "initializing" while the file is checked
			await mgr.check_models()
			_is_loading = false
		target_path = resolve_model_path()
	if target_path.begins_with("res://") or target_path.begins_with("user://"):
		target_path = ProjectSettings.globalize_path(target_path)

	if target_path.is_empty() or not FileAccess.file_exists(target_path):
		_last_error = "The local AI model is not installed yet (it downloads automatically; %s)." % Constants.DEFAULT_MODEL_FILENAME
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
	_native_tasks += 1
	var loaded_model = await ClassDB.class_call_static("NobodyWhoModel", "create", target_path, model_cfg)
	_native_tasks -= 1
	if _shutting_down:
		_is_loading = false
		return false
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
	_native_tasks += 1
	var loaded_chat = await ClassDB.class_call_static("NobodyWhoChat", "create", loaded_model, chat_cfg)
	_native_tasks -= 1
	if _shutting_down:
		_is_loading = false
		return false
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


## True while a NobodyWho model or chat is being created.
func has_pending_native_task() -> bool:
	return _native_tasks > 0


## Call before the game quits (GameManager.quit_game does): stops new model loads, waits for a
## NobodyWho task that is still running, then releases the model. Returns false only if the
## wait hit max_wait_sec.
func prepare_for_shutdown(max_wait_sec: float = SHUTDOWN_WAIT_SEC) -> bool:
	_shutting_down = true
	_pending_auto_load = false
	var deadline := Time.get_ticks_msec() + int(max_wait_sec * 1000.0)
	while _native_tasks > 0 and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	var finished := _native_tasks == 0
	release_model()
	return finished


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
	if GeniePrompt.is_verified(analysis):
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

	# 3) Client-side rate limit before spending any local compute.
	if response.is_empty():
		var rl := rate_limiter.check()
		if not bool(rl["allowed"]):
			_end_request(rid)
			return _reject("rate_limited", int(rl["retry_after_ms"]), rid)
		rate_limiter.record()

	# 4) Local LLM, then the Offline FAQ.
	if response.is_empty():
		for provider in _provider_chain():
			if _is_stale(rid):
				break
			var result: Dictionary
			match provider:
				"local":
					result = await _run_local(rid, question, analysis)
				_:
					result = {"ok": true, "response": _knowledge_response(analysis, "faq", {"reason": "fallback", "local_ai": str(get_local_ai_status().get("state", ""))})}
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

	if not cache_key.is_empty() and str(response["source"]) == "local":
		cache.put(cache_key, response)

	_remember_turn(question, str(response["reply"]), analysis)
	_log("request %d: %s intent=%s lang=%s %dms" % [rid, response["source"], intent, lang, int(response["meta"]["latency_ms"])])
	_end_request(rid)
	request_completed.emit(rid, response)
	generation_completed.emit(str(response["reply"]))
	return {"status": "ok", "request_id": rid, "response": response}


## Stops the current answer. Safe to call anytime.
func cancel_generation() -> void:
	if not _busy and not _is_generating:
		return
	_cancel_requested = true
	if _chat != null and _is_generating:
		_chat.stop_generation()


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
# Local voice service health
# ---------------------------------------------------------------------------

## Asks the local voice service (127.0.0.1 only) how speech-to-text is doing.
## Returns {state, detail...}; state: ready | loading | downloading | missing | unavailable |
## error | offline (service not running) | cancelled.
func check_voice_service() -> Dictionary:
	if not is_loopback_url(voice_service_url):
		_voice_status = {"state": "offline", "error": "non_loopback_url_refused"}
		voice_status_changed.emit(_voice_status.duplicate())
		return _voice_status.duplicate()
	var r := await _get_voice_http().request_json(HTTPClient.METHOD_GET, voice_service_url + "/health", null, health_timeout_sec)
	if str(r.get("error", "")) == "cancelled":
		return {"state": "cancelled"}
	var status := {"state": "offline", "error": str(r.get("error", ""))}
	if bool(r.get("ok", false)):
		var parsed: Variant = JSON.parse_string(str(r.get("body", "")))
		if parsed is Dictionary and str(parsed.get("status", "")) == "ok" and parsed.get("stt") is Dictionary \
				and str(parsed.get("service", "genie-voice")) == "genie-voice" \
				and (voice_instance_id.is_empty() or str(parsed.get("instance", "")) == voice_instance_id):
			var stt: Dictionary = parsed["stt"]
			status = stt.duplicate()
			status["state"] = str(stt.get("state", "unavailable"))
		else:
			status = {"state": "offline", "error": "not_the_voice_service"}
	_voice_status = status
	voice_status_changed.emit(status.duplicate())
	return status.duplicate()


# ---------------------------------------------------------------------------
# Speech-to-text
# ---------------------------------------------------------------------------

## Sends a short WAV (16 kHz mono 16-bit, from SpeechRecorder) to the local voice service's
## /stt endpoint on 127.0.0.1, which transcribes it on this machine with faster-whisper.
## Never touches the chat. Returns {ok, text, language, error, retry_after}. error codes:
## invalid_audio, stt_unavailable (no faster-whisper), stt_backend_unavailable (service not
## running), stt_model_downloading, stt_model_missing, stt_timeout, stt_busy, audio_too_long,
## audio_too_short, no_speech, cancelled, stt_failed.
func transcribe_speech(wav: PackedByteArray, language: String = "auto") -> Dictionary:
	if wav.size() <= 44 or wav.size() > STT_MAX_WAV_BYTES:
		return _stt_fail("invalid_audio")
	if not ["auto", "en", "ar"].has(language):
		language = "auto"
	if not is_loopback_url(voice_service_url):
		return _stt_fail("stt_backend_unavailable")
	_stt_token += 1
	var token := _stt_token
	var payload := {
		"audio_wav_base64": Marshalls.raw_to_base64(wav),
		"language": language,
		"client_request_id": "stt-%d" % token,
	}
	var r := await _get_stt_http().request_json(HTTPClient.METHOD_POST, voice_service_url + "/stt", payload, stt_timeout_sec, voice_headers())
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
		_loaded_path.get_file(),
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


func _get_voice_http() -> AIHttpClient:
	if _voice_http == null or not is_instance_valid(_voice_http):
		_voice_http = AIHttpClient.new()
		_voice_http.name = "AIVoiceHealthClient"
		add_child(_voice_http)
	return _voice_http


func _log(msg: String) -> void:
	print("[AIService] ", msg)
