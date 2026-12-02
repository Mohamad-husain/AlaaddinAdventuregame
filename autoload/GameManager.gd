extends Node
## Manages active match selection state, character/arena catalogs, and post-match summary.

signal selection_updated

var p1_character_id: String = "aladdin"
var p2_character_id: String = "jafar"
var selected_arena_id: String = "marketplace"

var last_match_summary: Dictionary = {}

var _characters: Dictionary = {}
var _character_order: Array[String] = ["aladdin", "jafar", "genie", "jasmine"]
var _arenas: Dictionary = {}
var _arena_order: Array[String] = ["marketplace", "palace", "cave", "desert"]


func _ready() -> void:
	_load_catalogs()
	var uargs := OS.get_cmdline_user_args()
	if "--smoke-test" in uargs or "--smoke-test-ai" in uargs:
		call_deferred("_run_smoke_test", "--smoke-test-ai" in uargs)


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
	get_tree().quit(0 if (scenes_ok and ai_ok) else 1)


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
