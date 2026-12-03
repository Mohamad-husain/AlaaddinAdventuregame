class_name MatchManager
extends Node
## First-to-two match manager. Drawn rounds score no wins and extend the match until decisive.

signal match_state_changed(new_state: Constants.MatchState)
signal round_started(round_number: int)
signal countdown_tick(text: String)
signal timer_updated(seconds_left: float)
signal round_ended(round_number: int, winner_player_id: int, reason: String)
signal wins_updated(p1_wins: int, p2_wins: int)
signal match_completed(summary: Dictionary)

var state: Constants.MatchState = Constants.MatchState.LOADING
var round_number: int = 1
var p1_wins: int = 0
var p2_wins: int = 0
var round_timer: float = Constants.ROUND_DURATION
var match_elapsed: float = 0.0
var round_history: Array[Dictionary] = []

var _p1: Fighter
var _p2: Fighter
var _spawn_p1: Vector2 = Vector2(336, 576)
var _spawn_p2: Vector2 = Vector2(944, 576)
var _round_lock: bool = false
var _countdown_token: int = 0


func setup_match(p1: Fighter, p2: Fighter, spawn1: Vector2, spawn2: Vector2) -> void:
	_p1 = p1
	_p2 = p2
	_spawn_p1 = spawn1
	_spawn_p2 = spawn2
	round_number = 1
	p1_wins = 0
	p2_wins = 0
	match_elapsed = 0.0
	round_history.clear()
	_round_lock = false

	if _p1 != null and not _p1.fighter_defeated.is_connected(_on_fighter_defeated):
		_p1.fighter_defeated.connect(_on_fighter_defeated)
	if _p2 != null and not _p2.fighter_defeated.is_connected(_on_fighter_defeated):
		_p2.fighter_defeated.connect(_on_fighter_defeated)

	wins_updated.emit(p1_wins, p2_wins)


func start_match() -> void:
	round_number = 1
	p1_wins = 0
	p2_wins = 0
	match_elapsed = 0.0
	round_history.clear()
	wins_updated.emit(p1_wins, p2_wins)
	_begin_round()


func _begin_round() -> void:
	if p1_wins >= Constants.ROUNDS_TO_WIN or p2_wins >= Constants.ROUNDS_TO_WIN:
		return
	round_number = round_history.size() + 1
	_round_lock = false
	round_timer = Constants.ROUND_DURATION
	timer_updated.emit(round_timer)
	_set_fighters_input_enabled(false)

	if _p1 != null:
		_p1.reset_for_round(_spawn_p1, true)
	if _p2 != null:
		_p2.reset_for_round(_spawn_p2, false)

	_set_state(Constants.MatchState.COUNTDOWN)
	round_started.emit(round_number)
	_run_countdown()


func _run_countdown() -> void:
	_countdown_token += 1
	var my_token := _countdown_token

	var title := "ROUND %d" % round_number
	if round_number == Constants.TOTAL_MATCH_ROUNDS:
		title = "FINAL ROUND"
	elif round_number > 3:
		title = "TIEBREAKER ROUND"
	countdown_tick.emit(title)
	AudioManager.play_sfx("countdown")
	await _wait_seconds(0.5)
	if my_token != _countdown_token or not is_inside_tree():
		return

	for step in ["3", "2", "1"]:
		countdown_tick.emit(step)
		AudioManager.play_sfx("countdown")
		await _wait_seconds(0.4)
		if my_token != _countdown_token or not is_inside_tree():
			return

	countdown_tick.emit("FIGHT!")
	AudioManager.play_sfx("fight")
	_set_state(Constants.MatchState.PLAYING)
	_set_fighters_input_enabled(true)
	await _wait_seconds(0.35)
	if my_token == _countdown_token and is_inside_tree():
		countdown_tick.emit("")


func _wait_seconds(sec: float) -> void:
	if DisplayServer.get_name() == "headless":
		await get_tree().process_frame
		return
	await get_tree().create_timer(sec, false).timeout


func _process(delta: float) -> void:
	if state != Constants.MatchState.PLAYING:
		return
	match_elapsed += delta
	round_timer = maxf(0.0, round_timer - delta)
	timer_updated.emit(round_timer)
	if round_timer <= 0.0 and not _round_lock:
		_resolve_timeout_round()


func set_paused(paused: bool) -> void:
	if paused and state == Constants.MatchState.PLAYING:
		_set_state(Constants.MatchState.PAUSED)
		get_tree().paused = true
	elif not paused and state == Constants.MatchState.PAUSED:
		get_tree().paused = false
		_set_state(Constants.MatchState.PLAYING)


func _on_fighter_defeated(_defeated_id: int) -> void:
	if _round_lock or state != Constants.MatchState.PLAYING:
		return
	# Defer 1 frame so simultaneous double-KO on the exact same physics tick is caught accurately!
	call_deferred("_resolve_ko_round")


func _resolve_ko_round() -> void:
	if _round_lock or state != Constants.MatchState.PLAYING:
		return
	var p1_dead := _p1 != null and _p1.health <= 0.0
	var p2_dead := _p2 != null and _p2.health <= 0.0
	if p1_dead and p2_dead:
		_finish_round(0, "Double KO")
	elif p2_dead:
		_finish_round(1, "KO")
	elif p1_dead:
		_finish_round(2, "KO")


func _resolve_timeout_round() -> void:
	if _round_lock:
		return
	var hp1 := _p1.health if _p1 != null else 0.0
	var hp2 := _p2.health if _p2 != null else 0.0
	if is_equal_approx(hp1, hp2):
		_finish_round(0, "Time Over - Draw")
	elif hp1 > hp2:
		_finish_round(1, "Time Over")
	else:
		_finish_round(2, "Time Over")


func _finish_round(winner_id: int, reason: String) -> void:
	if _round_lock or state != Constants.MatchState.PLAYING:
		return
	round_number = round_history.size() + 1
	_round_lock = true
	_set_fighters_input_enabled(false)
	_set_state(Constants.MatchState.ROUND_END)

	if winner_id == 1:
		if _p1 != null:
			_p1.set_round_outcome(true)
		if _p2 != null:
			_p2.set_round_outcome(false)
		AudioManager.play_sfx("round_win")
	elif winner_id == 2:
		p2_wins += 1
		if _p2 != null:
			_p2.set_round_outcome(true)
		if _p1 != null:
			_p1.set_round_outcome(false)
		AudioManager.play_sfx("round_win")
	else:
		AudioManager.play_sfx("draw")

	round_history.append({
		"round": round_number,
		"winner": winner_id,
		"reason": reason,
		"p1_hp": _p1.health if _p1 else 0.0,
		"p2_hp": _p2.health if _p2 else 0.0,
	})
	# Derive the score from the unique completed-round records so a duplicate
	# knockout/timeout callback can never award a second win in the same round.
	p1_wins = _count_round_wins(1)
	p2_wins = _count_round_wins(2)

	wins_updated.emit(p1_wins, p2_wins)
	round_ended.emit(round_number, winner_id, reason)

	await _wait_seconds(2.1)
	if not is_inside_tree():
		return

	if p1_wins >= Constants.ROUNDS_TO_WIN or p2_wins >= Constants.ROUNDS_TO_WIN:
		_finish_match(1 if p1_wins >= Constants.ROUNDS_TO_WIN else 2)
	else:
		_begin_round()


func _count_round_wins(player_id: int) -> int:
	var wins := 0
	for outcome in round_history:
		if int(outcome.get("winner", 0)) == player_id:
			wins += 1
	return wins


func _finish_match(match_winner_id: int) -> void:
	_set_state(Constants.MatchState.MATCH_END)
	AudioManager.play_sfx("match_win")
	var winner_char_id := GameManager.p1_character_id if match_winner_id == 1 else GameManager.p2_character_id
	var summary := {
		"winner_player_id": match_winner_id,
		"winner_character_id": winner_char_id,
		"p1_character_id": GameManager.p1_character_id,
		"p2_character_id": GameManager.p2_character_id,
		"arena_id": GameManager.selected_arena_id,
		"p1_wins": p1_wins,
		"p2_wins": p2_wins,
		"duration_seconds": match_elapsed,
		"round_history": round_history.duplicate(true),
		"p1_stats": _collect_fighter_stats(_p1),
		"p2_stats": _collect_fighter_stats(_p2),
	}
	GameManager.set_match_summary(summary)
	GameManager.record_completed_match(summary)
	match_completed.emit(summary)


func _collect_fighter_stats(f: Fighter) -> Dictionary:
	if f == null:
		return {}
	return {
		"damage_dealt": f.stats_damage_dealt,
		"hits_landed": f.stats_hits_landed,
		"blocks": f.stats_blocks,
		"specials_used": f.stats_specials_used,
		"max_combo": f.stats_max_combo,
	}


func _set_fighters_input_enabled(enabled: bool) -> void:
	if _p1 != null and _p1.input_controller != null:
		_p1.input_controller.set_enabled(enabled)
	if _p2 != null and _p2.input_controller != null:
		_p2.input_controller.set_enabled(enabled)


func _set_state(new_state: Constants.MatchState) -> void:
	if state == new_state:
		return
	state = new_state
	match_state_changed.emit(new_state)
