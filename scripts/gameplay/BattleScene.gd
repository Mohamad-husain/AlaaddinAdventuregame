extends Node2D
## Orchestrates the active 1 VS 1 battle: arena loading, fighter spawning, MatchManager,
## Camera2D tracking + screen shake, projectiles, sparks, HUD, and pause menu.

const FIGHTER_SCENE := preload("res://scenes/characters/Fighter.tscn")
const PROJECTILE_SCENE := preload("res://scenes/combat/MagicProjectile.tscn")
const SPARK_SCENE := preload("res://scenes/combat/HitSpark.tscn")

@onready var arena_holder: Node2D = $ArenaHolder
@onready var fighters_holder: Node2D = $FightersHolder
@onready var fx_holder: Node2D = $FXHolder
@onready var camera: Camera2D = $Camera2D
@onready var match_manager: MatchManager = $MatchManager
@onready var hud: Control = $UILayer/BattleHUD
@onready var pause_overlay: Control = $UILayer/PauseOverlay

var p1_fighter: Fighter
var p2_fighter: Fighter
var auto_navigate_on_match_end: bool = true
var _camera_shake_amp: float = 0.0
var _camera_base_pos := Vector2(640.0, 360.0)
var _network_tick := 0
var _client_input: LocalPlayerController
var _remote_controller: NetworkInputController
var _remote_projectiles: Dictionary = {}


func _ready() -> void:
	_setup_battle()


func _setup_battle() -> void:
	for c in arena_holder.get_children():
		c.queue_free()
	for c in fighters_holder.get_children():
		c.queue_free()
	for c in fx_holder.get_children():
		c.queue_free()

	var arena_data := GameManager.get_arena(GameManager.selected_arena_id)
	var arena_scene: PackedScene = load(arena_data.scene_path)
	var arena_node := arena_scene.instantiate() as ArenaBase
	arena_holder.add_child(arena_node)
	AudioManager.play_bgm(arena_data.bgm_key)

	var p1_data := GameManager.get_character(GameManager.p1_character_id)
	var p2_data := GameManager.get_character(GameManager.p2_character_id)
	var mirror := (p1_data.id == p2_data.id)

	var ctrl1 := LocalPlayerController.new()
	ctrl1.configure(1)
	# Player VS AI: P2 is a bot, so no P2 keyboard/gamepad controller exists to interfere with it.
	var ctrl2: FighterInputController
	if GameManager.player_mode == GameManager.PLAYER_MODE_NETWORK and NetworkManager.hosting:
		_remote_controller = NetworkInputController.new()
		_remote_controller.player_id = 2
		ctrl2 = _remote_controller
		NetworkManager.input_received.connect(_remote_controller.receive)
	elif GameManager.is_vs_ai():
		var bot := BotController.new()
		bot.name = "BotController"
		bot.configure_bot(2, GameManager.ai_difficulty)
		bot.projectile_root = fx_holder
		bot.hazard_rects = arena_node.hazard_rects
		ctrl2 = bot
	else:
		var local2 := LocalPlayerController.new()
		local2.configure(2)
		ctrl2 = local2

	p1_fighter = FIGHTER_SCENE.instantiate() as Fighter
	p2_fighter = FIGHTER_SCENE.instantiate() as Fighter
	p1_fighter.add_to_group("arena_fighters")
	p2_fighter.add_to_group("arena_fighters")
	fighters_holder.add_child(p1_fighter)
	fighters_holder.add_child(p2_fighter)

	p1_fighter.configure(1, p1_data, ctrl1, false)
	p2_fighter.configure(2, p2_data, ctrl2, mirror)
	p1_fighter.opponent = p2_fighter
	p2_fighter.opponent = p1_fighter
	if GameManager.is_vs_ai() and p2_fighter.player_tag != null:
		p2_fighter.player_tag.text = "CPU"

	_wire_fighter_signals(p1_fighter)
	_wire_fighter_signals(p2_fighter)

	hud.setup_fighters(p1_data, p2_data)
	_wire_match_manager()
	_wire_pause_menu()

	var s1 := arena_node.spawn_p1.global_position if arena_node.spawn_p1 else Vector2(336, 576)
	var s2 := arena_node.spawn_p2.global_position if arena_node.spawn_p2 else Vector2(944, 576)
	match_manager.setup_match(p1_fighter, p2_fighter, s1, s2)
	if GameManager.player_mode == GameManager.PLAYER_MODE_NETWORK:
		NetworkManager.disconnected.connect(_on_network_disconnected)
		if NetworkManager.hosting:
			match_manager.start_match()
		else:
			_client_input = LocalPlayerController.new()
			_client_input.configure(1)
			add_child(_client_input)
			p1_fighter.set_physics_process(false)
			p2_fighter.set_physics_process(false)
			match_manager.set_process(false)
			arena_node.process_mode = Node.PROCESS_MODE_DISABLED
			NetworkManager.state_received.connect(_apply_network_state)
			NetworkManager.announcement_received.connect(hud.show_announcement)
			hud.pause_button.visible = false
			hud.settings_button.visible = false
	else:
		match_manager.start_match()


func _physics_process(_delta: float) -> void:
	if GameManager.player_mode != GameManager.PLAYER_MODE_NETWORK or not NetworkManager.active:
		return
	if NetworkManager.hosting:
		_network_tick += 1
		if _network_tick % 2 == 0 and NetworkManager.has_guest():
			NetworkManager.send_state.rpc_id(NetworkManager.guest_id, _capture_network_state())
	elif _client_input != null:
		NetworkManager.send_input.rpc_id(1, _client_input.get_input_snapshot())


func _capture_network_state() -> Dictionary:
	var projectiles: Array[Dictionary] = []
	for node in fx_holder.get_children():
		if node.is_in_group("magic_projectile"):
			projectiles.append({"id": node.get_instance_id(), "pos": node.global_position,
				"owner": node.owner_player_id, "dir": node.direction,
				"frame": node.sprite.frame})
	return {"p1": _fighter_state(p1_fighter), "p2": _fighter_state(p2_fighter),
		"round": match_manager.round_number, "timer": match_manager.round_timer,
		"wins1": match_manager.p1_wins, "wins2": match_manager.p2_wins,
		"projectiles": projectiles}


func _fighter_state(f: Fighter) -> Dictionary:
	return {"pos": f.global_position, "hp": f.health, "energy": f.energy,
		"facing": f.facing_right, "state": int(f.current_state),
		"anim": f.animated_sprite.animation, "frame": f.animated_sprite.frame,
		"combo": f.combo_count, "cooldown": f._special_cooldown_timer}


func _apply_network_state(snapshot: Dictionary) -> void:
	if not is_inside_tree() or NetworkManager.hosting:
		return
	_apply_fighter_state(p1_fighter, snapshot.get("p1", {}))
	_apply_fighter_state(p2_fighter, snapshot.get("p2", {}))
	hud.update_round_number(int(snapshot.get("round", 1)))
	hud.update_timer(float(snapshot.get("timer", 60.0)))
	hud.update_wins(int(snapshot.get("wins1", 0)), int(snapshot.get("wins2", 0)))
	_sync_projectiles(snapshot.get("projectiles", []))


func _apply_fighter_state(f: Fighter, data: Dictionary) -> void:
	if data.is_empty():
		return
	f.global_position = data.get("pos", f.global_position)
	f.health = float(data.get("hp", f.health))
	f.energy = float(data.get("energy", f.energy))
	f.set_facing_right(bool(data.get("facing", true)))
	f.current_state = int(data.get("state", 0))
	var anim := str(data.get("anim", "idle"))
	if f.animated_sprite.animation != anim:
		f.animated_sprite.play(anim)
	f.animated_sprite.frame = int(data.get("frame", 0))
	hud.update_health(f.player_id, f.health, f.max_health)
	hud.update_energy(f.player_id, f.energy, f.max_energy)
	hud.update_combo(f.player_id, int(data.get("combo", 0)))
	hud.update_special_cooldown(f.player_id, float(data.get("cooldown", 0.0)), f.character_data.special_cooldown)


func _sync_projectiles(items: Array) -> void:
	var seen := {}
	for item in items:
		var id := int(item.get("id", 0))
		seen[id] = true
		if not _remote_projectiles.has(id):
			var proj := PROJECTILE_SCENE.instantiate()
			fx_holder.add_child(proj)
			var owner_id := int(item.get("owner", 1))
			var char_id := GameManager.p1_character_id if owner_id == 1 else GameManager.p2_character_id
			var data := GameManager.get_character(char_id)
			proj.setup(owner_id, id, float(item.get("dir", 1.0)), int(item.get("frame", 0)), 0.0, 0.0, data.accent_color, "")
			proj.set_physics_process(false)
			proj.monitoring = false
			_remote_projectiles[id] = proj
		_remote_projectiles[id].global_position = item.get("pos", Vector2.ZERO)
	for id in _remote_projectiles.keys():
		if not seen.has(id):
			_remote_projectiles[id].queue_free()
			_remote_projectiles.erase(id)


func _on_network_disconnected() -> void:
	if is_inside_tree():
		SceneManager.go_to(Constants.ScreenId.MAIN_MENU)


func _wire_fighter_signals(f: Fighter) -> void:
	f.health_changed.connect(hud.update_health)
	f.energy_changed.connect(hud.update_energy)
	f.combo_updated.connect(hud.update_combo)
	f.special_cooldown_updated.connect(hud.update_special_cooldown)
	f.projectile_spawn_requested.connect(_on_projectile_spawn_requested)
	f.spark_requested.connect(_on_spark_requested)
	f.hit_landed.connect(_on_hit_landed)


func _wire_match_manager() -> void:
	match_manager.round_started.connect(hud.update_round_number)
	match_manager.countdown_tick.connect(hud.show_announcement)
	if GameManager.player_mode == GameManager.PLAYER_MODE_NETWORK and NetworkManager.hosting:
		match_manager.countdown_tick.connect(func(message: String): NetworkManager.send_announcement.rpc_id(NetworkManager.guest_id, message))
	match_manager.timer_updated.connect(hud.update_timer)
	match_manager.wins_updated.connect(hud.update_wins)
	match_manager.round_ended.connect(_on_round_ended)
	match_manager.match_completed.connect(_on_match_completed)


func _wire_pause_menu() -> void:
	hud.settings_requested.connect(_open_settings)
	hud.pause_requested.connect(_open_pause_menu)
	pause_overlay.resume_requested.connect(func():
		pause_overlay.visible = false
		match_manager.set_paused(false)
	)
	pause_overlay.restart_requested.connect(func():
		get_tree().paused = false
		SceneManager.go_to(Constants.ScreenId.GAMEPLAY)
	)
	pause_overlay.main_menu_requested.connect(func():
		get_tree().paused = false
		if GameManager.player_mode == GameManager.PLAYER_MODE_NETWORK:
			NetworkManager.close()
		SceneManager.go_to(Constants.ScreenId.MAIN_MENU)
	)


func _open_pause_menu() -> void:
	if match_manager.state == Constants.MatchState.PLAYING:
		match_manager.set_paused(true)
		pause_overlay.open_pause()


func _open_settings() -> void:
	if match_manager.state == Constants.MatchState.PLAYING:
		match_manager.set_paused(true)
		pause_overlay.open_settings()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause_game"):
		get_viewport().set_input_as_handled()
		if match_manager.state == Constants.MatchState.PLAYING:
			match_manager.set_paused(true)
			pause_overlay.open_pause()
		elif match_manager.state == Constants.MatchState.PAUSED:
			pause_overlay.visible = false
			match_manager.set_paused(false)


func _process(delta: float) -> void:
	_update_camera(delta)


func _update_camera(delta: float) -> void:
	if camera == null or p1_fighter == null or p2_fighter == null:
		return
	var mid_x := (p1_fighter.global_position.x + p2_fighter.global_position.x) * 0.5
	var target_x := clampf(mid_x, 600.0, 680.0)
	var mid_y := minf(p1_fighter.global_position.y, p2_fighter.global_position.y)
	var target_y := clampf(360.0 - maxf(0.0, 500.0 - mid_y) * 0.12, 330.0, 360.0)
	_camera_base_pos = _camera_base_pos.lerp(Vector2(target_x, target_y), minf(1.0, delta * 8.0))

	var dist := absf(p1_fighter.global_position.x - p2_fighter.global_position.x)
	var target_zoom := clampf(1.06 - (dist / 1200.0) * 0.08, 0.98, 1.06)
	camera.zoom = camera.zoom.lerp(Vector2(target_zoom, target_zoom), minf(1.0, delta * 6.0))

	if _camera_shake_amp > 0.2 and SettingsManager.screen_shake and DisplayServer.get_name() != "headless":
		var shake_off := Vector2(randf_range(-_camera_shake_amp, _camera_shake_amp), randf_range(-_camera_shake_amp, _camera_shake_amp))
		camera.position = _camera_base_pos + shake_off
		_camera_shake_amp = maxf(0.0, _camera_shake_amp - delta * 36.0)
	else:
		_camera_shake_amp = 0.0
		camera.position = _camera_base_pos


func _on_hit_landed(_attacker_id: int, _defender_id: int, damage: float, blocked: bool, is_special: bool) -> void:
	if not blocked:
		_camera_shake_amp = maxf(_camera_shake_amp, 10.0 if (is_special or damage >= 15.0) else 5.0)


func _on_projectile_spawn_requested(owner_id: int, pos: Vector2, dir: float, swing_id: int, char_data: CharacterData) -> void:
	var proj := PROJECTILE_SCENE.instantiate()
	fx_holder.add_child(proj)
	proj.global_position = pos
	var speed := 690.0 if char_data.id in ["aladdin", "jasmine"] else 610.0
	var ability_lbl := char_data.ability_names[0] if char_data.ability_names.size() > 0 else "Magic"
	proj.setup(owner_id, swing_id, dir, char_data.projectile_frame, char_data.special_damage, speed, char_data.accent_color, ability_lbl)


func _on_spark_requested(world_pos: Vector2, frame_idx: int, label_text: String, tint: Color) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var sp := SPARK_SCENE.instantiate()
	fx_holder.add_child(sp)
	sp.global_position = world_pos
	sp.setup(frame_idx, label_text, tint)


func _on_round_ended(_round_num: int, winner_id: int, reason: String) -> void:
	hud.show_round_result(winner_id, reason)


func _on_match_completed(summary: Dictionary) -> void:
	if GameManager.player_mode == GameManager.PLAYER_MODE_NETWORK and NetworkManager.hosting:
		NetworkManager.send_match_result.rpc_id(NetworkManager.guest_id, summary)
	var winner_id := str(summary.get("winner_character_id", ""))
	var winner_data := GameManager.get_character(winner_id)
	hud.show_match_winner(winner_data.display_name if winner_data != null else "WINNER")
	if not auto_navigate_on_match_end:
		return
	if DisplayServer.get_name() != "headless":
		await get_tree().create_timer(1.2).timeout
	if is_inside_tree():
		SceneManager.go_to(Constants.ScreenId.MATCH_RESULT)
