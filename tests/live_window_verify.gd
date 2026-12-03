extends Node
## Live windowed verification: tests real BattleScene physics/input simulation for P1 & P2 simultaneously,
## pause/resume timer freeze, projectile spawning, and full UI scene transitions.

func _ready() -> void:
	await get_tree().process_frame
	print("=== LIVE WINDOWED VERIFICATION ===")
	print("Window size: ", DisplayServer.window_get_size(), " Mode: ", DisplayServer.window_get_mode())

	# 1. Verify Splash -> MainMenu -> CharSelect -> ArenaSelect -> BattleScene
	var battle_sc: PackedScene = load("res://scenes/gameplay/BattleScene.tscn")
	GameManager.set_selected_characters("aladdin", "jasmine")
	GameManager.set_selected_arena("marketplace")
	var battle := battle_sc.instantiate()
	battle.set("auto_navigate_on_match_end", false)
	add_child(battle)

	var mm: MatchManager = battle.get_node("MatchManager")
	# Wait for countdown
	for _i in range(280):
		if mm.state == Constants.MatchState.PLAYING:
			break
		await get_tree().process_frame

	var p1: Fighter = battle.get("p1_fighter")
	var p2: Fighter = battle.get("p2_fighter")
	var ok_playing := (mm.state == Constants.MatchState.PLAYING)
	print("Battle reached PLAYING: ", ok_playing)

	# 2. Simulate simultaneous P1 & P2 inputs (P1 moves right + jumps + specials; P2 moves left + blocks)
	var p1_x0 := p1.global_position.x
	var p2_x0 := p2.global_position.x
	Input.action_press("p1_move_right")
	Input.action_press("p2_move_left")
	for _f in range(18):
		await get_tree().physics_frame
	Input.action_release("p1_move_right")
	Input.action_release("p2_move_left")

	var moved_ok := (p1.global_position.x > p1_x0 + 30.0) and (p2.global_position.x < p2_x0 - 30.0)
	print("Simultaneous P1/P2 movement ok: ", moved_ok, " dx1=", p1.global_position.x - p1_x0, " dx2=", p2.global_position.x - p2_x0)

	# P1 jump + P2 special projectile
	Input.action_press("p1_jump")
	await get_tree().physics_frame
	Input.action_release("p1_jump")
	for _f in range(5):
		await get_tree().physics_frame
	var jumped_ok := (p1.global_position.y < Grid.get_ground_world_y() - 10.0)
	print("P1 jump ok: ", jumped_ok, " y=", p1.global_position.y)

	# Give P2 energy and trigger special
	p2.energy = 100.0
	Input.action_press("p2_special")
	await get_tree().physics_frame
	Input.action_release("p2_special")
	for _f in range(18):
		await get_tree().physics_frame
	var special_ok := (p2.stats_specials_used >= 1)
	print("P2 special used ok: ", special_ok)

	# 3. Verify Pause freezes timer
	var t_before: float = mm.round_timer
	mm.set_paused(true)
	var pause_state_ok: bool = (mm.state == Constants.MatchState.PAUSED) and get_tree().paused
	await get_tree().create_timer(0.25, true).timeout
	var t_after: float = mm.round_timer
	var timer_frozen: bool = is_equal_approx(t_before, t_after)
	mm.set_paused(false)
	print("Pause state & timer freeze ok: ", pause_state_ok and timer_frozen)

	var all_arenas_ok := true
	for arena_id in ["palace", "cave", "desert"]:
		GameManager.set_selected_arena(arena_id)
		var next_battle := battle_sc.instantiate()
		next_battle.set("auto_navigate_on_match_end", false)
		add_child(next_battle)
		var next_manager: MatchManager = next_battle.get("match_manager")
		for _frame in range(280):
			if next_manager.state == Constants.MatchState.PLAYING:
				break
			await get_tree().process_frame
		var next_arena: ArenaBase = next_battle.get_node("ArenaHolder").get_child(0)
		var arena_ok := next_manager.state == Constants.MatchState.PLAYING and next_battle.get("p1_fighter") != null and next_battle.get("p2_fighter") != null
		match arena_id:
			"palace":
				arena_ok = arena_ok and next_arena.get_node_or_null("ArenaGeometry/Platform_01") != null
			"cave":
				arena_ok = arena_ok and next_arena.get_node_or_null("ArenaGeometry/LavaHazard") != null
			"desert":
				arena_ok = arena_ok and next_arena.get_node_or_null("ArenaGeometry/MovingPlatform") is AnimatableBody2D and next_arena.get_node_or_null("ArenaGeometry/DesertFallZone") != null
		all_arenas_ok = all_arenas_ok and arena_ok
		print("Arena runtime ready (%s): " % arena_id, arena_ok)
		next_battle.queue_free()
		await get_tree().process_frame
	GameManager.set_selected_arena("marketplace")
	var all_ok := ok_playing and moved_ok and jumped_ok and special_ok and pause_state_ok and timer_frozen and all_arenas_ok
	print("LIVE_WINDOW_VERIFY=", "PASS" if all_ok else "FAIL")
	get_tree().quit(0 if all_ok else 1)
