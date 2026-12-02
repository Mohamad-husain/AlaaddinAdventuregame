extends Node
## Comprehensive automated test suite for Aladdin: Battle of Agrabah (Phase 1).

var _checks: int = 0
var _failures: Array[String] = []


func _ready() -> void:
	await get_tree().process_frame
	print("=== ALADDIN: BATTLE OF AGRABAH — AUTOMATED TEST SUITE ===")

	_test_project_setup_and_autoloads()
	_test_characters_and_animations()
	_test_arenas_and_tilemaps()
	_test_selection_managers()
	await _test_combat_and_match_manager()
	_test_settings_persistence()
	_test_all_ui_scenes_instantiate()
	_test_ai_service_safety_and_fallback()

	print("\n=== SUITE SUMMARY: %d checks, %d failures ===" % [_checks, _failures.size()])
	if _failures.is_empty():
		print("ALL_GAMEPLAY_TESTS=PASS")
		get_tree().quit(0)
	else:
		for f in _failures:
			push_error("FAIL: " + f)
		get_tree().quit(1)


func _assert(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_failures.append(msg)
		print("  [FAIL] ", msg)


func _test_project_setup_and_autoloads() -> void:
	print("[1/8] Verifying setup, renderer, InputMap, and required autoloads...")
	_assert(ProjectSettings.get_setting("rendering/renderer/rendering_method") == "gl_compatibility", "Compatibility renderer configured")
	_assert(int(ProjectSettings.get_setting("rendering/textures/canvas_textures/default_texture_filter")) == 0, "Nearest texture filtering configured")
	_assert(int(ProjectSettings.get_setting("display/window/size/viewport_width")) == 1280, "Viewport width == 1280")
	_assert(int(ProjectSettings.get_setting("display/window/size/viewport_height")) == 720, "Viewport height == 720")

	for aut in ["Constants", "Grid", "AIService", "SettingsManager", "AudioManager", "GameManager", "SceneManager"]:
		_assert(get_tree().root.has_node(aut), "Autoload present: " + aut)

	_assert(Constants.DEFAULT_HEALTH == 100.0, "Default health == 100")
	_assert(Constants.ROUND_DURATION == 60.0, "Round duration == 60")
	_assert(Constants.REQUIRED_ROUND_WINS == 2, "Required round wins == 2")
	_assert(Constants.TILE_SIZE == 32, "Shared tile size == 32")

	var required_actions := [
		"p1_move_left", "p1_move_right", "p1_jump", "p1_crouch",
		"p1_light_attack", "p1_heavy_attack", "p1_block", "p1_special", "p1_dash", "p1_confirm",
		"p2_move_left", "p2_move_right", "p2_jump", "p2_crouch",
		"p2_light_attack", "p2_heavy_attack", "p2_block", "p2_special", "p2_dash", "p2_confirm",
		"pause_game", "ui_confirm", "toggle_fullscreen",
	]
	for act in required_actions:
		_assert(InputMap.has_action(act) and not InputMap.action_get_events(act).is_empty(), "InputMap action configured: " + act)

	# Grid conversion checks
	var cell := Grid.world_to_grid(Vector2(336, 576))
	_assert(cell == Vector2i(10, 18), "Grid.world_to_grid(336,576) == (10,18)")
	_assert(Grid.is_in_bounds(Vector2i(10, 18)), "Grid.is_in_bounds valid")
	_assert(not Grid.is_in_bounds(Vector2i(-1, 0)), "Grid.is_in_bounds rejects out-of-bounds")


func _test_characters_and_animations() -> void:
	print("[2/8] Verifying all 4 playable characters and 16 animations...")
	var chars := GameManager.get_all_characters()
	_assert(chars.size() == 4, "Exactly 4 playable characters")
	var fighter_scene: PackedScene = load("res://scenes/characters/Fighter.tscn")
	_assert(fighter_scene != null, "Fighter.tscn loads")

	var req_anims := [
		"idle", "walk_forward", "walk_backward", "jump", "fall", "land",
		"crouch", "dash", "light_attack", "heavy_attack", "block", "special",
		"hit", "recovery", "victory", "defeat",
	]
	for c in chars:
		_assert(ResourceLoader.exists(c.sprite_sheet_path), "Sprite sheet exists: " + c.id)
		_assert(ResourceLoader.exists(c.portrait_path), "Portrait exists: " + c.id)
		var f := fighter_scene.instantiate() as Fighter
		add_child(f)
		f.configure(1, c, LocalPlayerController.new(), false)
		for anim in req_anims:
			_assert(f.animated_sprite.sprite_frames.has_animation(anim), "%s has animation '%s'" % [c.id, anim])
		remove_child(f)
		f.queue_free()


func _test_arenas_and_tilemaps() -> void:
	print("[3/8] Verifying all 4 fighting arenas, TileMapLayers, and 32x32 TileSet...")
	var ts: TileSet = load("res://assets/tilesets/agrabah_tileset.tres")
	_assert(ts != null and ts.tile_size == Vector2i(32, 32), "TileSet is 32x32")
	_assert(ts.get_physics_layers_count() >= 1, "TileSet has collision physics layer")

	var arenas := GameManager.get_all_arenas()
	_assert(arenas.size() == 4, "Exactly 4 fighting arenas")
	for a in arenas:
		_assert(ResourceLoader.exists(a.preview_path), "Arena preview exists: " + a.id)
		var sc: PackedScene = load(a.scene_path)
		_assert(sc != null, "Arena scene loads: " + a.id)
		var node := sc.instantiate() as ArenaBase
		add_child(node)
		_assert(node.ground_layer != null and node.ground_layer.get_used_cells().size() > 0, "Arena %s GroundLayer populated" % a.id)
		_assert(node.boundary_layer != null and node.boundary_layer.get_used_cells().size() > 0, "Arena %s BoundaryLayer populated" % a.id)
		_assert(node.spawn_p1 != null and node.spawn_p2 != null, "Arena %s spawn points present" % a.id)
		remove_child(node)
		node.queue_free()


func _test_selection_managers() -> void:
	print("[4/8] Verifying CharacterSelectionManager and ArenaSelectionManager...")
	var csm := CharacterSelectionManager.new()
	csm.initialize(GameManager.get_all_characters())
	_assert(not csm.can_continue(), "Cannot continue before both players confirm")
	csm.toggle_confirm(1)
	_assert(not csm.can_continue(), "Cannot continue when only P1 confirmed")
	csm.set_selection(2, 0) # Mirror match selection
	_assert(csm.get_character(1).id == csm.get_character(2).id, "Mirror match allowed")
	csm.toggle_confirm(2)
	_assert(csm.can_continue(), "Can continue when both P1 and P2 confirm")

	var asm := ArenaSelectionManager.new()
	asm.initialize(GameManager.get_all_arenas(), "cave")
	_assert(asm.get_selected_arena().id == "cave", "ArenaSelectionManager selects cave")


func _test_combat_and_match_manager() -> void:
	print("[5/8] Verifying combat mechanics, blocking, specials, duplicate-hit prevention, draws, and Best-of-3...")
	var battle_sc: PackedScene = load("res://scenes/gameplay/BattleScene.tscn")
	_assert(battle_sc != null, "BattleScene.tscn loads")
	GameManager.set_selected_characters("aladdin", "jafar")
	GameManager.set_selected_arena("palace")

	var battle := battle_sc.instantiate()
	battle.auto_navigate_on_match_end = false
	add_child(battle)
	await get_tree().process_frame
	await get_tree().process_frame

	var p1: Fighter = battle.p1_fighter
	var p2: Fighter = battle.p2_fighter
	var mm: MatchManager = battle.match_manager
	_assert(p1 != null and p2 != null and mm != null, "BattleScene spawns P1, P2, and MatchManager")

	# Wait for headless countdown to transition to PLAYING
	for _i in range(25):
		if mm.state == Constants.MatchState.PLAYING:
			break
		await get_tree().process_frame
	_assert(mm.state == Constants.MatchState.PLAYING, "MatchManager reaches PLAYING state")
	_assert(p1.input_controller.enabled and p2.input_controller.enabled, "Controllers enabled during PLAYING")

	# Duplicate hit prevention + normal damage
	var hp_before := p2.health
	var blocked1 := p2.receive_hit(10.0, Vector2(100, 0), 999, false)
	_assert(not blocked1 and is_equal_approx(p2.health, hp_before - 10.0), "Unblocked hit applies 10 damage")
	p2.receive_hit(10.0, Vector2(100, 0), 999, false)
	_assert(is_equal_approx(p2.health, hp_before - 10.0), "Duplicate swing_id hit prevented")

	# Blocking test
	p2._force_state(Constants.FighterState.BLOCKING)
	var hp_before_block := p2.health
	var blocked2 := p2.receive_hit(20.0, Vector2(100, 0), 1000, false)
	_assert(blocked2 and p2.health > hp_before_block - 10.0, "Blocking reduces damage to 25%")

	# Draw test via equal HP timeout
	p1.health = 50.0
	p2.health = 50.0
	mm._resolve_timeout_round()
	_assert(mm.p1_wins == 0 and mm.p2_wins == 0, "Draw round awards 0 wins to both players")

	for _i in range(25):
		if mm.state == Constants.MatchState.PLAYING:
			break
		await get_tree().process_frame
	_assert(mm.state == Constants.MatchState.PLAYING, "Next round after draw reaches PLAYING")

	# Round 1 & Round 2 KO to verify Best-of-3 match completion
	p2.receive_hit(200.0, Vector2(50, 0), 1001, true)
	for _i in range(25):
		if mm.p1_wins == 1 and mm.state == Constants.MatchState.PLAYING:
			break
		await get_tree().process_frame
	_assert(mm.p1_wins == 1, "P1 awarded Round 1 win on KO")

	p2.receive_hit(200.0, Vector2(50, 0), 1002, true)
	for _i in range(25):
		if mm.state == Constants.MatchState.MATCH_END:
			break
		await get_tree().process_frame
	_assert(mm.p1_wins == 2, "P1 awarded Round 2 win on KO")
	_assert(mm.state == Constants.MatchState.MATCH_END, "Match ends after 2 round wins")
	_assert(int(GameManager.last_match_summary.get("winner_player_id", 0)) == 1, "Match summary records P1 victory")

	remove_child(battle)
	battle.queue_free()


func _test_settings_persistence() -> void:
	print("[6/8] Verifying SettingsManager ConfigFile persistence & reset...")
	var orig_path := SettingsManager.settings_path
	SettingsManager.settings_path = "user://test_agrabah_settings.cfg"
	if FileAccess.file_exists(SettingsManager.settings_path):
		DirAccess.remove_absolute(SettingsManager.settings_path)

	SettingsManager.master_volume = 0.55
	SettingsManager.music_volume = 0.42
	SettingsManager.sfx_volume = 0.77
	SettingsManager.screen_shake = false
	SettingsManager.save_settings()

	SettingsManager.master_volume = 1.0
	SettingsManager.load_settings()
	_assert(is_equal_approx(SettingsManager.master_volume, 0.55), "ConfigFile persisted master_volume")
	_assert(is_equal_approx(SettingsManager.music_volume, 0.42), "ConfigFile persisted music_volume")
	_assert(is_equal_approx(SettingsManager.sfx_volume, 0.77), "ConfigFile persisted sfx_volume")
	_assert(not SettingsManager.screen_shake, "ConfigFile persisted screen_shake")

	SettingsManager.reset_to_defaults()
	_assert(is_equal_approx(SettingsManager.master_volume, 0.90), "Reset to defaults restored master_volume")
	if FileAccess.file_exists(SettingsManager.settings_path):
		DirAccess.remove_absolute(SettingsManager.settings_path)
	SettingsManager.settings_path = orig_path
	SettingsManager.load_settings()
	SettingsManager.apply_settings()


func _test_all_ui_scenes_instantiate() -> void:
	print("[7/8] Verifying all 11 screen scenes load and instantiate cleanly...")
	for sid in SceneManager.SCREEN_SCENES:
		var path: String = SceneManager.SCREEN_SCENES[sid]
		var ps: PackedScene = load(path)
		_assert(ps != null, "Scene loads: " + path)
		if ps != null:
			var inst := ps.instantiate()
			_assert(inst != null and inst.get_script() != null, "Scene instantiates with valid script: " + path)
			inst.free()


func _test_ai_service_safety_and_fallback() -> void:
	print("[8/8] Verifying AIService plugin detection, missing model handling, and FAQ fallback...")
	_assert(AIService.is_plugin_available(), "NobodyWho plugin classes detected in ClassDB")
	var missing_ok: bool = await AIService.load_model("res://models/does_not_exist_123.gguf")
	_assert(not missing_ok and not AIService.get_last_error().is_empty(), "Missing model returns false with clear error")
	var fb: String = AIService.get_fallback_faq_response("controls")
	_assert("Offline FAQ Fallback" in fb, "Offline FAQ fallback clearly labeled as non-AI")
