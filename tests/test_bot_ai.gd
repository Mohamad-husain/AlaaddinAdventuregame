extends Node
## Player VS AI combat bot tests: difficulty profiles, menu flow, every fighter/arena in both modes,
## P2 input isolation, pause/resume, round reset, match end, cooldown/energy/anti-spam rules,
## reaction time, blocking limits, hazards and difficulty differences.
## Fully offline: no Genie, no backend, no network, no LLM. Bots use fixed seeds.
##
## Run (fast, simulated time):
##   Godot_console --headless --fixed-fps 60 --path . res://tests/BotAITest.tscn

const BATTLE_SCENE := "res://scenes/gameplay/BattleScene.tscn"
const CHARACTERS := ["aladdin", "jafar", "genie", "jasmine"]
const ARENAS := ["marketplace", "palace", "cave", "desert"]
const STEP := 1.0 / 60.0

var _passed := 0
var _failed := 0
var _saved_player_data_path := ""


## P1 stand-in used by tests: "idle" does nothing, "attack" walks in and jabs every 0.7 s.
class ScriptedController extends FighterInputController:
	var mode := "idle"
	var _t := 0.0
	var _last_attack := -10.0

	func _sample_input() -> Dictionary:
		var s := FighterInputController.empty_snapshot()
		var me := get_parent() as Fighter
		if me == null or me.opponent == null:
			return s
		_t += 1.0 / 60.0
		if mode == "attack":
			var dx := me.opponent.global_position.x - me.global_position.x
			if absf(dx) > 80.0:
				s["move_axis"] = signf(dx)
			elif _t - _last_attack > 0.7:
				_last_attack = _t
				s["light_pressed"] = true
		return s


func _ready() -> void:
	get_tree().create_timer(600.0).timeout.connect(func():
		print("WATCHDOG: bot AI test exceeded 600 s")
		get_tree().quit(2)
	)
	await get_tree().process_frame
	_saved_player_data_path = GameManager.player_data_path
	GameManager.player_data_path = "user://test_bot_ai_player_data.json"

	_test_profiles()
	await _test_menu_flow()
	await _test_all_fighters_and_arenas()
	await _test_input_isolation()
	await _test_pause_resume()
	await _test_round_reset_and_match_end()
	await _test_rules_respected()
	await _test_reaction_and_blocking()
	await _test_difficulty_differences()
	await _test_hazards()

	if FileAccess.file_exists(GameManager.player_data_path):
		DirAccess.remove_absolute(GameManager.player_data_path)
	GameManager.player_data_path = _saved_player_data_path
	GameManager.load_player_data()
	GameManager.player_mode = GameManager.PLAYER_MODE_LOCAL
	get_tree().paused = false
	print("BOT_AI passed=%d failed=%d" % [_passed, _failed])
	print("BOT_AI_RESULT=", "PASS" if _failed == 0 else "FAIL")
	get_tree().quit(0 if _failed == 0 else 1)


# --- tests ---------------------------------------------------------------------------------

func _test_profiles() -> void:
	print("[profiles] centralized, complete and distinct")
	var keys: Array = BotDifficulty.PROFILES[BotDifficulty.MEDIUM].keys()
	for id in BotDifficulty.ORDER:
		var p: Dictionary = BotDifficulty.get_profile(id)
		_check(p.keys().size() == keys.size() and p.has_all(keys), "%s profile has every field" % id)
	var e: Dictionary = BotDifficulty.get_profile("easy")
	var m: Dictionary = BotDifficulty.get_profile("medium")
	var h: Dictionary = BotDifficulty.get_profile("hard")
	for field in ["reaction_time", "decision_interval", "mistake_chance", "attack_gap", "spacing_error", "min_state_time"]:
		_check(float(e[field]) > float(m[field]) and float(m[field]) > float(h[field]), "%s: easy > medium > hard" % field)
	for field in ["aggression", "block_chance", "punish_chance", "projectile_evade", "special_use", "hazard_avoidance", "heavy_ratio", "max_block_time", "dash_use"]:
		_check(float(e[field]) < float(m[field]) and float(m[field]) < float(h[field]), "%s: easy < medium < hard" % field)
	_check(BotDifficulty.normalize(" HARD ") == "hard" and BotDifficulty.normalize("nonsense") == "medium", "difficulty ids are normalized, unknown -> medium")
	h["reaction_time"] = 99.0
	_check(float(BotDifficulty.get_profile("hard")["reaction_time"]) < 1.0, "get_profile returns a copy (table cannot be modified by a bot)")
	GameManager.set_ai_difficulty("Easy")
	_check(GameManager.ai_difficulty == "easy", "GameManager.set_ai_difficulty normalizes")
	GameManager.set_ai_difficulty("medium")


func _test_menu_flow() -> void:
	print("[menu] Play -> Player VS AI -> difficulty -> character select")
	GameManager.player_mode = GameManager.PLAYER_MODE_LOCAL
	# SceneManager replaces the current scene; give it a stand-in so this test node survives.
	var stand_in := Node.new()
	get_tree().root.add_child(stand_in)
	get_tree().current_scene = stand_in
	var menu: Control = (load("res://scenes/menus/MainMenu.tscn") as PackedScene).instantiate()
	get_tree().root.add_child(menu)
	await get_tree().process_frame
	var one: Button = menu.get_node("%BtnOnePlayer")
	_check(not one.disabled and one.text == "PLAYER VS AI", "PLAYER VS AI button is enabled")
	one.pressed.emit()
	await get_tree().process_frame
	_check(menu.get_node("%DifficultyDialog").visible and not menu.get_node("%ModeDialog").visible, "difficulty dialog replaces the mode dialog")
	_check(menu.get_node("%HardSubtitle").text == BotDifficulty.DESCRIPTIONS["hard"], "difficulty descriptions come from BotDifficulty")
	menu.get_node("%BtnDifficultyBack").pressed.emit()
	await get_tree().process_frame
	_check(menu.get_node("%ModeDialog").visible and not menu.get_node("%DifficultyDialog").visible, "BACK returns to the mode dialog")
	one.pressed.emit()
	await get_tree().process_frame
	(menu.get_node("%BtnHard") as Button).pressed.emit()
	_check(GameManager.player_mode == GameManager.PLAYER_MODE_SINGLE and GameManager.ai_difficulty == "hard", "choosing HARD sets VS AI mode and difficulty")
	for _i in range(40):
		await get_tree().process_frame
		if get_tree().current_scene != null and get_tree().current_scene.scene_file_path.ends_with("CharacterSelect.tscn"):
			break
	var reached := get_tree().current_scene != null and get_tree().current_scene.scene_file_path.ends_with("CharacterSelect.tscn")
	_check(reached, "the flow reaches character select")
	if reached:
		for _i in range(3):
			await get_tree().process_frame
		_check(str(get_tree().current_scene.get_node("%ModeLabel").text).contains("VS AI") and str(get_tree().current_scene.get_node("%ModeLabel").text).contains("HARD"), "character select shows 'VS AI — HARD'")
		_check(str(get_tree().current_scene.get_node("%P2RoleLabel").text).begins_with("AI Opponent"), "rival is labeled as the AI opponent")
		get_tree().current_scene.queue_free()
	if is_instance_valid(menu):
		menu.queue_free()
	await get_tree().process_frame


func _test_all_fighters_and_arenas() -> void:
	print("[coverage] VS AI and Local 1v1 start on every fighter x arena")
	var ai_ok := 0
	var local_ok := 0
	var total := 0
	var bad: Array[String] = []
	for arena in ARENAS:
		for character in CHARACTERS:
			total += 1
			var b := await _start_battle(GameManager.PLAYER_MODE_SINGLE, character, arena, "medium", 11)
			var bot := b.p2_fighter.input_controller as BotController
			var ok: bool = bot != null and b.p1_fighter.input_controller is LocalPlayerController and b.p2_fighter.player_tag.text == "CPU"
			ok = ok and (bot.hazard_rects.size() > 0) == (arena in ["cave", "desert"]) and bot.projectile_root == b.fx_holder
			await _simulate(1.5)
			ok = ok and bot.ticks > 60 and not bot.transitions.is_empty() and _inside_arena(b.p2_fighter)
			if ok:
				ai_ok += 1
			else:
				bad.append("ai:%s/%s" % [character, arena])
			await _end_battle(b)

			var l := await _start_battle(GameManager.PLAYER_MODE_LOCAL, character, arena, "medium", 0)
			if l.p1_fighter.input_controller is LocalPlayerController and l.p2_fighter.input_controller is LocalPlayerController \
					and l.p2_fighter.player_tag.text == "P2" and l.match_manager.state == Constants.MatchState.PLAYING:
				local_ok += 1
			else:
				bad.append("local:%s/%s" % [character, arena])
			await _end_battle(l)
	_check(ai_ok == total, "VS AI: bot drives P2 for all %d fighter/arena pairs (ok=%d) %s" % [total, ai_ok, bad])
	_check(local_ok == total, "Local 1v1: two keyboard/gamepad controllers for all %d pairs (ok=%d)" % [total, local_ok])


func _test_input_isolation() -> void:
	print("[isolation] P2 keyboard/gamepad input cannot move the AI fighter")
	var b := await _start_battle(GameManager.PLAYER_MODE_SINGLE, "jafar", "palace", "hard", 3)
	var bot := b.p2_fighter.input_controller as BotController
	bot.profile["reaction_time"] = 1000.0 # bot perceives nothing -> it sends an empty snapshot
	await _simulate(0.3)
	var p2_x: float = b.p2_fighter.global_position.x
	var specials_before: int = b.p2_fighter.stats_specials_used
	var p2_actions := ["p2_move_left", "p2_light_attack", "p2_heavy_attack", "p2_jump", "p2_special", "p2_dash", "p2_block"]
	var bad_state := false
	for action in p2_actions:
		Input.action_press(action)
	for _i in range(40):
		await get_tree().physics_frame
		if b.p2_fighter.current_state in [Constants.FighterState.ATTACKING, Constants.FighterState.SPECIAL, Constants.FighterState.JUMPING, Constants.FighterState.DASHING, Constants.FighterState.BLOCKING]:
			bad_state = true
	for action in p2_actions:
		Input.action_release(action)
	_check(absf(b.p2_fighter.global_position.x - p2_x) < 2.0 and not bad_state and b.p2_fighter.stats_specials_used == specials_before, "held P2 keys did not move, attack, jump, dash, block or special")
	var p1_x: float = b.p1_fighter.global_position.x
	Input.action_press("p1_move_right")
	for _i in range(20):
		await get_tree().physics_frame
	Input.action_release("p1_move_right")
	_check(b.p1_fighter.global_position.x > p1_x + 20.0, "P1 keyboard input still controls the human fighter")
	await _end_battle(b)


func _test_pause_resume() -> void:
	print("[pause] bot stops while paused and resumes after")
	var b := await _start_battle(GameManager.PLAYER_MODE_SINGLE, "genie", "marketplace", "hard", 5)
	var bot := b.p2_fighter.input_controller as BotController
	await _simulate(0.5)
	b.match_manager.set_paused(true)
	_check(b.match_manager.state == Constants.MatchState.PAUSED and get_tree().paused, "match is paused")
	var ticks := bot.ticks
	var pos: Vector2 = b.p2_fighter.global_position
	for _i in range(30):
		await get_tree().process_frame
	_check(bot.ticks == ticks and b.p2_fighter.global_position.distance_to(pos) < 0.01, "no bot ticks and no movement while paused")
	b.match_manager.set_paused(false)
	await _simulate(0.3)
	_check(bot.ticks > ticks and b.match_manager.state == Constants.MatchState.PLAYING, "bot resumes after unpausing")
	await _end_battle(b)


func _test_round_reset_and_match_end() -> void:
	print("[rounds] reset between rounds, stop at match end, mode kept for rematch")
	var b := await _start_battle(GameManager.PLAYER_MODE_SINGLE, "jasmine", "palace", "medium", 9)
	var bot := b.p2_fighter.input_controller as BotController
	var mm: MatchManager = b.match_manager
	await _simulate(1.0)
	_check(bot._clock > 0.9, "bot clock advanced during round 1")
	mm._finish_round(1, "Test outcome") # not awaited: inspect the round-end state
	_check(not bot.enabled and mm.state == Constants.MatchState.ROUND_END, "bot disabled when the round ends")
	var empty := bot.get_input_snapshot()
	_check(empty == FighterInputController.empty_snapshot(), "disabled bot sends an empty snapshot")
	await _wait_playing(mm)
	_check(mm.state == Constants.MatchState.PLAYING and bot.enabled and bot._clock < 0.3 and bot.press_log.is_empty(), "round 2: bot re-enabled with fresh per-round state")
	await mm._finish_round(1, "Test outcome")
	_check(mm.state == Constants.MatchState.MATCH_END and not bot.enabled, "match ends 2-0 and the bot is disabled")
	var ticks := bot.ticks
	await _simulate(0.4)
	_check(bot.ticks == ticks, "no bot decisions after the match ended")
	_check(int(GameManager.last_match_summary.get("winner_player_id", 0)) == 1, "match summary records the human win")
	_check(GameManager.player_mode == GameManager.PLAYER_MODE_SINGLE and GameManager.ai_difficulty == "medium", "VS AI mode and difficulty stay set for REMATCH")
	await _end_battle(b)


func _test_rules_respected() -> void:
	print("[rules] cooldowns, energy, anti-spam, wall and oscillation guards")
	for difficulty in BotDifficulty.ORDER:
		var b := await _start_battle(GameManager.PLAYER_MODE_SINGLE, "aladdin", "palace", difficulty, 21, "idle")
		var bot := b.p2_fighter.input_controller as BotController
		var p2: Fighter = b.p2_fighter
		var mm: MatchManager = b.match_manager
		# Special starts as [round, time]; the cooldown legitimately resets between rounds.
		var special_starts: Array = []
		var sim_t := {"t": 0.0}
		p2.special_cooldown_updated.connect(func(_pid, remaining, total):
			if remaining > 0.0 and is_equal_approx(remaining, total):
				special_starts.append([mm.round_number, sim_t["t"]]))
		var energy_ok := true
		var flips := 0
		var last_sign := 0.0
		var frames := int(8.0 / STEP)
		var wall_frames := 0
		var gap := float(bot.profile["attack_gap"])
		var spam_ok := true
		var attacks := 0
		var seen := 0
		var last_attack := -100.0
		var dealt := 0.0
		var last_hp: float = b.p1_fighter.health
		for _i in range(frames):
			await get_tree().physics_frame
			sim_t["t"] += STEP
			if p2.energy < -0.001 or p2.energy > p2.max_energy + 0.001:
				energy_ok = false
			var s := signf(p2.velocity.x) if absf(p2.velocity.x) > 40.0 else 0.0
			if s != 0.0 and last_sign != 0.0 and s != last_sign:
				flips += 1
			if s != 0.0:
				last_sign = s
			if p2.global_position.x < Constants.ARENA_LEFT_BOUND + 20.0 or p2.global_position.x > Constants.ARENA_RIGHT_BOUND - 20.0:
				wall_frames += 1
			if b.p1_fighter.health < last_hp:
				dealt += last_hp - b.p1_fighter.health
			last_hp = b.p1_fighter.health
			# press_log is per round (cleared on reset): scan new entries every frame.
			if bot.press_log.size() < seen:
				seen = 0
				last_attack = -100.0
			for idx in range(seen, bot.press_log.size()):
				var entry: Dictionary = bot.press_log[idx]
				if entry["button"] in ["light", "heavy", "special"] and not entry.get("suppressed", false):
					attacks += 1
					if float(entry["t"]) - last_attack < gap - 0.001:
						spam_ok = false
					last_attack = float(entry["t"])
			seen = bot.press_log.size()
			if mm.state != Constants.MatchState.PLAYING:
				await _wait_playing(mm)
				last_hp = b.p1_fighter.health
		var cd_ok := true
		for i in range(1, special_starts.size()):
			if special_starts[i][0] == special_starts[i - 1][0] and float(special_starts[i][1]) - float(special_starts[i - 1][1]) < p2.character_data.special_cooldown - 0.05:
				cd_ok = false
		print("    %s: attacks=%d specials=%d dmg_to_p1=%.0f flips=%d wall_frames=%d rounds=%d" % [difficulty, attacks, special_starts.size(), dealt, flips, wall_frames, mm.round_number])
		_check(energy_ok, "%s: energy stays within 0..max" % difficulty)
		_check(cd_ok, "%s: specials respect the %.1f s cooldown" % [difficulty, p2.character_data.special_cooldown])
		_check(spam_ok and attacks > 0, "%s: attacks pressed, never faster than attack_gap %.2f s" % [difficulty, gap])
		_check(flips <= 12, "%s: no left/right oscillation (%d direction flips in 8 s)" % [difficulty, flips])
		_check(wall_frames < frames / 4, "%s: does not hug or walk into walls" % difficulty)
		await _end_battle(b)


func _test_reaction_and_blocking() -> void:
	print("[reaction] perception delay, state transitions, finite blocking")
	var means := {}
	var blocks := {}
	for difficulty in ["easy", "hard"]:
		var delays: Array[float] = []
		var block_count := 0
		var longest_block := 0.0
		var states_seen := {}
		for seed_value in [31, 32, 33]:
			var b := await _start_battle(GameManager.PLAYER_MODE_SINGLE, "jafar", "palace", difficulty, seed_value, "attack")
			var bot := b.p2_fighter.input_controller as BotController
			var streak := 0.0
			for _i in range(int(7.0 / STEP)):
				await get_tree().physics_frame
				if b.p2_fighter.current_state == Constants.FighterState.BLOCKING:
					streak += STEP
					longest_block = maxf(longest_block, streak)
				else:
					streak = 0.0
				if b.match_manager.state != Constants.MatchState.PLAYING:
					await _wait_playing(b.match_manager)
			delays.append_array(bot.reaction_delays)
			block_count += int(bot.stats.get("reactive_block", 0))
			for tr in bot.transitions:
				states_seen[tr["to"]] = true
			await _end_battle(b)
		var rt := float(BotDifficulty.get_profile(difficulty)["reaction_time"])
		var min_ok := true
		var total := 0.0
		for d in delays:
			total += d
			if d < rt - 0.0001:
				min_ok = false
		means[difficulty] = total / maxf(1.0, delays.size())
		blocks[difficulty] = block_count
		print("    %s: reactions=%d mean=%.3fs blocks=%d longest_block=%.2fs states=%s" % [difficulty, delays.size(), means[difficulty], block_count, longest_block, states_seen.keys()])
		_check(min_ok, "%s: never reacts faster than its %.2f s reaction time" % [difficulty, rt])
		_check(longest_block <= float(BotDifficulty.get_profile(difficulty)["max_block_time"]) + 0.25, "%s: no permanent blocking (longest %.2f s)" % [difficulty, longest_block])
		for name in ["approach", "recover"]:
			_check(states_seen.has(name), "%s: FSM visits '%s'" % [difficulty, name])
		if difficulty == "hard":
			_check(states_seen.has("block") and states_seen.has("attack"), "hard: FSM blocks and attacks against an aggressive player")
	_check(blocks["hard"] > blocks["easy"], "hard blocks more often than easy (%d vs %d)" % [blocks["hard"], blocks["easy"]])
	if means["easy"] > 0.0 and means["hard"] > 0.0:
		_check(means["hard"] < means["easy"], "hard reacts faster than easy (%.3f vs %.3f s)" % [means["hard"], means["easy"]])


func _test_difficulty_differences() -> void:
	print("[difficulty] same matchup, same seeds: harder bots deal more damage and make fewer mistakes")
	var damage := {}
	var mistakes := {}
	for difficulty in BotDifficulty.ORDER:
		damage[difficulty] = 0.0
		mistakes[difficulty] = 0
		for seed_value in [41, 42, 43]:
			var b := await _start_battle(GameManager.PLAYER_MODE_SINGLE, "genie", "marketplace", difficulty, seed_value, "idle")
			var bot := b.p2_fighter.input_controller as BotController
			var dealt := 0.0
			b.p1_fighter.health_changed.connect(func(_pid, _hp, _max): pass)
			var last_hp: float = b.p1_fighter.health
			for _i in range(int(8.0 / STEP)):
				await get_tree().physics_frame
				if b.p1_fighter.health < last_hp:
					dealt += last_hp - b.p1_fighter.health
				last_hp = b.p1_fighter.health
				if b.match_manager.state != Constants.MatchState.PLAYING:
					await _wait_playing(b.match_manager)
					last_hp = b.p1_fighter.health
			damage[difficulty] += dealt
			mistakes[difficulty] += int(bot.stats.get("mistake", 0))
			await _end_battle(b)
	print("    damage to idle P1 over 3x8 s: %s, mistakes: %s" % [damage, mistakes])
	_check(damage["hard"] > damage["medium"] and damage["medium"] > damage["easy"], "damage dealt: hard > medium > easy")
	_check(mistakes["easy"] > mistakes["hard"], "easy makes more deliberate mistakes than hard")


func _test_hazards() -> void:
	print("[hazards] lava / sand pit avoidance")
	for arena in ["cave", "desert"]:
		var hazard_damage := {}
		for difficulty in ["easy", "hard"]:
			hazard_damage[difficulty] = 0.0
			var seen := 0
			for seed_value in [51, 52]:
				var b := await _start_battle(GameManager.PLAYER_MODE_SINGLE, "jafar", arena, difficulty, seed_value, "idle")
				var bot := b.p2_fighter.input_controller as BotController
				var labels: Array[String] = []
				var p2: Fighter = b.p2_fighter
				p2.spark_requested.connect(func(_pos, _f, text, _c): labels.append(text))
				for _i in range(int(6.0 / STEP)):
					await get_tree().physics_frame
					if b.match_manager.state != Constants.MatchState.PLAYING:
						await _wait_playing(b.match_manager)
				for text in labels:
					if text in ["LAVA!", "SAND PIT"]:
						hazard_damage[difficulty] += 1.0
				seen += int(bot.stats.get("hazard_seen", 0)) + int(bot.stats.get("hazard_missed", 0))
				await _end_battle(b)
			_check(seen > 0, "%s/%s: bot detects the hazard in its path" % [arena, difficulty])
		print("    %s hazard hits (2 runs x 6 s): %s" % [arena, hazard_damage])
		_check(hazard_damage["hard"] <= hazard_damage["easy"], "%s: hard falls into the hazard no more often than easy" % arena)
		_check(hazard_damage["hard"] <= 2.0, "%s: hard rarely touches the hazard (%d hits)" % [arena, int(hazard_damage["hard"])])


# --- helpers -------------------------------------------------------------------------------

func _start_battle(mode: int, p2_character: String, arena: String, difficulty: String, seed_value: int, p1_mode: String = "") -> Node:
	get_tree().paused = false
	GameManager.player_mode = mode
	GameManager.set_ai_difficulty(difficulty)
	GameManager.set_selected_characters("aladdin", p2_character)
	GameManager.set_selected_arena(arena)
	var b: Node = (load(BATTLE_SCENE) as PackedScene).instantiate()
	b.auto_navigate_on_match_end = false
	get_tree().root.add_child(b)
	await get_tree().process_frame
	if mode == GameManager.PLAYER_MODE_SINGLE:
		(b.p2_fighter.input_controller as BotController).configure_bot(2, difficulty, seed_value)
	if not p1_mode.is_empty():
		var old: Node = b.p1_fighter.input_controller
		var scripted := ScriptedController.new()
		scripted.player_id = 1
		scripted.mode = p1_mode
		b.p1_fighter.input_controller = scripted
		b.p1_fighter.add_child(scripted)
		old.queue_free()
	await _wait_playing(b.match_manager)
	return b


func _end_battle(b: Node) -> void:
	get_tree().paused = false
	for action in InputMap.get_actions():
		Input.action_release(action)
	if is_instance_valid(b):
		b.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame


func _wait_playing(mm: MatchManager) -> void:
	for _i in range(60):
		if mm.state == Constants.MatchState.PLAYING or mm.state == Constants.MatchState.MATCH_END:
			return
		await get_tree().process_frame


func _simulate(seconds: float) -> void:
	for _i in range(int(seconds / STEP)):
		await get_tree().physics_frame


func _inside_arena(f: Fighter) -> bool:
	return f.global_position.x >= Constants.ARENA_LEFT_BOUND - 1.0 and f.global_position.x <= Constants.ARENA_RIGHT_BOUND + 1.0


func _check(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
		print("  PASS ", label)
	else:
		_failed += 1
		print("  FAIL ", label)
