extends Node
## Local LLM integration service powered by NobodyWho (GDExtension) and local GGUF models.
## Runs completely offline on-device without external APIs or backends.

signal model_loading_started
signal model_loaded(model_path: String)
signal model_load_failed(reason: String)
signal generation_started
signal token_received(token: String)
signal generation_completed(full_text: String)
signal generation_failed(reason: String)
signal generation_cancelled
signal history_cleared

const MAX_INPUT_CHARS: int = 400
const MAX_RESPONSE_CHARS: int = 1200
const CONTEXT_SIZE: int = 2048

const GENIE_SYSTEM_PROMPT: String = """You are the magical Genie from Aladdin: Battle of Agrabah, an offline 2D arcade fighting game. You are a friendly in-game assistant who explains the game's controls, characters, magical abilities, arenas, settings, and match rules.
Key game facts:
- Only playable mode right now: Local 1 VS 1 (two human players on the same keyboard/computer).
- Player 1 controls: A/D Move, W Jump, S Crouch, F Light Attack, G Heavy Attack, H Block, R Special Ability, Left Shift Dash.
- Player 2 controls: Left/Right Arrows Move, Up Jump, Down Crouch, Numpad 1 (or J) Light Attack, Numpad 2 (or K) Heavy Attack, Numpad 3 (or L) Block, Numpad 0 (or U) Special Ability, Right Shift (or Slash / O) Dash.
- General controls: Escape Pause/Back, Enter Confirm, F11 Toggle Fullscreen.
- Playable characters (4): Aladdin (fast wind magic & Lamp Energy Burst), Jafar (sorcerer with Shadow Orb, Mystic Shield & Sandstorm), Genie (floating spirit with Energy Wave, Illusion & Cosmic Burst), Jasmine (agile royal with Wind Spin, Royal Magic & Mirage Dash).
- Fighting arenas (4): Agrabah Marketplace, Royal Palace, Cave of Wonders, Arabian Desert.
- Match rules: Best of 3 rounds (first to 2 round wins), 60 seconds per round, 100 starting health, 100 max energy for special abilities.
Answer in the user's language (English or Arabic) when possible. Keep responses concise, helpful, friendly, and accurate. Do not invent unavailable features. If asked about Online Multiplayer or Player VS Bot, explain clearly that those features are planned for future development phases and are not available yet."""

var _model: Variant = null
var _chat: Variant = null
var _loaded_path: String = ""
var _is_loading: bool = false
var _is_generating: bool = false
var _cancel_requested: bool = false
var _last_error: String = ""
var _conversation_turns: Array[Dictionary] = [] # Local mirror for UI inspection/history cap


func is_plugin_available() -> bool:
	return ClassDB.class_exists("NobodyWhoModel") and ClassDB.class_exists("NobodyWhoChat")


func is_model_loaded() -> bool:
	return _model != null and _chat != null


func is_loading() -> bool:
	return _is_loading


func is_generating() -> bool:
	return _is_generating


func get_loaded_model_path() -> String:
	return _loaded_path


func get_last_error() -> String:
	return _last_error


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
		return false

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

	var sampler_builder: Object = ClassDB.instantiate("NobodyWhoSamplerBuilder")
	var sampler = sampler_builder.temperature(0.65).top_p(0.9, 1).penalties(64, 1.12, 0.0, 0.0).dist()
	var chat_cfg := {
		"system_prompt": GENIE_SYSTEM_PROMPT,
		"n_ctx": CONTEXT_SIZE,
		"n_threads": 4,
		"sampler": sampler,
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


func ask_genie(raw_prompt: String) -> String:
	var prompt := raw_prompt.strip_edges()
	if prompt.is_empty():
		return ""
	if prompt.length() > MAX_INPUT_CHARS:
		prompt = prompt.substr(0, MAX_INPUT_CHARS)

	if _is_generating or _is_loading:
		return ""

	if not is_model_loaded():
		var ok := await load_model()
		if not ok:
			generation_failed.emit(_last_error)
			return ""

	_is_generating = true
	_cancel_requested = false
	_last_error = ""
	generation_started.emit()

	var stream = await _chat.ask(prompt)
	if stream == null:
		_is_generating = false
		_last_error = "Failed to start text generation stream."
		generation_failed.emit(_last_error)
		return ""

	var accumulated := ""
	while true:
		if _cancel_requested:
			_chat.stop_generation()
			_is_generating = false
			generation_cancelled.emit()
			return accumulated

		var tok = await stream.next_token()
		if tok == null:
			break
		var tok_str := str(tok)
		accumulated += tok_str
		token_received.emit(tok_str)
		if accumulated.length() >= MAX_RESPONSE_CHARS:
			_chat.stop_generation()
			break

	var final_text := accumulated.strip_edges()
	_is_generating = false

	if _cancel_requested:
		generation_cancelled.emit()
		return final_text

	_conversation_turns.append({"role": "user", "content": prompt})
	_conversation_turns.append({"role": "assistant", "content": final_text})
	while _conversation_turns.size() > 12:
		_conversation_turns.pop_front()

	generation_completed.emit(final_text)
	return final_text


func cancel_generation() -> void:
	if _is_generating:
		_cancel_requested = true
		if _chat != null:
			_chat.stop_generation()


func clear_conversation() -> void:
	_conversation_turns.clear()
	if _chat != null:
		await _chat.reset_history()
	history_cleared.emit()


func release_model() -> void:
	if _is_generating and _chat != null:
		_chat.stop_generation()
	_is_generating = false
	_cancel_requested = false
	_chat = null
	_model = null
	_loaded_path = ""


func get_fallback_faq_response(question: String) -> String:
	var q := question.to_lower()
	var prefix := "[Offline FAQ Fallback — Local AI model unavailable]\n"
	if "control" in q or "key" in q or "تحكم" in q or "أزرار" in q:
		return prefix + "P1: A/D Move, W Jump, S Crouch, F Light, G Heavy, H Block, R Special, Left Shift Dash.\nP2: Arrows Move/Jump/Crouch, Numpad 1/2/3 (or J/K/L) Attack/Block, Numpad 0 (or U) Special, Right Shift (or / or O) Dash."
	if "char" in q or "aladdin" in q or "jafar" in q or "genie" in q or "jasmine" in q or "شخصيات" in q:
		return prefix + "4 Fighters: Aladdin (Wind & Lamp Burst), Jafar (Shadow Orb, Shield & Sandstorm), Genie (Cosmic Wave & Burst), Jasmine (Wind Spin & Mirage Dash)."
	if "arena" in q or "stage" in q or "ساحات" in q or "حلبات" in q:
		return prefix + "4 Arenas: Agrabah Marketplace, Royal Palace, Cave of Wonders, and Arabian Desert."
	if "online" in q or "bot" in q or "ai opponent" in q or "أونلاين" in q:
		return prefix + "Only Local 1 VS 1 (two players on one computer) is available in Phase 1. Online Multiplayer and Player VS Bot are planned for future phases."
	return prefix + "Aladdin: Battle of Agrabah is a Local 1 VS 1 Best-of-3 arcade fighter (60s rounds, 100 HP, 100 Energy). Place a .gguf model in models/ to chat with the live NobodyWho Genie AI."
