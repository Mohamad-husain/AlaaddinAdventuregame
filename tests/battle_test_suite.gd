extends Node
## Comprehensive automated test suite for Aladdin: Battle of Agrabah (Phase 1).

var _checks: int = 0
var _failures: Array[String] = []
var _original_player_data_path: String


func _ready() -> void:
	await get_tree().process_frame
	_original_player_data_path = GameManager.player_data_path
	GameManager.player_data_path = "user://test_agrabah_player_data.json"
	if FileAccess.file_exists(GameManager.player_data_path):
		DirAccess.remove_absolute(GameManager.player_data_path)
	print("=== ALADDIN: BATTLE OF AGRABAH — AUTOMATED TEST SUITE ===")

	_test_project_setup_and_autoloads()
	_test_characters_and_animations()
	_test_arenas_and_tilemaps()
	_test_selection_managers()
	await _test_combat_and_match_manager()
	_test_settings_persistence()
	_test_player_data_persistence()
	await _test_all_ui_scenes_instantiate()
	await _test_match_result_screen()
	_test_ai_service_safety_and_fallback()
	if FileAccess.file_exists(GameManager.player_data_path):
		DirAccess.remove_absolute(GameManager.player_data_path)
	GameManager.player_data_path = _original_player_data_path
	GameManager.load_player_data()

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
	print("[1/9] Verifying setup, renderer, InputMap, and required autoloads...")
	_assert(ProjectSettings.get_setting("rendering/renderer/rendering_method") == "gl_compatibility", "Compatibility renderer configured")
	_assert(int(ProjectSettings.get_setting("rendering/textures/canvas_textures/default_texture_filter")) == 1, "Linear default for illustrated artwork")
	_assert(int(ProjectSettings.get_setting("display/window/size/viewport_width")) == 1280, "Viewport width == 1280")
	_assert(int(ProjectSettings.get_setting("display/window/size/viewport_height")) == 720, "Viewport height == 720")
	_assert(int(ProjectSettings.get_setting("physics/common/physics_ticks_per_second")) == 60, "Physics tick rate == 60")
	_assert(ProjectSettings.get_setting("layer_names/2d_physics/layer_1") == "World Geometry", "World collision layer is named")

	for aut in ["Constants", "Grid", "AIService", "SettingsManager", "AudioManager", "GameManager", "SceneManager"]:
		_assert(get_tree().root.has_node(aut), "Autoload present: " + aut)

	_assert(Constants.DEFAULT_HEALTH == 100.0, "Default health == 100")
	_assert(Constants.ROUND_DURATION == 60.0, "Round duration == 60")
	_assert(Constants.TOTAL_MATCH_ROUNDS == 3, "Matches contain exactly three rounds")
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
	print("[2/9] Verifying all 4 playable characters and 16 animations...")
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
	print("[3/9] Verifying all 4 fighting arenas, Grid-built TileMapLayers, terrain sets, and 32x32 TileSet...")
	var ts: TileSet = load("res://resources/tilesets/agrabah_tileset.tres")
	_assert(ts != null and ts.tile_size == Vector2i(32, 32), "TileSet is 32x32")
	_assert(ts.get_physics_layers_count() >= 1, "TileSet has collision physics layer")
	_assert(ts.get_terrain_sets_count() == 1 and ts.get_terrains_count(0) == 4, "TileSet defines the four arena surface terrains")

	var arenas := GameManager.get_all_arenas()
	_assert(arenas.size() == 4, "Exactly 4 fighting arenas")
	for a in arenas:
		_assert(ResourceLoader.exists(a.preview_path), "Arena preview exists: " + a.id)
		var sc: PackedScene = load(a.scene_path)
		_assert(sc != null, "Arena scene loads: " + a.id)
		var node := sc.instantiate() as ArenaBase
		add_child(node)
		_assert(node.ground_layer != null and node.ground_layer.get_used_cells().size() > 0, "Arena %s GroundLayer populated from Grid" % a.id)
		_assert(node.env_layer != null and node.env_layer.get_used_cells().size() > 0, "Arena %s static platform layer populated from Grid" % a.id)
		_assert(node.boundary_layer != null and node.boundary_layer.get_used_cells().size() > 0, "Arena %s BoundaryLayer populated from Grid" % a.id)
		_assert(not node.ground_layer.collision_enabled and node.boundary_layer.collision_enabled and Grid.geometry_surfaces.size() > 0, "Arena %s uses Grid-derived surfaces and TileSet boundary colliders" % a.id)
		_assert(node.spawn_p1 != null and node.spawn_p2 != null, "Arena %s spawn points present" % a.id)
		_assert(Grid.spawn_cells.has(1) and Grid.spawn_cells.has(2), "Arena %s spawn metadata registered" % a.id)
		var ground_cell := node.ground_layer.get_used_cells()[0]
		var ground_data := node.ground_layer.get_cell_tile_data(ground_cell)
		_assert(not bool(ground_data.get_custom_data("walkable")) and str(ground_data.get_custom_data("tile_kind")) == "ground", "Arena %s ground custom data matches Grid" % a.id)
		_assert(str(ground_data.get_custom_data("surface")) == Grid.arena_surface_names[a.tile_row] and node.ground_layer.get_cell_atlas_coords(ground_cell).y == a.tile_row, "Arena %s uses its matching surface terrain row" % a.id)
		_assert(_arena_platform_steps_reachable(node, a.id), "Arena %s platform rises fit Aladdin's jump arcs" % a.id)
		remove_child(node)
		node.queue_free()


func _test_selection_managers() -> void:
	print("[4/9] Verifying CharacterSelectionManager and ArenaSelectionManager...")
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
	print("[5/9] Verifying combat mechanics, blocking, specials, duplicate-hit prevention, draws, and Best-of-3...")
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
	_assert(_life_lamps_are_full(battle.hud, 1) and _life_lamps_are_full(battle.hud, 2), "All six life lamps start full")
	var round_label: Label = battle.hud.get_node("%RoundLabel")
	var timer_frame: TextureRect = battle.hud.get_node("TopMargin/TopRow/CenterClock/TimerFrame")
	_assert(battle.hud.get_node("TopMargin/TopRow/P1Box/P1PortraitFrame").custom_minimum_size == Vector2(90, 95), "P1 portrait frame is compact")
	_assert(battle.hud.get_node("TopMargin/TopRow/P2Box/P2PortraitFrame").custom_minimum_size == Vector2(90, 95), "P2 portrait frame is compact")
	_assert(battle.hud.get_node("%P1Name").text == "ALADDIN" and battle.hud.get_node("%P2Name").text == "JAFAR", "HUD displays names without P1/P2 prefixes")
	_assert(battle.hud.get_node_or_null("%SettingsButton") != null and battle.hud.get_node_or_null("%PauseButton") != null and battle.pause_overlay.get_node("%BtnSettings") != null, "Settings and Pause buttons are present, with settings also in the Pause Menu")
	_assert(round_label.text == "ROUND 1/3", "HUD shows round 1 of 3")
	_assert(round_label.get_global_rect().end.y <= timer_frame.get_global_rect().position.y, "Round label sits above the timer frame")
	battle.hud.show_announcement("FIGHT!")
	_assert(battle.hud.announcement_panel.get_theme_stylebox("panel") is StyleBoxEmpty and not battle.hud.announcement_eyebrow.visible, "FIGHT! displays without its panel background")
	battle.hud.show_announcement("ROUND 1")
	_assert(not battle.hud.announcement_panel.get_theme_stylebox("panel") is StyleBoxEmpty, "Round announcement restores its panel styling")
	battle.hud.show_announcement("")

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

	var arena_node := battle.arena_holder.get_child(0) as ArenaBase
	var countdown_events: Array[String] = []
	mm.countdown_tick.connect(func(text: String): countdown_events.append(text))
	for scenario in [
		{"name": "P1 2-0", "outcomes": [1, 1], "p1": 2, "p2": 0},
		{"name": "P2 2-0", "outcomes": [2, 2], "p1": 0, "p2": 2},
		{"name": "P1 2-1", "outcomes": [1, 2, 1], "p1": 2, "p2": 1},
		{"name": "P2 2-1", "outcomes": [2, 1, 2], "p1": 1, "p2": 2},
	]:
		await _run_match_scenario(mm, p1, p2, arena_node, scenario["outcomes"])
		_assert(mm.state == Constants.MatchState.MATCH_END, "%s ends after its decisive result" % scenario["name"])
		_assert(mm.p1_wins == scenario["p1"] and mm.p2_wins == scenario["p2"], "%s score is correct" % scenario["name"])
		_assert(mm.round_history.size() == scenario["outcomes"].size(), "%s records only played rounds" % scenario["name"])
		_assert(int(GameManager.last_match_summary.get("winner_player_id", 0)) == (1 if scenario["p1"] > scenario["p2"] else 2), "%s records the correct winner" % scenario["name"])
		_assert(battle.hud.get_node("%RoundLabel").text == "ROUND 3/3" if scenario["outcomes"].size() == 3 else battle.hud.get_node("%RoundLabel").text == "ROUND 2/3", "%s HUD reports its final round" % scenario["name"])

	await _run_match_scenario(mm, p1, p2, arena_node, [0, 0, 1, 1])
	_assert(mm.p1_wins == 2 and mm.p2_wins == 0 and mm.round_history.size() == 4, "Draws award no score and add sudden-death rounds until first-to-two")
	_assert("TIEBREAKER ROUND" in countdown_events and battle.hud.get_node("%RoundLabel").text == "TIEBREAKER 4", "Tiebreaker countdown and HUD are explicit")
	_assert(_life_lamps_are_full(battle.hud, 1) and _is_empty_lamp(battle.hud.get_node("%P2Life2")) and _is_empty_lamp(battle.hud.get_node("%P2Life3")), "Only the two losses, not drawn rounds, empty round-loss lamps")

	remove_child(battle)
	battle.queue_free()


func _life_lamps_are_full(hud: Control, player_id: int) -> bool:
	for i in range(1, 4):
		var node_name := "P%dLife%d" % [player_id, i]
		if _is_empty_lamp(hud.get_node("%" + node_name)):
			return false
	return true


func _is_empty_lamp(node: Node) -> bool:
	var icon := node as TextureRect
	return icon != null and icon.texture != null and icon.texture.resource_path.ends_with("lamp_empty.png")


func _run_match_scenario(mm: MatchManager, p1: Fighter, p2: Fighter, arena: ArenaBase, outcomes: Array) -> void:
	mm.setup_match(p1, p2, arena.spawn_p1.global_position, arena.spawn_p2.global_position)
	mm.start_match()
	await _wait_until_round_playing(mm)
	for i in range(outcomes.size()):
		await mm._finish_round(int(outcomes[i]), "Test outcome")
		if i + 1 < outcomes.size():
			await _wait_until_round_playing(mm)
			_assert(is_equal_approx(p1.health, p1.max_health) and is_equal_approx(p2.health, p2.max_health), "Round restart restores fighter health")
			_assert(p1.global_position.distance_to(mm._spawn_p1) < 1.0 and p2.global_position.distance_to(mm._spawn_p2) < 1.0, "Round restart restores safe spawn positions")


func _wait_until_round_playing(mm: MatchManager) -> void:
	for _i in range(30):
		if mm.state == Constants.MatchState.PLAYING or mm.state == Constants.MatchState.MATCH_END:
			return
		await get_tree().process_frame


func _test_settings_persistence() -> void:
	print("[6/9] Verifying SettingsManager ConfigFile persistence & reset...")
	var orig_path := SettingsManager.settings_path
	SettingsManager.settings_path = "user://test_agrabah_settings.cfg"
	if FileAccess.file_exists(SettingsManager.settings_path):
		DirAccess.remove_absolute(SettingsManager.settings_path)

	SettingsManager.master_volume = 0.55
	SettingsManager.music_volume = 0.42
	SettingsManager.sfx_volume = 0.77
	SettingsManager.screen_shake = false
	SettingsManager.fullscreen = true
	SettingsManager.resolution = Vector2i(1600, 900)
	SettingsManager.custom_bindings["p1_jump"] = KEY_I
	SettingsManager.save_settings()

	SettingsManager.master_volume = 1.0
	SettingsManager.load_settings()
	_assert(is_equal_approx(SettingsManager.master_volume, 0.55), "ConfigFile persisted master_volume")
	_assert(is_equal_approx(SettingsManager.music_volume, 0.42), "ConfigFile persisted music_volume")
	_assert(is_equal_approx(SettingsManager.sfx_volume, 0.77), "ConfigFile persisted sfx_volume")
	_assert(not SettingsManager.screen_shake, "ConfigFile persisted screen_shake")
	_assert(SettingsManager.fullscreen and SettingsManager.resolution == Vector2i(1600, 900), "ConfigFile persisted fullscreen and resolution")
	_assert(int(SettingsManager.custom_bindings.get("p1_jump", 0)) == KEY_I, "ConfigFile persisted custom input binding")

	SettingsManager.reset_to_defaults()
	_assert(is_equal_approx(SettingsManager.master_volume, 0.90), "Reset to defaults restored master_volume")
	if FileAccess.file_exists(SettingsManager.settings_path):
		DirAccess.remove_absolute(SettingsManager.settings_path)
	SettingsManager.settings_path = orig_path
	SettingsManager.load_settings()
	SettingsManager.apply_settings()


func _test_player_data_persistence() -> void:
	print("[6b/10] Verifying FileAccess player progress persistence and corrupt-file recovery...")
	if FileAccess.file_exists(GameManager.player_data_path):
		DirAccess.remove_absolute(GameManager.player_data_path)
	GameManager.load_player_data()
	GameManager.record_completed_match({"winner_player_id": 1, "p2_character_id": "genie", "arena_id": "cave"})
	_assert(GameManager.player_data["completed_matches"] == 1 and GameManager.player_data["match_wins"] == 1, "Completed match win saved")
	_assert(GameManager.player_data["last_opponent_id"] == "genie" and GameManager.player_data["last_arena_id"] == "cave", "Last opponent and arena saved")
	GameManager.load_player_data()
	_assert(GameManager.player_data["completed_matches"] == 1, "FileAccess player data reloads after reconstruction")
	var corrupt := FileAccess.open(GameManager.player_data_path, FileAccess.WRITE)
	corrupt.store_string("{not valid json")
	corrupt.close()
	GameManager.load_player_data()
	_assert(GameManager.player_data["completed_matches"] == 0 and GameManager.player_data["last_arena_id"] == "marketplace", "Missing or corrupt player file safely restores defaults")


func _test_all_ui_scenes_instantiate() -> void:
	print("[7/9] Verifying all 11 screen scenes load and instantiate cleanly...")
	for sid in SceneManager.SCREEN_SCENES:
		var path: String = SceneManager.SCREEN_SCENES[sid]
		var ps: PackedScene = load(path)
		_assert(ps != null, "Scene loads: " + path)
		if ps != null:
			var inst := ps.instantiate()
			_assert(inst != null and inst.get_script() != null, "Scene instantiates with valid script: " + path)
			inst.free()
	var menu_scene: PackedScene = load("res://scenes/menus/MainMenu.tscn")
	var menu := menu_scene.instantiate()
	add_child(menu)
	await get_tree().process_frame
	_assert(not menu.get_node("%BtnOnePlayer").disabled and menu.get_node("%BtnOnePlayer").text == "PLAYER VS AI", "Player VS AI is available in the mode dialog")
	_assert(menu.get_node_or_null("%BtnEasy") != null and menu.get_node_or_null("%BtnMedium") != null and menu.get_node_or_null("%BtnHard") != null, "Easy/Medium/Hard difficulty buttons exist")
	_assert(not menu.get_node("%BtnTwoPlayers").disabled, "Local Multiplayer remains available")
	remove_child(menu)
	menu.queue_free()
	var old_mode := GameManager.player_mode
	GameManager.player_mode = GameManager.PLAYER_MODE_SINGLE
	var battle_scene: PackedScene = load("res://scenes/gameplay/BattleScene.tscn")
	var ai_battle := battle_scene.instantiate()
	ai_battle.auto_navigate_on_match_end = false
	add_child(ai_battle)
	await get_tree().process_frame
	_assert(ai_battle.get("p1_fighter") != null and ai_battle.p2_fighter.input_controller is BotController and ai_battle.p1_fighter.input_controller is LocalPlayerController, "Player VS AI starts a real match with a bot-controlled P2")
	remove_child(ai_battle)
	ai_battle.queue_free()
	GameManager.player_mode = old_mode


func _arena_platform_steps_reachable(arena: ArenaBase, arena_id: String) -> bool:
	var jump_velocity := absf(GameManager.get_character("aladdin").jump_velocity)
	var max_jump_height := pow(jump_velocity, 2.0) / (2.0 * Constants.GRAVITY)
	var support_tops: Array[float] = [600.0]
	var layout_path := "res://assets/arenas/%s/layout.json" % ArenaBase.ARENA_DIRS[arena_id]
	var layout: Dictionary = arena._load_layout(layout_path)
	var platforms := arena._platform_rects_for_arena(arena_id, layout)
	if arena_id == "desert":
		var moving: Dictionary = layout.get("moving_platform", {})
		var values: Array = moving.get("rect", [])
		if values.size() == 4:
			platforms.append(Rect2(float(values[0]), float(values[1]), float(values[2]), float(values[3])))
	for platform in platforms:
		var target_top: float = platform.position.y
		var reachable_from_lower_support := false
		for support_top in support_tops:
			if support_top > target_top and support_top - target_top <= max_jump_height:
				reachable_from_lower_support = true
				break
		if not reachable_from_lower_support:
			return false
		support_tops.append(target_top)
	return true


func _test_ai_service_safety_and_fallback() -> void:
	print("[9/9] Verifying AIService plugin detection, missing model handling, and FAQ fallback...")
	_assert(AIService.is_plugin_available(), "NobodyWho plugin classes detected in ClassDB")
	var missing_ok: bool = await AIService.load_model("res://models/does_not_exist_123.gguf")
	_assert(not missing_ok and not AIService.get_last_error().is_empty(), "Missing model returns false with clear error")
	var fb: String = AIService.get_fallback_faq_response("controls")
	_assert("Offline FAQ Fallback" in fb, "Offline FAQ fallback clearly labeled as non-AI")


func _test_match_result_screen() -> void:
	print("[8/9] Verifying Match Result winner, score, selected arena, game mode, and buttons...")
	var result_scene: PackedScene = load("res://scenes/menus/MatchResultScreen.tscn")
	var prior_p1 := GameManager.p1_character_id
	var prior_p2 := GameManager.p2_character_id
	var prior_arena := GameManager.selected_arena_id
	var prior_mode := GameManager.player_mode
	var arena_ids := ["marketplace", "palace", "cave", "desert"]
	var character_ids := ["aladdin", "jafar", "genie", "jasmine"]
	for i in range(character_ids.size()):
		var char_id: String = character_ids[i]
		var arena_id: String = arena_ids[i]
		GameManager.set_selected_characters("aladdin", char_id)
		GameManager.set_selected_arena(arena_id)
		GameManager.player_mode = 2
		GameManager.set_match_summary({
			"winner_player_id": 2,
			"winner_character_id": char_id,
			"arena_id": arena_id,
			"p1_wins": 1,
			"p2_wins": 2,
		})
		var screen := result_scene.instantiate()
		add_child(screen)
		await get_tree().process_frame
		_assert(screen.get_node("%WinnerTitle").text == "PLAYER 2 WINS", "Local result names P2 as winner")
		_assert(screen.get_node("%WinnerName").text == GameManager.get_character(char_id).display_name.to_upper(), "Result screen names the actual winner: " + char_id)
		_assert(screen.get_node("%ScoreLabel").text == "1  —  2", "Result screen displays the actual 1-2 score")
		var arena_root := "res://assets/arenas/%s" % ["agrabah_marketplace", "royal_palace", "cave_of_wonders", "arabian_desert"][i]
		var expected_bg := arena_root.path_join("background_screen.png")
		if not ResourceLoader.exists(expected_bg):
			expected_bg = arena_root.path_join("background_full.png")
		if not ResourceLoader.exists(expected_bg) and arena_id == "palace":
			expected_bg = arena_root.path_join("background.png")
		_assert((screen.get_node("BG") as TextureRect).texture.resource_path == expected_bg, "Result screen uses selected arena background: " + arena_id)
		var sprite := screen.get_node("%VictorySprite") as AnimatedSprite2D
		_assert(sprite.sprite_frames.has_animation("victory") and sprite.sprite_frames.get_frame_count("victory") > 0, "Winner sprite loads for " + char_id)
		_assert(screen.get_node("%BtnRematch").text == "REMATCH", "Rematch button is present")
		_assert(screen.get_node("%BtnChars").text == "CHANGE RIVAL", "Change Rival button is present")
		_assert(screen.get_node("%BtnMenu").text == "MAIN MENU", "Main Menu button is present")
		_assert(screen.get_node("%BtnRematch").get_theme_stylebox("normal") is StyleBoxTexture, "Result buttons use parchment theme textures")
		_assert(GameManager.p1_character_id == "aladdin" and GameManager.p2_character_id == char_id and GameManager.selected_arena_id == arena_id and GameManager.player_mode == 2, "Result display preserves rematch selections and local mode")
		remove_child(screen)
		screen.queue_free()
		await get_tree().process_frame

	GameManager.set_selected_characters("aladdin", "genie")
	GameManager.player_mode = 1
	GameManager.set_match_summary({"winner_player_id": 2, "winner_character_id": "genie", "arena_id": "palace", "p1_wins": 1, "p2_wins": 2})
	var defeat_screen := result_scene.instantiate()
	add_child(defeat_screen)
	await get_tree().process_frame
	_assert(defeat_screen.get_node("%WinnerTitle").text == "DEFEAT", "Single-player loss displays DEFEAT")
	_assert(defeat_screen.get_node("%WinnerName").text == "GENIE", "Single-player loss displays the winning AI character")
	remove_child(defeat_screen)
	defeat_screen.queue_free()
	await get_tree().process_frame

	GameManager.player_mode = 1
	GameManager.set_match_summary({"winner_player_id": 1, "winner_character_id": "aladdin", "arena_id": "palace", "p1_wins": 2, "p2_wins": 1})
	var victory_screen := result_scene.instantiate()
	add_child(victory_screen)
	await get_tree().process_frame
	_assert(victory_screen.get_node("%WinnerTitle").text == "VICTORY", "Single-player win displays VICTORY")
	_assert(victory_screen.get_node("%WinnerName").text == "ALADDIN", "Single-player win displays its actual winner")
	remove_child(victory_screen)
	victory_screen.queue_free()

	GameManager.set_selected_characters(prior_p1, prior_p2)
	GameManager.set_selected_arena(prior_arena)
	GameManager.player_mode = prior_mode
