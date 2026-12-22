extends Node
## Manages active match selection state, character/arena catalogs, and post-match summary.

signal selection_updated

var p1_character_id: String = "aladdin"
var p2_character_id: String = "jafar"
var selected_arena_id: String = "marketplace"
const PLAYER_MODE_SINGLE: int = 1
const PLAYER_MODE_LOCAL: int = 2
const PLAYER_MODE_NETWORK: int = 3
## Player VS AI: P2 is driven by BotController (offline FSM + utility AI, see BotDifficulty).
const COMBAT_AI_IMPLEMENTED: bool = true

var player_mode: int = PLAYER_MODE_LOCAL
## "easy", "medium" or "hard"; used only when player_mode == PLAYER_MODE_SINGLE.
var ai_difficulty: String = BotDifficulty.DEFAULT


func set_ai_difficulty(difficulty_id: String) -> void:
	ai_difficulty = BotDifficulty.normalize(difficulty_id)


func is_vs_ai() -> bool:
	return player_mode == PLAYER_MODE_SINGLE

var last_match_summary: Dictionary = {}
var player_data_path: String = "user://player_data.json"
var player_data: Dictionary = {
	"completed_matches": 0,
	"match_wins": 0,
	"match_losses": 0,
	"last_opponent_id": "jafar",
	"last_arena_id": "marketplace",
}

var _characters: Dictionary = {}
var _character_order: Array[String] = ["aladdin", "jafar", "genie", "jasmine"]
var _arenas: Dictionary = {}
var _arena_order: Array[String] = ["marketplace", "palace", "cave", "desert"]


var _quitting: bool = false


func _ready() -> void:
	# Closing the window goes through quit_game() so the Genie's model loader can finish first.
	get_tree().set_auto_accept_quit(false)
	_load_catalogs()
	load_player_data()
	var uargs := OS.get_cmdline_user_args()
	if "--smoke-test" in uargs or "--smoke-test-ai" in uargs:
		call_deferred("_run_smoke_test", "--smoke-test-ai" in uargs)
	else:
		for a in uargs:
			if a.begins_with("--smoke-test-voice="):
				call_deferred("_run_voice_smoke_test", a.substr(19))


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		quit_game()


## Quits the game safely. A NobodyWho model load cannot be cancelled, and quitting while one
## runs (for example in the first seconds after launch) crashes or hangs the engine, so this
## waits for it via AIService.prepare_for_shutdown() before calling SceneTree.quit().
func quit_game(exit_code: int = 0) -> void:
	if _quitting:
		return
	_quitting = true
	await AIService.prepare_for_shutdown()
	await VoiceRuntime.shutdown()
	get_tree().quit(exit_code)


func _run_smoke_test(test_ai: bool) -> void:
	await get_tree().process_frame
	print("SMOKE_TEST_START chars=", get_all_characters().size(), " arenas=", get_all_arenas().size())
	print("SMOKE_NOBODYWHO_AVAILABLE=", AIService.is_plugin_available())
	var battle_sc: PackedScene = load("res://scenes/gameplay/BattleScene.tscn")
	var b := battle_sc.instantiate()
	b.set("auto_navigate_on_match_end", false)
	get_tree().root.add_child(b)
	await get_tree().process_frame
	var cs_sc: PackedScene = load("res://scenes/menus/CharacterSelect.tscn")
	var ar_sc: PackedScene = load("res://scenes/menus/ArenaSelect.tscn")
	var st_sc: PackedScene = load("res://scenes/menus/SettingsScreen.tscn")
	var gn_sc: PackedScene = load("res://scenes/ai/GenieAssistant.tscn")
	var scenes_ok := (b != null and cs_sc != null and ar_sc != null and st_sc != null and gn_sc != null)
	print("SMOKE_SCENES_OK=", scenes_ok)
	b.queue_free()

	var ai_ok := true
	if test_ai:
		var ok: bool = await AIService.load_model()
		var resp: String = ""
		if ok:
			resp = await AIService.ask_genie("Say hello as Genie in one short sentence.")
		ai_ok = ok and not resp.is_empty()
		print("SMOKE_AI_OK=", ai_ok, " resp=", resp.left(120))
		AIService.release_model()

	print("SMOKE_TEST_RESULT=", "PASS" if (scenes_ok and ai_ok) else "FAIL")
	quit_game(0 if (scenes_ok and ai_ok) else 1)


## Exported-build check of the automatic voice setup: waits until VoiceRuntime has started the
## bundled service and prepared the Whisper model (downloading it if needed), then sends the
## given 16 kHz mono WAV through the same path the MIC button uses after recording.
## "-- --smoke-test-voice=<wav>[,<wav>...] [--smoke-voice-timeout=900] [--smoke-full]"
## --smoke-full also runs the automatic Genie model (Qwen) setup like a normal first launch,
## waits for both models (they download one after the other) and asks the local Genie once.
func _run_voice_smoke_test(wav_list: String) -> void:
	var uargs := OS.get_cmdline_user_args()
	var full := "--smoke-full" in uargs
	var timeout := 1800.0 if full else 900.0
	for a in uargs:
		if a.begins_with("--smoke-voice-timeout="):
			timeout = float(a.substr(22))
	var started := Time.get_ticks_msec()
	var last := ""
	var last_qwen := ""
	var voice_ready_at := -1.0
	var qwen_ready_at := -1.0
	print("SMOKE_VOICE_START mode=", VoiceRuntime.mode, " runtime=", VoiceRuntime.runtime_path, " full=", full)
	if full:
		LocalModelManager.auto_download = true
		LocalModelManager.paused_by_user = false
		if LocalModelManager.state in ["unchecked", "missing", "failed", "paused"]:
			LocalModelManager.check_models()
	while Time.get_ticks_msec() - started < int(timeout * 1000.0):
		var t := (Time.get_ticks_msec() - started) / 1000.0
		var msg := str(VoiceRuntime.get_status()["message"])
		var key := VoiceRuntime.phase + ("" if VoiceRuntime.phase == "downloading" else msg)
		if VoiceRuntime.phase == "downloading":
			key = "dl%d" % int(float(VoiceRuntime.get_status()["progress"]) * 10.0)
		if key != last:
			last = key
			print("SMOKE_VOICE_PHASE t=%.1f phase=%s msg=%s" % [t, VoiceRuntime.phase, msg])
		if VoiceRuntime.is_ready() and voice_ready_at < 0.0:
			voice_ready_at = t
		if full:
			var qs: Dictionary = LocalModelManager.get_status()
			var qkey := str(qs.get("state", "")) + str(qs.get("waiting_for", ""))
			if str(qs.get("state", "")) == "downloading":
				qkey = "dl%d" % int(10.0 * float(qs.get("downloaded", 0)) / maxf(1.0, float(qs.get("total", 1))))
			if qkey != last_qwen:
				last_qwen = qkey
				print("SMOKE_QWEN_PHASE t=%.1f state=%s waiting_for=%s %s" % [t, qs.get("state"), qs.get("waiting_for", ""), ModelSetupBanner.describe(qs)["line"]])
			if LocalModelManager.is_ready() and qwen_ready_at < 0.0:
				qwen_ready_at = t
		var voice_done: bool = VoiceRuntime.phase in ["ready", "disabled", "unavailable"]
		var qwen_done: bool = not full or LocalModelManager.is_ready() or (LocalModelManager.state == "failed" and not LocalModelManager.get_status().has("retry_in_sec"))
		if voice_done and qwen_done:
			break
		await get_tree().create_timer(0.5).timeout
	var st: Dictionary = VoiceRuntime.get_status()
	print("SMOKE_VOICE_READY=", VoiceRuntime.is_ready(), " t=%.1f" % voice_ready_at, " msg=", st["message"], " owned=", st["owned"])
	var ok := VoiceRuntime.is_ready()
	if full:
		print("SMOKE_QWEN_READY=", LocalModelManager.is_ready(), " t=%.1f" % qwen_ready_at, " state=", LocalModelManager.state, " path=", LocalModelManager.get_model_path())
		ok = ok and LocalModelManager.is_ready()
		if ok:
			var loaded: bool = await AIService.load_model()
			var resp: String = await AIService.ask_genie("Say hello as Genie in one short sentence.") if loaded else ""
			print("SMOKE_AI_OK=", loaded and not resp.is_empty(), " resp=", resp.left(120))
			ok = ok and loaded and not resp.is_empty()
	for path in wav_list.split(",", false):
		if not ok:
			break
		var wav := FileAccess.get_file_as_bytes(path)
		var t0 := Time.get_ticks_msec()
		var r: Dictionary = await AIService.transcribe_speech(wav, "auto")
		print("SMOKE_VOICE_TEXT file=%s ok=%s lang=%s ms=%d text=%s error=%s" % [path.get_file(), r["ok"], r["language"],
			Time.get_ticks_msec() - t0, r["text"], r["error"]])
		ok = ok and bool(r["ok"])
	print("SMOKE_TEST_RESULT=", "PASS" if ok else "FAIL")
	quit_game(0 if ok else 1)


func _load_catalogs() -> void:
	_characters.clear()
	for cid in _character_order:
		var path := "res://resources/characters/%s.tres" % cid
		if ResourceLoader.exists(path):
			var res := load(path)
			if res is CharacterData:
				_characters[cid] = res

	_arenas.clear()
	for aid in _arena_order:
		var path := "res://resources/arenas/%s.tres" % aid
		if ResourceLoader.exists(path):
			var res := load(path)
			if res is ArenaData:
				_arenas[aid] = res


func reload_catalogs() -> void:
	_load_catalogs()


func get_all_characters() -> Array[CharacterData]:
	if _characters.is_empty():
		_load_catalogs()
	var list: Array[CharacterData] = []
	for cid in _character_order:
		if _characters.has(cid):
			list.append(_characters[cid])
	return list


func get_character(cid: String) -> CharacterData:
	if _characters.is_empty():
		_load_catalogs()
	return _characters.get(cid, _characters.get("aladdin"))


func get_all_arenas() -> Array[ArenaData]:
	if _arenas.is_empty():
		_load_catalogs()
	var list: Array[ArenaData] = []
	for aid in _arena_order:
		if _arenas.has(aid):
			list.append(_arenas[aid])
	return list


func get_arena(aid: String) -> ArenaData:
	if _arenas.is_empty():
		_load_catalogs()
	return _arenas.get(aid, _arenas.get("marketplace"))


func set_selected_characters(p1_id: String, p2_id: String) -> void:
	p1_character_id = p1_id
	p2_character_id = p2_id
	selection_updated.emit()


func set_selected_arena(arena_id: String) -> void:
	selected_arena_id = arena_id
	selection_updated.emit()


func set_match_summary(summary: Dictionary) -> void:
	last_match_summary = summary.duplicate(true)


func record_completed_match(summary: Dictionary) -> void:
	player_data["completed_matches"] = int(player_data.get("completed_matches", 0)) + 1
	if int(summary.get("winner_player_id", 0)) == 1:
		player_data["match_wins"] = int(player_data.get("match_wins", 0)) + 1
	else:
		player_data["match_losses"] = int(player_data.get("match_losses", 0)) + 1
	var opponent_id := str(summary.get("p2_character_id", p2_character_id))
	var arena_id := str(summary.get("arena_id", selected_arena_id))
	player_data["last_opponent_id"] = opponent_id if _characters.has(opponent_id) else "jafar"
	player_data["last_arena_id"] = arena_id if _arenas.has(arena_id) else "marketplace"
	save_player_data()


func load_player_data() -> void:
	player_data = {
		"completed_matches": 0,
		"match_wins": 0,
		"match_losses": 0,
		"last_opponent_id": "jafar",
		"last_arena_id": "marketplace",
	}
	if not FileAccess.file_exists(player_data_path):
		return
	var file := FileAccess.open(player_data_path, FileAccess.READ)
	if file == null:
		return
	var json := JSON.new()
	var parse_error := json.parse(file.get_as_text())
	file.close()
	if parse_error != OK or not json.data is Dictionary:
		return
	var parsed: Dictionary = json.data
	player_data["completed_matches"] = maxi(0, int(parsed.get("completed_matches", 0)))
	player_data["match_wins"] = maxi(0, int(parsed.get("match_wins", 0)))
	player_data["match_losses"] = maxi(0, int(parsed.get("match_losses", 0)))
	var opponent := str(parsed.get("last_opponent_id", "jafar"))
	var arena := str(parsed.get("last_arena_id", "marketplace"))
	player_data["last_opponent_id"] = opponent if _characters.has(opponent) else "jafar"
	player_data["last_arena_id"] = arena if _arenas.has(arena) else "marketplace"


func save_player_data() -> bool:
	var file := FileAccess.open(player_data_path, FileAccess.WRITE)
	if file == null:
		push_warning("Unable to save player data: %s" % error_string(FileAccess.get_open_error()))
		return false
	file.store_string(JSON.stringify(player_data, "\t"))
	file.close()
	return true
