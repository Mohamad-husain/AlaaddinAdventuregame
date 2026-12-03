class_name BotController
extends FighterInputController
## Offline combat AI for Player VS AI mode. Not related to the Genie chatbot: no language model,
## no network, no randomness beyond a local RandomNumberGenerator.
##
## Design: a small finite state machine whose next behaviour is chosen by utility scoring.
## - Perception: the bot only uses what a player could see on screen (positions, the fighter's
##   visible state/animation, health and energy bars, its own cooldown meters, projectiles on
##   screen, hazards drawn in the arena). Opponent information is delayed by the difficulty's
##   reaction time through an observation queue. Player input devices are never read.
## - Action: the bot returns the same input snapshot a LocalPlayerController returns, so the
##   Fighter applies every rule (cooldowns, energy cost, hit stun, attack recovery, arena bounds)
##   exactly as for a human. Stats are never changed.
## - Difficulty: all tuning comes from BotDifficulty.PROFILES.

enum BotState { IDLE, APPROACH, SPACING, RETREAT, ATTACK, BLOCK, EVADE, JUMP, CROUCH, RECOVER }

const STATE_NAMES := {
	BotState.IDLE: "idle", BotState.APPROACH: "approach", BotState.SPACING: "spacing",
	BotState.RETREAT: "retreat", BotState.ATTACK: "attack", BotState.BLOCK: "block",
	BotState.EVADE: "evade", BotState.JUMP: "jump", BotState.CROUCH: "crouch",
	BotState.RECOVER: "recover",
}

## Horizontal distances (body centre to body centre) at which each attack connects.
## Derived from Fighter hitboxes: light 72 px wide at +54, heavy 88 px at +64, spin 130 px.
const LIGHT_REACH := 92.0
const HEAVY_REACH := 106.0
const SPIN_REACH := 110.0
const VERTICAL_REACH := 70.0
const WALL_MARGIN := 70.0
const WALL_STOP := 26.0
const HAZARD_LOOKAHEAD := 64.0
const PROJECTILE_ALERT_DISTANCE := 380.0
const BLOCK_LOCKOUT := 0.45
## The bot may start an attack from this far and step in to land it.
const STEP_IN_RANGE := 36.0
const DASH_MIN_INTERVAL := 1.5
const STUCK_TIME := 0.2
## A remembered opponent attack is ignored after this long (it is over by then).
const THREAT_MEMORY := 0.3
const OSCILLATION_WINDOW := 1.0
const OSCILLATION_LIMIT := 4
const HISTORY_LIMIT := 64

const GROUNDED_STATES := [
	Constants.FighterState.IDLE, Constants.FighterState.MOVING,
	Constants.FighterState.CROUCHING, Constants.FighterState.BLOCKING,
]
const AIR_STATES := [Constants.FighterState.JUMPING, Constants.FighterState.FALLING]
const OPP_ATTACK_STATES := [Constants.FighterState.ATTACKING, Constants.FighterState.SPECIAL]

var difficulty_id: String = BotDifficulty.DEFAULT
var profile: Dictionary = BotDifficulty.get_profile(BotDifficulty.DEFAULT)
var fighter: Fighter
## Where projectiles are spawned (BattleScene FXHolder). Only hostile ones are considered.
var projectile_root: Node
## Visible arena hazards (ArenaBase.hazard_rects).
var hazard_rects: Array[Rect2] = []
var rng := RandomNumberGenerator.new()

var bot_state: BotState = BotState.IDLE
var state_time := 0.0
## Diagnostics for tests and debugging.
var stats: Dictionary = {}
var transitions: Array = []
var reaction_delays: Array[float] = []
## Every button press the bot sent: {"t": round clock, "button": name}. Blocked (anti-spam) attack
## presses are logged too but marked with "suppressed": true.
var press_log: Array = []
var ticks := 0

var _clock := 0.0
var _decision_timer := 0.0
var _observations: Array = []
var _perceived: Dictionary = {}
var _prev_perceived_opp_state := -1
var _last_attack_press := -100.0
var _block_time := 0.0
var _block_lockout_until := 0.0
var _attack_kind := ""
var _pending := ""
## -1 = no hazard ahead yet, 0 = bot failed to notice the current hazard, 1 = noticed.
var _hazard_decision := -1
var _jump_done := false
var _evade_dash_dir := 0.0
var _last_dash_press := -100.0
var _stuck_time := 0.0
var _last_x := 0.0
## Time (perceived timeline) of an opponent attack the bot has seen but not yet answered.
var _threat_t := -1.0
var _dash_planned := false
var _handled_projectiles: Dictionary = {}
var _last_axis := 0.0
var _dir_changes: Array[float] = []
var _hold_still_until := 0.0
var _last_jump_press := -100.0
var _spacing_target := 0.0


func configure_bot(pid: int, difficulty: String, seed_value: int = -1) -> void:
	player_id = pid
	difficulty_id = BotDifficulty.normalize(difficulty)
	profile = BotDifficulty.get_profile(difficulty_id)
	if seed_value >= 0:
		rng.seed = seed_value
	else:
		rng.randomize()
	reset_runtime()


func set_enabled(value: bool) -> void:
	if value != enabled:
		reset_runtime()
	super.set_enabled(value)


## Clears everything that belongs to one round. Called on enable/disable (countdown, round end).
func reset_runtime() -> void:
	_clock = 0.0
	_decision_timer = 0.0
	_observations.clear()
	_perceived = {}
	_prev_perceived_opp_state = -1
	_last_attack_press = -100.0
	_block_time = 0.0
	_block_lockout_until = 0.0
	_attack_kind = ""
	_pending = ""
	_hazard_decision = -1
	_jump_done = false
	_evade_dash_dir = 0.0
	_last_dash_press = -100.0
	_stuck_time = 0.0
	_last_x = fighter.global_position.x if fighter != null else 0.0
	_threat_t = -1.0
	_dash_planned = false
	_handled_projectiles.clear()
	_last_axis = 0.0
	_dir_changes.clear()
	_hold_still_until = 0.0
	_last_jump_press = -100.0
	press_log.clear() # timestamps are per round
	bot_state = BotState.IDLE
	state_time = 0.0


func get_state_name() -> String:
	return STATE_NAMES[bot_state]


func _sample_input() -> Dictionary:
	if fighter == null:
		fighter = get_parent() as Fighter
	if fighter == null or fighter.opponent == null or fighter.character_data == null:
		return empty_snapshot()
	if is_inside_tree() and get_tree().paused:
		return empty_snapshot()
	return tick(1.0 / float(Engine.physics_ticks_per_second))


## One decision step. Public so tests can drive the bot deterministically.
func tick(dt: float) -> Dictionary:
	ticks += 1
	_clock += dt
	state_time += dt
	var snap := empty_snapshot()
	_record_observation()
	_perceived = _perceive()
	if _perceived.is_empty():
		return snap # Still "reacting" to the start of the round.

	var own_state: int = fighter.current_state
	if own_state in AIR_STATES:
		_air_control(snap)
		_track_opponent_state()
		return snap
	if not own_state in GROUNDED_STATES:
		# Attacking, special, dashing or in hit stun: no input is accepted, so none is sent.
		if bot_state != BotState.RECOVER:
			_enter(BotState.RECOVER)
		_track_opponent_state()
		return snap

	_react()
	_decision_timer -= dt
	var must_decide := bot_state == BotState.RECOVER or (bot_state == BotState.ATTACK and _attack_kind.is_empty())
	if must_decide or (_decision_timer <= 0.0 and state_time >= float(profile["min_state_time"]) and bot_state != BotState.BLOCK):
		_decide()
	_execute(snap, dt)
	_track_opponent_state()
	return snap


# --- perception ---------------------------------------------------------------------------

func _record_observation() -> void:
	var opp := fighter.opponent
	var projectiles: Array = []
	if projectile_root != null and is_instance_valid(projectile_root):
		for node in projectile_root.get_children():
			if node == null or not ("owner_player_id" in node):
				continue
			if int(node.get("owner_player_id")) == player_id or bool(node.get("_consumed")):
				continue
			var p := node as Node2D
			projectiles.append({"id": node.get_instance_id(), "x": p.global_position.x, "y": p.global_position.y, "dir": float(node.get("direction"))})
	_observations.append({
		"t": _clock,
		"opp_x": opp.global_position.x,
		"opp_y": opp.global_position.y,
		"opp_state": int(opp.current_state),
		"opp_health": opp.health,
		"opp_facing_right": opp.facing_right,
		"opp_on_floor": opp.is_on_floor(),
		"projectiles": projectiles,
	})


func _perceive() -> Dictionary:
	var horizon := _clock - float(profile["reaction_time"])
	while _observations.size() > 1 and float(_observations[1]["t"]) <= horizon + 0.00001:
		_observations.pop_front()
	if _observations.is_empty() or float(_observations[0]["t"]) > horizon + 0.00001:
		return {}
	return _observations[0]


func _track_opponent_state() -> void:
	if _perceived.is_empty():
		return
	var opp_state := int(_perceived["opp_state"])
	# Remember attack starts even while the bot is busy, so they can be answered once it can act.
	if opp_state in OPP_ATTACK_STATES and not _prev_perceived_opp_state in OPP_ATTACK_STATES:
		_threat_t = float(_perceived["t"])
	_prev_perceived_opp_state = opp_state


# --- reactive layer (blocking, projectiles) ----------------------------------------------

func _react() -> void:
	var opp_state := int(_perceived["opp_state"])
	var dx := float(_perceived["opp_x"]) - fighter.global_position.x
	var dist := absf(dx)
	var opp_faces_me := (dx < 0.0 and bool(_perceived["opp_facing_right"])) or (dx > 0.0 and not bool(_perceived["opp_facing_right"]))

	# An opponent attack the bot has seen (possibly while it was busy) and not answered yet.
	_track_opponent_state()
	if _threat_t >= 0.0 and float(_perceived["t"]) - _threat_t > THREAT_MEMORY:
		_threat_t = -1.0
	if _threat_t >= 0.0 and opp_state in OPP_ATTACK_STATES:
		var threat_t := _threat_t
		_threat_t = -1.0 # one decision per opponent attack
		if dist <= HEAVY_REACH + 50.0 and opp_faces_me and _clock >= _block_lockout_until and bot_state != BotState.BLOCK:
			if rng.randf() < float(profile["block_chance"]):
				reaction_delays.append(_clock - threat_t)
				_count("reactive_block")
				_attack_kind = ""
				_enter(BotState.BLOCK)
				return
			if fighter._dash_cooldown_timer <= 0.0 and not _wall_behind(float(_perceived["opp_x"])) and rng.randf() < float(profile["dash_use"]) * 0.5:
				reaction_delays.append(_clock - threat_t)
				_count("dash_evade")
				_attack_kind = ""
				_evade_dash_dir = -signf(dx)
				_pending = "dash"
				_enter(BotState.EVADE)
				return

	# Projectiles the bot has seen coming.
	for proj in _perceived["projectiles"]:
		var pid := int(proj["id"])
		if _handled_projectiles.has(pid):
			continue
		var pdx := fighter.global_position.x - float(proj["x"])
		var heading_at_me := signf(pdx) == signf(float(proj["dir"]))
		var same_height := absf(float(proj["y"]) - (fighter.global_position.y - 62.0)) < 80.0
		if not heading_at_me or not same_height or absf(pdx) > PROJECTILE_ALERT_DISTANCE:
			continue
		_handled_projectiles[pid] = true
		if rng.randf() < float(profile["projectile_evade"]):
			_count("projectile_evade")
			_attack_kind = ""
			if absf(pdx) > 150.0 and fighter.is_on_floor():
				_pending = "jump"
				_enter(BotState.EVADE)
			else:
				_enter(BotState.BLOCK)
			return


# --- utility scoring -----------------------------------------------------------------------

func _decide() -> void:
	_decision_timer = float(profile["decision_interval"]) * rng.randf_range(1.0, 1.3)
	var scores := score_behaviours()
	var best: BotState = BotState.IDLE
	var best_score := -INF
	for key in scores:
		if float(scores[key]) > best_score:
			best_score = float(scores[key])
			best = key
	if rng.randf() < float(profile["mistake_chance"]):
		var plausible := [BotState.IDLE, BotState.SPACING, BotState.APPROACH, BotState.RETREAT, BotState.CROUCH]
		best = plausible[rng.randi_range(0, plausible.size() - 1)]
		_count("mistake")
	if best == BotState.ATTACK:
		_attack_kind = _choose_attack_kind()
		if _attack_kind.is_empty():
			best = BotState.SPACING
	if best != bot_state or best == BotState.ATTACK:
		_enter(best)


## Returns BotState -> utility for the current perceived situation.
func score_behaviours() -> Dictionary:
	var opp_x := float(_perceived["opp_x"])
	var opp_y := float(_perceived["opp_y"])
	var opp_state := int(_perceived["opp_state"])
	var my_x := fighter.global_position.x
	var dist := absf(opp_x - my_x)
	var dy := absf(opp_y - fighter.global_position.y)
	var aggression := float(profile["aggression"])
	_spacing_target = float(profile["preferred_range"]) + rng.randf_range(-float(profile["spacing_error"]), float(profile["spacing_error"]))
	var attack_ready := (_clock - _last_attack_press) >= float(profile["attack_gap"])
	var in_reach := dist <= HEAVY_REACH + STEP_IN_RANGE and dy < VERTICAL_REACH
	var cornered := _wall_behind(opp_x)

	var s := {}
	s[BotState.IDLE] = 0.12 + (0.2 if fighter.energy < fighter.character_data.special_energy_cost and dist > 320.0 else 0.0)
	s[BotState.APPROACH] = 0.0
	if dist > _spacing_target + 20.0:
		s[BotState.APPROACH] = 0.25 + aggression * clampf((dist - _spacing_target) / 260.0, 0.3, 1.0)
	s[BotState.SPACING] = 0.35 if absf(dist - _spacing_target) < 60.0 else 0.2
	s[BotState.ATTACK] = 0.0
	if attack_ready and in_reach:
		s[BotState.ATTACK] = 0.4 + aggression * 0.6
		if opp_state == Constants.FighterState.RECOVERING and rng.randf() < float(profile["punish_chance"]):
			s[BotState.ATTACK] += 0.8
			_count("punish")
		if opp_state == Constants.FighterState.BLOCKING:
			s[BotState.ATTACK] -= 0.35
	if attack_ready and _special_ready() and _special_useful(dist, dy):
		var special_score := float(profile["special_use"]) * (1.45 if dist > 220.0 else 0.75)
		s[BotState.ATTACK] = maxf(float(s[BotState.ATTACK]), special_score)
	var losing := fighter.health + 20.0 < float(_perceived["opp_health"])
	s[BotState.RETREAT] = 0.0
	if not cornered and dist < _spacing_target:
		s[BotState.RETREAT] = (1.0 - aggression) * (0.55 if losing else 0.3)
		if opp_state in OPP_ATTACK_STATES:
			s[BotState.RETREAT] += 0.25
	s[BotState.JUMP] = 0.0
	if fighter.is_on_floor() and _clock - _last_jump_press > 0.8:
		if cornered and dist < 140.0:
			s[BotState.JUMP] = 0.3 + float(profile["jump_use"])
		elif dist > 150.0 and dist < 320.0:
			s[BotState.JUMP] = float(profile["jump_use"]) * 0.9
		elif opp_y < fighter.global_position.y - 90.0 and dist < 160.0:
			s[BotState.JUMP] = 0.25 + float(profile["jump_use"])
	s[BotState.CROUCH] = 0.0
	if not bool(_perceived["opp_on_floor"]) and dist > 200.0:
		s[BotState.CROUCH] = 0.1 * (1.0 - aggression)
	# Hysteresis: keep the current behaviour unless another is clearly better.
	if s.has(bot_state):
		s[bot_state] = float(s[bot_state]) + 0.12
	return s


func _choose_attack_kind() -> String:
	var dist := absf(float(_perceived["opp_x"]) - fighter.global_position.x)
	var dy := absf(float(_perceived["opp_y"]) - fighter.global_position.y)
	if _special_ready() and _special_useful(dist, dy) and rng.randf() < float(profile["special_use"]):
		return "special"
	if dist > HEAVY_REACH + STEP_IN_RANGE or dy >= VERTICAL_REACH:
		return ""
	return "heavy" if rng.randf() < float(profile["heavy_ratio"]) else "light"


func _special_ready() -> bool:
	# Both values are visible to a player on their own HUD (energy bar, special cooldown meter).
	return fighter._special_cooldown_timer <= 0.0 and fighter.energy >= fighter.character_data.special_energy_cost


func _special_useful(dist: float, dy: float) -> bool:
	if dy >= VERTICAL_REACH:
		return false
	if fighter.character_data.special_kind == "royal_spin":
		return dist <= SPIN_REACH or dist > 200.0
	return dist > 140.0 or dist < 90.0


# --- execution -----------------------------------------------------------------------------

func _execute(snap: Dictionary, dt: float) -> void:
	var opp_x := float(_perceived["opp_x"])
	var my_x := fighter.global_position.x
	var toward := signf(opp_x - my_x)
	if is_zero_approx(toward):
		toward = 1.0 if fighter.facing_right else -1.0
	var dist := absf(opp_x - my_x)
	var axis := 0.0

	match bot_state:
		BotState.IDLE, BotState.RECOVER:
			axis = 0.0
		BotState.APPROACH:
			if dist > _spacing_target:
				axis = toward
			if _dash_planned and dist > 300.0 and fighter._dash_cooldown_timer <= 0.0 and _clock - _last_dash_press > DASH_MIN_INTERVAL \
					and not _hazard_between(my_x, my_x + toward * 160.0):
				_pending = "dash"
				_dash_planned = false
		BotState.SPACING:
			if dist < _spacing_target - 30.0:
				axis = -toward
			elif dist > _spacing_target + 30.0:
				axis = toward
		BotState.RETREAT:
			axis = -toward
			if _wall_behind(opp_x):
				_count("cornered")
				_enter(BotState.SPACING)
				axis = 0.0
		BotState.ATTACK:
			var reach := LIGHT_REACH if _attack_kind == "light" else HEAVY_REACH
			if _attack_kind == "special":
				if _special_ready():
					_pending = "special"
				else:
					_attack_kind = ""
			elif dist <= reach:
				_pending = _attack_kind
			elif state_time < 0.6:
				axis = toward # step in to land the chosen attack
			else:
				_attack_kind = ""
				_enter(BotState.SPACING)
		BotState.BLOCK:
			snap["block_held"] = true
			_block_time += dt
			var opp_attacking := int(_perceived["opp_state"]) in OPP_ATTACK_STATES
			if _block_time >= float(profile["max_block_time"]) or (not opp_attacking and state_time > 0.15):
				_block_lockout_until = _clock + BLOCK_LOCKOUT
				snap["block_held"] = false
				_enter(BotState.RECOVER) # forces a fresh decision next tick (often a punish)
		BotState.EVADE:
			axis = _evade_dash_dir
			if _pending.is_empty():
				_evade_dash_dir = 0.0
				_enter(BotState.RECOVER)
		BotState.JUMP:
			if _jump_done:
				_enter(BotState.RECOVER) # landed after the jump: choose again
			else:
				_pending = "jump"
				_jump_done = true
				axis = toward
		BotState.CROUCH:
			snap["crouch_held"] = true
			if state_time > 0.35:
				_enter(BotState.SPACING)

	axis = _apply_hazard_rules(axis, my_x, toward)
	axis = _apply_wall_rules(axis, my_x)
	axis = _apply_oscillation_guard(axis)
	_check_obstacle(axis, my_x, dist, dt)
	snap["move_axis"] = axis
	_emit_pending(snap)


## Walking but not moving (crate, platform edge, raised step): jump over it instead of pushing.
func _check_obstacle(axis: float, my_x: float, dist: float, dt: float) -> void:
	var blocked := not is_zero_approx(axis) and dist > 110.0 and absf(my_x - _last_x) < 0.5
	_last_x = my_x
	if not blocked:
		_stuck_time = 0.0
		return
	_stuck_time += dt
	if _stuck_time >= STUCK_TIME and _pending.is_empty() and _clock - _last_jump_press > 0.6:
		_stuck_time = 0.0
		_pending = "jump"
		_count("obstacle_jump")


func _emit_pending(snap: Dictionary) -> void:
	if _pending.is_empty():
		return
	var press := _pending
	_pending = ""
	press_log.append({"t": _clock, "button": press})
	if press_log.size() > HISTORY_LIMIT * 2:
		press_log.pop_front()
	match press:
		"light", "heavy", "special":
			if (_clock - _last_attack_press) < float(profile["attack_gap"]):
				press_log[press_log.size() - 1]["suppressed"] = true
				return # anti button-spam: never press attacks faster than the profile allows
			_last_attack_press = _clock
			snap[press + "_pressed"] = true
			snap["block_held"] = false
			snap["crouch_held"] = false
			_attack_kind = ""
			_count(press)
		"dash":
			_last_dash_press = _clock
			snap["dash_pressed"] = true
			_count("dash")
		"jump":
			_last_jump_press = _clock
			snap["jump_pressed"] = true
			snap["block_held"] = false
			snap["crouch_held"] = false
			_count("jump")


func _air_control(snap: Dictionary) -> void:
	if _perceived.is_empty():
		return
	var opp_x := float(_perceived["opp_x"])
	var my_x := fighter.global_position.x
	var dist := absf(opp_x - my_x)
	var toward := signf(opp_x - my_x)
	var axis := toward if dist > 70.0 else 0.0
	# Never drift down into a hazard if a safe direction exists.
	if _point_in_hazard_x(my_x + axis * HAZARD_LOOKAHEAD) and not _point_in_hazard_x(my_x):
		axis = 0.0
	elif _point_in_hazard_x(my_x):
		axis = toward if axis != 0.0 else (1.0 if fighter.facing_right else -1.0) # keep moving across
	snap["move_axis"] = axis
	if dist <= LIGHT_REACH and absf(float(_perceived["opp_y"]) - fighter.global_position.y) < VERTICAL_REACH \
			and (_clock - _last_attack_press) >= float(profile["attack_gap"]) and rng.randf() < float(profile["aggression"]) * 0.25:
		_pending = "light"
		_emit_pending(snap)


func _apply_hazard_rules(axis: float, my_x: float, toward: float) -> float:
	if is_zero_approx(axis) or hazard_rects.is_empty() or not fighter.is_on_floor():
		return axis
	var ahead := my_x + signf(axis) * HAZARD_LOOKAHEAD
	if not _point_in_hazard_x(ahead) or _point_in_hazard_x(my_x):
		_hazard_decision = -1
		return axis
	if _hazard_decision == -1:
		# One roll per hazard encounter, not per frame.
		_hazard_decision = 1 if rng.randf() < float(profile["hazard_avoidance"]) else 0
		_count("hazard_seen" if _hazard_decision == 1 else "hazard_missed")
	if _hazard_decision == 0:
		return axis # Easy may walk straight in; the arena applies its normal damage.
	# Hazard seen: cross it with a running jump only when moving toward the opponent; otherwise stop.
	if signf(axis) == toward and _clock - _last_jump_press > 0.7:
		_pending = "jump"
		_count("hazard_jump")
		return axis
	_count("hazard_stop")
	return 0.0


func _apply_wall_rules(axis: float, my_x: float) -> float:
	var bounds := _arena_bounds()
	if (axis < 0.0 and my_x <= bounds.x + WALL_STOP) or (axis > 0.0 and my_x >= bounds.y - WALL_STOP):
		_count("wall_stop")
		return 0.0
	return axis


func _apply_oscillation_guard(axis: float) -> float:
	if _clock < _hold_still_until:
		return 0.0
	if not is_zero_approx(axis) and not is_zero_approx(_last_axis) and signf(axis) != signf(_last_axis):
		_dir_changes.append(_clock)
	while not _dir_changes.is_empty() and _dir_changes[0] < _clock - OSCILLATION_WINDOW:
		_dir_changes.pop_front()
	if _dir_changes.size() >= OSCILLATION_LIMIT:
		_dir_changes.clear()
		_hold_still_until = _clock + 0.25
		_count("oscillation_guard")
		_last_axis = 0.0
		return 0.0
	if not is_zero_approx(axis):
		_last_axis = axis
	return axis


# --- helpers -------------------------------------------------------------------------------

func _enter(next: BotState) -> void:
	if next != bot_state:
		transitions.append({"t": _clock, "from": STATE_NAMES[bot_state], "to": STATE_NAMES[next]})
		if transitions.size() > HISTORY_LIMIT:
			transitions.pop_front()
	bot_state = next
	state_time = 0.0
	match next:
		BotState.BLOCK:
			_block_time = 0.0
		BotState.APPROACH:
			_dash_planned = rng.randf() < float(profile["dash_use"])
		BotState.JUMP:
			_jump_done = false
	_count("state_" + STATE_NAMES[next])


func _arena_bounds() -> Vector2:
	var rect := Grid.get_arena_playable_rect()
	return Vector2(maxf(Constants.ARENA_LEFT_BOUND, rect.position.x + 12.0), minf(Constants.ARENA_RIGHT_BOUND, rect.position.x + rect.size.x - 12.0))


func _wall_behind(opp_x: float) -> bool:
	var bounds := _arena_bounds()
	var my_x := fighter.global_position.x
	if opp_x >= my_x:
		return my_x - bounds.x < WALL_MARGIN
	return bounds.y - my_x < WALL_MARGIN


func _point_in_hazard_x(x: float) -> bool:
	for rect in hazard_rects:
		if x >= rect.position.x and x <= rect.position.x + rect.size.x:
			return true
	return false


func _hazard_between(a: float, b: float) -> bool:
	var lo := minf(a, b)
	var hi := maxf(a, b)
	for rect in hazard_rects:
		if rect.position.x <= hi and rect.position.x + rect.size.x >= lo:
			return true
	return false


func _count(key: String) -> void:
	stats[key] = int(stats.get(key, 0)) + 1
