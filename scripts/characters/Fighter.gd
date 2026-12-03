class_name Fighter
extends CharacterBody2D
## Reusable arcade fighter controller driven by CharacterData resources and an abstracted FighterInputController.

signal health_changed(player_id: int, current_hp: float, max_hp: float)
signal energy_changed(player_id: int, current_energy: float, max_energy: float)
signal state_changed(player_id: int, new_state: Constants.FighterState)
signal combo_updated(player_id: int, combo_count: int)
signal special_cooldown_updated(player_id: int, remaining: float, total: float)
signal hit_landed(attacker_id: int, defender_id: int, damage: float, blocked: bool, is_special: bool)
signal fighter_defeated(player_id: int)
signal projectile_spawn_requested(owner_id: int, pos: Vector2, dir: float, swing_id: int, char_data: CharacterData)
signal spark_requested(world_pos: Vector2, frame_idx: int, label_text: String, tint: Color)

const SPRITE_SCALE := Vector2(2.6, 2.6)
const ILLUSTRATED_SPRITE_SCALE := Vector2(0.27, 0.27)
const ILLUSTRATED_SPRITE_Y := -60.5
const ANIM_LAYOUT := [
	["idle", 0, 4, 7.0, true],
	["walk_forward", 4, 4, 10.0, true],
	["walk_backward", 8, 4, 9.0, true],
	["jump", 12, 2, 8.0, false],
	["fall", 14, 2, 8.0, true],
	["land", 16, 2, 14.0, false],
	["crouch", 18, 2, 6.0, true],
	["dash", 20, 2, 12.0, true],
	["block", 22, 2, 8.0, true],
	["light_attack", 24, 4, 18.0, false],
	["heavy_attack", 28, 4, 13.0, false],
	["special", 32, 4, 13.0, false],
	["hit", 36, 2, 12.0, false],
	["recovery", 38, 2, 10.0, false],
	["victory", 40, 4, 8.0, true],
	["defeat", 44, 4, 7.0, false],
]

@export var player_id: int = 1
@export var character_data: CharacterData

@onready var animated_sprite: AnimatedSprite2D = $AnimatedSprite2D
@onready var anim_player: AnimationPlayer = $AnimationPlayer
@onready var body_collision: CollisionShape2D = $BodyCollision
@onready var hitbox_area: Area2D = $HitboxArea
@onready var hitbox_shape: CollisionShape2D = $HitboxArea/HitboxShape
@onready var hurtbox_area: Area2D = $HurtboxArea
@onready var hurtbox_shape: CollisionShape2D = $HurtboxArea/HurtboxShape
@onready var shadow_poly: Polygon2D = $Shadow
@onready var player_ring: Polygon2D = $PlayerRing
@onready var player_tag: Label = $PlayerTag
@onready var shield_aura: Polygon2D = $ShieldAura
@onready var trail_particles: CPUParticles2D = $TrailParticles

var input_controller: FighterInputController
var opponent: Fighter

var current_state: Constants.FighterState = Constants.FighterState.IDLE
var facing_right: bool = true
var mirror_tint: Color = Color.WHITE
var sprite_base_scale: Vector2 = SPRITE_SCALE
var uses_illustrated_art: bool = false
## Set by ArenaBase for shared, low-strength environmental wind.
var environmental_wind_x: float = 0.0

var health: float = Constants.DEFAULT_HEALTH
var max_health: float = Constants.DEFAULT_HEALTH
var energy: float = Constants.STARTING_ENERGY
var max_energy: float = Constants.DEFAULT_ENERGY

var combo_count: int = 0
var _combo_timer: float = 0.0
const COMBO_WINDOW: float = 1.6

# Match stats
var stats_damage_dealt: float = 0.0
var stats_hits_landed: int = 0
var stats_blocks: int = 0
var stats_specials_used: int = 0
var stats_max_combo: int = 0

# Action timers & cooldowns
var _state_timer: float = 0.0
var _dash_cooldown_timer: float = 0.0
var _special_cooldown_timer: float = 0.0
var _mystic_shield_timer: float = 0.0
var _was_in_air: bool = false

# Attack swing state
var _active_attack_kind: String = "" # "light", "heavy", "special_spin"
var _attack_swing_id: int = 0
var _hitbox_active: bool = false
var _special_projectile_fired: bool = false
var _received_swing_ids: Array[int] = []
var _dash_dir: float = 1.0

static var _global_swing_counter: int = 1


func _ready() -> void:
	_setup_animation_player()
	if hitbox_area != null:
		hitbox_area.monitoring = false
		hitbox_area.monitorable = false
		hitbox_area.area_entered.connect(_on_hitbox_area_entered)
	if character_data != null:
		apply_character_data(character_data, player_id, mirror_tint)


func configure(pid: int, data: CharacterData, controller: FighterInputController, use_alt_tint: bool = false) -> void:
	player_id = pid
	character_data = data
	input_controller = controller
	if controller != null and controller.get_parent() == null:
		add_child(controller)
	mirror_tint = data.p2_alt_tint if (use_alt_tint and data != null) else Color.WHITE
	if is_node_ready():
		apply_character_data(data, pid, mirror_tint)


func apply_character_data(data: CharacterData, pid: int, tint: Color = Color.WHITE) -> void:
	character_data = data
	player_id = pid
	mirror_tint = tint
	if data == null:
		return

	max_health = data.max_health
	max_energy = data.max_energy
	health = max_health
	energy = Constants.STARTING_ENERGY

	uses_illustrated_art = CharacterVisuals.is_illustrated(data.sprite_sheet_path)
	sprite_base_scale = ILLUSTRATED_SPRITE_SCALE if uses_illustrated_art else SPRITE_SCALE
	_build_sprite_frames(data.sprite_sheet_path)
	if animated_sprite != null:
		animated_sprite.scale = sprite_base_scale
		animated_sprite.position.y = ILLUSTRATED_SPRITE_Y if uses_illustrated_art else -76.0
		if uses_illustrated_art:
			animated_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		else:
			animated_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		animated_sprite.modulate = mirror_tint
		animated_sprite.play("idle")
	if anim_player != null:
		_setup_animation_player()
	set_facing_right(facing_right)

	if player_tag != null:
		player_tag.text = "P%d" % pid
		var tag_col := Constants.COLOR_TURQUOISE_BRIGHT if pid == 1 else Constants.COLOR_GOLD_BRIGHT
		player_tag.add_theme_color_override("font_color", tag_col)
	if player_ring != null:
		var ring_col := Color(0.15, 0.71, 0.65, 0.55) if pid == 1 else Color(0.95, 0.71, 0.24, 0.55)
		player_ring.color = ring_col
	if trail_particles != null:
		trail_particles.color = data.accent_color


func reset_for_round(spawn_pos: Vector2, face_right: bool) -> void:
	global_position = spawn_pos
	velocity = Vector2.ZERO
	environmental_wind_x = 0.0
	health = max_health
	energy = Constants.STARTING_ENERGY
	combo_count = 0
	_combo_timer = 0.0
	_state_timer = 0.0
	_dash_cooldown_timer = 0.0
	_special_cooldown_timer = 0.0
	_mystic_shield_timer = 0.0
	_was_in_air = false
	_active_attack_kind = ""
	_hitbox_active = false
	_special_projectile_fired = false
	_received_swing_ids.clear()
	if hitbox_area != null:
		hitbox_area.set_deferred("monitoring", false)
	if shield_aura != null:
		shield_aura.visible = false
	if player_ring != null:
		player_ring.visible = true
	if player_tag != null:
		player_tag.visible = true
	if animated_sprite != null:
		animated_sprite.rotation = 0.0
		animated_sprite.position.y = ILLUSTRATED_SPRITE_Y if uses_illustrated_art else -76.0
		animated_sprite.scale = sprite_base_scale
	if anim_player != null and anim_player.has_animation("reset_pose"):
		anim_player.play("reset_pose")
	set_facing_right(face_right)
	_force_state(Constants.FighterState.IDLE)
	health_changed.emit(player_id, health, max_health)
	energy_changed.emit(player_id, energy, max_energy)
	combo_updated.emit(player_id, 0)
	special_cooldown_updated.emit(player_id, 0.0, character_data.special_cooldown if character_data else 2.0)


func set_facing_right(face_r: bool) -> void:
	facing_right = face_r
	if animated_sprite != null:
		animated_sprite.flip_h = (facing_right != CharacterVisuals.base_faces_right(character_data.sprite_sheet_path)) if uses_illustrated_art and character_data != null else not facing_right
	var sign_dir := 1.0 if facing_right else -1.0
	if hitbox_area != null:
		hitbox_area.position.x = 58.0 * sign_dir


func set_round_outcome(won: bool) -> void:
	_hitbox_active = false
	if hitbox_area != null:
		hitbox_area.set_deferred("monitoring", false)
	if won:
		velocity = Vector2.ZERO
		_force_state(Constants.FighterState.VICTORY)
	else:
		_start_knockdown()


func _start_knockdown() -> void:
	_force_state(Constants.FighterState.DEFEATED)
	var fall_direction := -1.0 if facing_right else 1.0
	velocity = Vector2(fall_direction * 165.0, -275.0)
	if player_ring != null:
		player_ring.visible = false
	if player_tag != null:
		player_tag.visible = false
	if shield_aura != null:
		shield_aura.visible = false
	if trail_particles != null:
		trail_particles.emitting = false
	if animated_sprite == null:
		return
	if animated_sprite.sprite_frames != null and animated_sprite.sprite_frames.has_animation("hit"):
		animated_sprite.play("hit")
	var tween := create_tween().set_parallel(true)
	tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	tween.tween_property(animated_sprite, "rotation", fall_direction * 0.72, 0.24)
	tween.tween_property(animated_sprite, "position:y", animated_sprite.position.y + 8.0, 0.24)
	tween.chain().tween_interval(0.06)
	tween.tween_callback(_settle_knockdown)


func _settle_knockdown() -> void:
	if current_state != Constants.FighterState.DEFEATED or animated_sprite == null:
		return
	velocity.x = 0.0
	animated_sprite.rotation = 0.0
	animated_sprite.position.y = _get_grounded_defeat_sprite_y()
	if animated_sprite.sprite_frames.has_animation("defeat"):
		animated_sprite.play("defeat")


func _get_grounded_defeat_sprite_y() -> float:
	if not uses_illustrated_art or animated_sprite.sprite_frames == null or not animated_sprite.sprite_frames.has_animation("defeat"):
		return -76.0
	var frame := animated_sprite.sprite_frames.get_frame_texture("defeat", 0)
	if frame == null:
		return ILLUSTRATED_SPRITE_Y
	var image := frame.get_image()
	if image == null:
		return ILLUSTRATED_SPRITE_Y
	var used_rect := image.get_used_rect()
	if used_rect.size.y <= 0:
		return ILLUSTRATED_SPRITE_Y
	var bottom_from_center := used_rect.position.y + used_rect.size.y - frame.get_height() * 0.5
	return -bottom_from_center * sprite_base_scale.y


func _physics_process(delta: float) -> void:
	if character_data == null:
		return

	_update_timers(delta)
	_update_shadow()

	if current_state in [Constants.FighterState.DEFEATED, Constants.FighterState.VICTORY]:
		if not is_on_floor():
			velocity.y += Constants.GRAVITY * delta
		else:
			velocity.x = move_toward(velocity.x, 0.0, 900.0 * delta)
		move_and_slide()
		_clamp_to_arena()
		return

	var snap := input_controller.get_input_snapshot() if input_controller != null else FighterInputController.empty_snapshot()
	_process_state_machine(delta, snap)
	if not is_zero_approx(environmental_wind_x):
		var wind_speed_limit := character_data.move_speed * 1.2
		velocity.x = clampf(velocity.x + environmental_wind_x * delta, -wind_speed_limit, wind_speed_limit)

	# Gravity
	if not is_on_floor():
		velocity.y += Constants.GRAVITY * delta
		_was_in_air = true
	else:
		if _was_in_air:
			_was_in_air = false
			_on_landed()

	move_and_slide()
	_resolve_opponent_pushbox()
	_clamp_to_arena()

	# Auto-face opponent when idle/moving/crouching/blocking on ground
	if opponent != null and current_state in [
		Constants.FighterState.IDLE,
		Constants.FighterState.MOVING,
		Constants.FighterState.CROUCHING,
		Constants.FighterState.BLOCKING,
	]:
		set_facing_right(opponent.global_position.x >= global_position.x)


func _update_timers(delta: float) -> void:
	if _dash_cooldown_timer > 0.0:
		_dash_cooldown_timer = maxf(0.0, _dash_cooldown_timer - delta)
	if _special_cooldown_timer > 0.0:
		_special_cooldown_timer = maxf(0.0, _special_cooldown_timer - delta)
		special_cooldown_updated.emit(player_id, _special_cooldown_timer, character_data.special_cooldown)
	if _mystic_shield_timer > 0.0:
		_mystic_shield_timer = maxf(0.0, _mystic_shield_timer - delta)
		if shield_aura != null:
			shield_aura.visible = _mystic_shield_timer > 0.0 or current_state == Constants.FighterState.BLOCKING
	elif shield_aura != null:
		shield_aura.visible = (current_state == Constants.FighterState.BLOCKING)

	if _combo_timer > 0.0:
		_combo_timer -= delta
		if _combo_timer <= 0.0 and combo_count > 0:
			combo_count = 0
			combo_updated.emit(player_id, 0)

	# Passive energy regeneration during active play
	if input_controller != null and input_controller.enabled and energy < max_energy:
		_add_energy(Constants.ENERGY_REGEN_PER_SEC * delta)


func _process_state_machine(delta: float, snap: Dictionary) -> void:
	var move_axis := float(snap.get("move_axis", 0.0))
	var jump_pressed := bool(snap.get("jump_pressed", false))
	var crouch_held := bool(snap.get("crouch_held", false))
	var light_pressed := bool(snap.get("light_pressed", false))
	var heavy_pressed := bool(snap.get("heavy_pressed", false))
	var block_held := bool(snap.get("block_held", false))
	var special_pressed := bool(snap.get("special_pressed", false))
	var dash_pressed := bool(snap.get("dash_pressed", false))

	match current_state:
		Constants.FighterState.IDLE, Constants.FighterState.MOVING, Constants.FighterState.CROUCHING, Constants.FighterState.BLOCKING:
			if not is_on_floor():
				_transition_to(Constants.FighterState.FALLING if velocity.y > 0.0 else Constants.FighterState.JUMPING)
				return

			if special_pressed and _can_use_special():
				_start_special()
				return
			if heavy_pressed:
				_start_attack("heavy")
				return
			if light_pressed:
				_start_attack("light")
				return
			if dash_pressed and _dash_cooldown_timer <= 0.0:
				_start_dash(move_axis)
				return
			if block_held:
				velocity.x = move_toward(velocity.x, 0.0, 1400.0 * delta)
				_transition_to(Constants.FighterState.BLOCKING)
				return
			if jump_pressed:
				velocity.y = character_data.jump_velocity
				AudioManager.play_sfx("jump")
				if anim_player != null and anim_player.has_animation("jump_squash"):
					anim_player.play("jump_squash")
				_transition_to(Constants.FighterState.JUMPING)
				return
			if crouch_held:
				velocity.x = move_toward(velocity.x, 0.0, 1400.0 * delta)
				_transition_to(Constants.FighterState.CROUCHING)
				return

			if absf(move_axis) > 0.1:
				var forward := (move_axis > 0.0 and facing_right) or (move_axis < 0.0 and not facing_right)
				var spd := character_data.move_speed * (1.0 if forward else character_data.back_walk_multiplier)
				velocity.x = move_axis * spd
				_transition_to(Constants.FighterState.MOVING)
				_play_walk_anim(forward)
			else:
				velocity.x = move_toward(velocity.x, 0.0, 1600.0 * delta)
				_transition_to(Constants.FighterState.IDLE)

		Constants.FighterState.JUMPING, Constants.FighterState.FALLING:
			# Allow air drift and air light attack
			if absf(move_axis) > 0.1:
				velocity.x = move_toward(velocity.x, move_axis * character_data.move_speed * 0.9, 1400.0 * delta)
			if light_pressed:
				_start_attack("light")
				return
			if is_on_floor():
				_transition_to(Constants.FighterState.IDLE)
			elif velocity.y >= 0.0 and current_state == Constants.FighterState.JUMPING:
				_transition_to(Constants.FighterState.FALLING)

		Constants.FighterState.DASHING:
			_state_timer -= delta
			velocity.x = _dash_dir * character_data.dash_speed
			velocity.y = 0.0 if character_data.is_floating else velocity.y
			if _state_timer <= 0.0:
				velocity.x *= 0.35
				if trail_particles != null:
					trail_particles.emitting = false
				_transition_to(Constants.FighterState.IDLE if is_on_floor() else Constants.FighterState.FALLING)

		Constants.FighterState.ATTACKING:
			_state_timer -= delta
			if is_on_floor():
				velocity.x = move_toward(velocity.x, 0.0, 1400.0 * delta)
			_update_attack_windows()
			if _state_timer <= 0.0:
				_end_attack_hitbox()
				_transition_to(Constants.FighterState.RECOVERING)
				_state_timer = 0.10 if _active_attack_kind == "light" else 0.18

		Constants.FighterState.SPECIAL:
			_state_timer -= delta
			velocity.x = move_toward(velocity.x, 0.0, 1400.0 * delta)
			if not _special_projectile_fired and _state_timer <= 0.24:
				_execute_special_payload()
			if _state_timer <= 0.0:
				_end_attack_hitbox()
				_transition_to(Constants.FighterState.RECOVERING)
				_state_timer = 0.16

		Constants.FighterState.RECOVERING:
			_state_timer -= delta
			velocity.x = move_toward(velocity.x, 0.0, 1300.0 * delta)
			if _state_timer <= 0.0:
				_transition_to(Constants.FighterState.IDLE if is_on_floor() else Constants.FighterState.FALLING)


func _on_landed() -> void:
	AudioManager.play_sfx("land")
	if anim_player != null and anim_player.has_animation("land_squash"):
		anim_player.play("land_squash")
	if current_state in [Constants.FighterState.JUMPING, Constants.FighterState.FALLING]:
		if animated_sprite != null and animated_sprite.sprite_frames.has_animation("land"):
			animated_sprite.play("land")
		_transition_to(Constants.FighterState.IDLE)


func _start_dash(move_axis: float) -> void:
	_dash_cooldown_timer = character_data.dash_cooldown
	_dash_dir = (1.0 if move_axis > 0.1 else (-1.0 if move_axis < -0.1 else (1.0 if facing_right else -1.0)))
	_state_timer = character_data.dash_duration
	AudioManager.play_sfx("dash")
	if trail_particles != null and DisplayServer.get_name() != "headless":
		trail_particles.emitting = true
	_transition_to(Constants.FighterState.DASHING)


func _start_attack(kind: String) -> void:
	_active_attack_kind = kind
	_global_swing_counter += 1
	_attack_swing_id = _global_swing_counter
	_hitbox_active = false
	if hitbox_area != null:
		hitbox_area.set_deferred("monitoring", false)
	if kind == "light":
		_state_timer = 0.24
		AudioManager.play_sfx("light_attack")
	else:
		_state_timer = 0.38
		AudioManager.play_sfx("heavy_attack")
	_transition_to(Constants.FighterState.ATTACKING)
	if animated_sprite != null:
		animated_sprite.play("light_attack" if kind == "light" else "heavy_attack")


func _update_attack_windows() -> void:
	var active_now := false
	if _active_attack_kind == "light":
		active_now = (_state_timer <= 0.18 and _state_timer >= 0.06)
	elif _active_attack_kind == "heavy":
		active_now = (_state_timer <= 0.26 and _state_timer >= 0.10)
	elif _active_attack_kind == "special_spin":
		active_now = (_state_timer <= 0.28 and _state_timer >= 0.10)

	if active_now != _hitbox_active:
		_hitbox_active = active_now
		if hitbox_area != null:
			hitbox_area.monitoring = active_now
			if active_now:
				# Position hitbox size dynamically for light vs heavy vs spin
				var shape := hitbox_shape.shape as RectangleShape2D
				if shape != null:
					if _active_attack_kind == "special_spin":
						shape.size = Vector2(130, 110)
						hitbox_area.position.x = 0.0
					elif _active_attack_kind == "heavy":
						shape.size = Vector2(88, 92)
						hitbox_area.position.x = 64.0 * (1.0 if facing_right else -1.0)
					else:
						shape.size = Vector2(72, 76)
						hitbox_area.position.x = 54.0 * (1.0 if facing_right else -1.0)


func _end_attack_hitbox() -> void:
	_hitbox_active = false
	if hitbox_area != null:
		hitbox_area.set_deferred("monitoring", false)


func _can_use_special() -> bool:
	if character_data == null:
		return false
	return _special_cooldown_timer <= 0.0 and energy >= character_data.special_energy_cost


func _start_special() -> void:
	energy = maxf(0.0, energy - character_data.special_energy_cost)
	energy_changed.emit(player_id, energy, max_energy)
	_special_cooldown_timer = character_data.special_cooldown
	special_cooldown_updated.emit(player_id, _special_cooldown_timer, character_data.special_cooldown)
	stats_specials_used += 1

	_global_swing_counter += 1
	_attack_swing_id = _global_swing_counter
	_special_projectile_fired = false
	_state_timer = 0.40
	AudioManager.play_sfx(character_data.special_sfx_key)
	if anim_player != null and anim_player.has_animation("special_surge"):
		anim_player.play("special_surge")
	_transition_to(Constants.FighterState.SPECIAL)


func _execute_special_payload() -> void:
	_special_projectile_fired = true
	var dir := 1.0 if facing_right else -1.0
	var muzzle := global_position + Vector2(56.0 * dir, -62.0)

	if character_data.special_kind == "shadow_orb":
		# Jafar activates Mystic Shield + fires Shadow Orb
		_mystic_shield_timer = 2.4
		if shield_aura != null:
			shield_aura.visible = true
	elif character_data.special_kind == "royal_spin":
		# Jasmine triggers close-range Wind Spin shockwave + fires Royal Magic crescent
		_active_attack_kind = "special_spin"
		_update_attack_windows()

	projectile_spawn_requested.emit(player_id, muzzle, dir, _attack_swing_id, character_data)
	spark_requested.emit(muzzle, 2, character_data.ability_names[0] if character_data.ability_names.size() > 0 else "SPECIAL!", character_data.accent_color)


func _on_hitbox_area_entered(area: Area2D) -> void:
	if not _hitbox_active or area == null:
		return
	if not area.is_in_group("fighter_hurtbox"):
		return
	var target := area.get_parent() as Fighter
	if target == null or target == self or target.player_id == player_id:
		return

	var dmg := character_data.light_damage
	var kb := Vector2(180.0 * (1.0 if facing_right else -1.0), -90.0)
	var label := ""
	if _active_attack_kind == "heavy":
		dmg = character_data.heavy_damage
		kb = Vector2(310.0 * (1.0 if facing_right else -1.0), -160.0)
	elif _active_attack_kind == "special_spin":
		dmg = character_data.special_damage * 0.75
		kb = Vector2(340.0 * (1.0 if facing_right else -1.0), -180.0)
		label = "Wind Spin!"

	target.receive_hit(dmg, kb, _attack_swing_id, _active_attack_kind == "special_spin", label)


func receive_hit(raw_damage: float, knockback: Vector2, swing_id: int, is_special: bool = false, hit_label: String = "") -> bool:
	if current_state in [Constants.FighterState.DEFEATED, Constants.FighterState.VICTORY]:
		return false
	if swing_id in _received_swing_ids:
		return false # Prevent duplicate damage from the same swing/projectile
	_received_swing_ids.append(swing_id)
	if _received_swing_ids.size() > 20:
		_received_swing_ids.pop_front()

	var is_blocking := (current_state == Constants.FighterState.BLOCKING)
	var final_damage := raw_damage
	if is_blocking:
		final_damage *= 0.25
		stats_blocks += 1
	elif _mystic_shield_timer > 0.0:
		final_damage *= 0.55

	final_damage = maxf(1.0, roundf(final_damage))
	health = maxf(0.0, health - final_damage)
	health_changed.emit(player_id, health, max_health)

	# Reward attacker energy & combo
	if opponent != null:
		opponent.register_outgoing_hit(final_damage, is_blocking, is_special)
	hit_landed.emit(opponent.player_id if opponent else 0, player_id, final_damage, is_blocking, is_special)

	var spark_pos := global_position + Vector2(0, -64)
	if is_blocking:
		AudioManager.play_sfx("block")
		velocity.x = knockback.x * 0.35
		spark_requested.emit(spark_pos, 2, "BLOCK!", Constants.COLOR_TURQUOISE_BRIGHT)
		_add_energy(5.0)
	else:
		AudioManager.play_sfx("hit")
		_end_attack_hitbox()
		velocity = knockback
		if anim_player != null and anim_player.has_animation("hit_flash"):
			anim_player.play("hit_flash")
		var popup := hit_label if not hit_label.is_empty() else ("-%d" % int(final_damage))
		spark_requested.emit(spark_pos, 1 if is_special else 0, popup, Constants.COLOR_GOLD_BRIGHT)
		_add_energy(7.0)
		if health <= 0.0:
			_force_state(Constants.FighterState.DEFEATED)
			fighter_defeated.emit(player_id)
		else:
			_force_state(Constants.FighterState.RECOVERING)
			_state_timer = 0.20
			if animated_sprite != null:
				animated_sprite.play("hit")
	return is_blocking


func register_outgoing_hit(damage_dealt: float, was_blocked: bool, _is_special: bool) -> void:
	stats_damage_dealt += damage_dealt
	if not was_blocked:
		stats_hits_landed += 1
		combo_count += 1
		_combo_timer = COMBO_WINDOW
		stats_max_combo = maxi(stats_max_combo, combo_count)
		combo_updated.emit(player_id, combo_count)
		_add_energy(10.0)


func _add_energy(amount: float) -> void:
	var prev := energy
	energy = clampf(energy + amount, 0.0, max_energy)
	if not is_equal_approx(prev, energy):
		energy_changed.emit(player_id, energy, max_energy)


func _transition_to(new_state: Constants.FighterState) -> void:
	if current_state == new_state:
		return
	if current_state in [Constants.FighterState.DEFEATED, Constants.FighterState.VICTORY]:
		return
	_force_state(new_state)


func _force_state(new_state: Constants.FighterState) -> void:
	current_state = new_state
	state_changed.emit(player_id, new_state)
	_update_crouch_hurtbox(new_state == Constants.FighterState.CROUCHING)
	_play_state_animation(new_state)


func _update_crouch_hurtbox(crouching: bool) -> void:
	if hurtbox_shape == null:
		return
	var shape := hurtbox_shape.shape as RectangleShape2D
	if shape == null:
		return
	if crouching:
		shape.size = Vector2(56, 76)
		hurtbox_area.position.y = -40.0
	else:
		shape.size = Vector2(56, 114)
		hurtbox_area.position.y = -60.0


func _play_state_animation(state: Constants.FighterState) -> void:
	if animated_sprite == null or animated_sprite.sprite_frames == null:
		return
	match state:
		Constants.FighterState.IDLE:
			animated_sprite.play("idle")
		Constants.FighterState.MOVING:
			pass # handled by _play_walk_anim
		Constants.FighterState.JUMPING:
			animated_sprite.play("jump")
		Constants.FighterState.FALLING:
			animated_sprite.play("fall")
		Constants.FighterState.CROUCHING:
			animated_sprite.play("crouch")
		Constants.FighterState.DASHING:
			animated_sprite.play("dash")
		Constants.FighterState.BLOCKING:
			animated_sprite.play("block")
		Constants.FighterState.SPECIAL:
			animated_sprite.play("special")
		Constants.FighterState.RECOVERING:
			if animated_sprite.animation != "hit":
				animated_sprite.play("recovery")
		Constants.FighterState.VICTORY:
			animated_sprite.play("victory")
		Constants.FighterState.DEFEATED:
			animated_sprite.play("defeat")


func _play_walk_anim(forward: bool) -> void:
	if animated_sprite == null:
		return
	var anim_name := "walk_forward" if forward else "walk_backward"
	if animated_sprite.animation != anim_name:
		animated_sprite.play(anim_name)


func _resolve_opponent_pushbox() -> void:
	if opponent == null:
		return
	var dx := global_position.x - opponent.global_position.x
	var dy := absf(global_position.y - opponent.global_position.y)
	if dy < 85.0 and absf(dx) < Constants.PLAYER_PUSH_SPACING:
		var push_dir := 1.0 if dx >= 0.0 else -1.0
		if is_zero_approx(dx):
			push_dir = -1.0 if player_id == 1 else 1.0
		var overlap := (Constants.PLAYER_PUSH_SPACING - absf(dx)) * 0.5
		global_position.x += push_dir * overlap


func _clamp_to_arena() -> void:
	var rect := Grid.get_arena_playable_rect()
	var left := maxf(Constants.ARENA_LEFT_BOUND, rect.position.x + 12.0)
	var right := minf(Constants.ARENA_RIGHT_BOUND, rect.position.x + rect.size.x - 12.0)
	global_position.x = clampf(global_position.x, left, right)


func _update_shadow() -> void:
	if shadow_poly == null:
		return
	var ground_y := Grid.get_ground_world_y()
	var height_above := maxf(0.0, ground_y - global_position.y)
	var scale_f := clampf(1.0 - height_above / 380.0, 0.4, 1.0)
	shadow_poly.scale = Vector2(scale_f, scale_f)
	shadow_poly.position.y = height_above


func _build_sprite_frames(sheet_path: String) -> void:
	var illustrated_frames := CharacterVisuals.build_frames(sheet_path, ANIM_LAYOUT)
	if illustrated_frames != null:
		if animated_sprite != null:
			animated_sprite.sprite_frames = illustrated_frames
		return
	var tex: Texture2D = load(sheet_path)
	if tex == null or animated_sprite == null:
		return
	var sf := SpriteFrames.new()
	if sf.has_animation("default"):
		sf.remove_animation("default")

	for entry in ANIM_LAYOUT:
		var anim_name: String = entry[0]
		var start_idx: int = entry[1]
		var count: int = entry[2]
		var fps: float = entry[3]
		var should_loop: bool = entry[4]
		sf.add_animation(anim_name)
		sf.set_animation_speed(anim_name, fps)
		sf.set_animation_loop(anim_name, should_loop)
		for i in range(count):
			var cell_idx := start_idx + i
			var col := cell_idx % 8
			var row := cell_idx / 8
			var atlas := AtlasTexture.new()
			atlas.atlas = tex
			atlas.region = Rect2(col * 64, row * 64, 64, 64)
			sf.add_frame(anim_name, atlas)

	animated_sprite.sprite_frames = sf


func _setup_animation_player() -> void:
	if anim_player == null:
		return
	var lib := AnimationLibrary.new()

	var reset_anim := Animation.new()
	reset_anim.length = 0.05
	var t_scale := reset_anim.add_track(Animation.TYPE_VALUE)
	reset_anim.track_set_path(t_scale, NodePath("AnimatedSprite2D:scale"))
	reset_anim.track_insert_key(t_scale, 0.0, sprite_base_scale)
	var t_mod := reset_anim.add_track(Animation.TYPE_VALUE)
	reset_anim.track_set_path(t_mod, NodePath("AnimatedSprite2D:modulate"))
	reset_anim.track_insert_key(t_mod, 0.0, mirror_tint)
	lib.add_animation("reset_pose", reset_anim)

	var hit_anim := Animation.new()
	hit_anim.length = 0.20
	var hm := hit_anim.add_track(Animation.TYPE_VALUE)
	hit_anim.track_set_path(hm, NodePath("AnimatedSprite2D:modulate"))
	hit_anim.track_insert_key(hm, 0.0, Color(1.4, 0.55, 0.55, 1.0))
	hit_anim.track_insert_key(hm, 0.20, mirror_tint)
	lib.add_animation("hit_flash", hit_anim)

	var jump_anim := Animation.new()
	jump_anim.length = 0.16
	var js := jump_anim.add_track(Animation.TYPE_VALUE)
	jump_anim.track_set_path(js, NodePath("AnimatedSprite2D:scale"))
	jump_anim.track_insert_key(js, 0.0, Vector2(sprite_base_scale.x * 0.88, sprite_base_scale.y * 1.14))
	jump_anim.track_insert_key(js, 0.16, sprite_base_scale)
	lib.add_animation("jump_squash", jump_anim)

	var land_anim := Animation.new()
	land_anim.length = 0.14
	var ls := land_anim.add_track(Animation.TYPE_VALUE)
	land_anim.track_set_path(ls, NodePath("AnimatedSprite2D:scale"))
	land_anim.track_insert_key(ls, 0.0, Vector2(sprite_base_scale.x * 1.15, sprite_base_scale.y * 0.85))
	land_anim.track_insert_key(ls, 0.14, sprite_base_scale)
	lib.add_animation("land_squash", land_anim)

	var spec_anim := Animation.new()
	spec_anim.length = 0.28
	var sm := spec_anim.add_track(Animation.TYPE_VALUE)
	spec_anim.track_set_path(sm, NodePath("AnimatedSprite2D:modulate"))
	spec_anim.track_insert_key(sm, 0.0, Color(1.3, 1.3, 1.5, 1.0))
	spec_anim.track_insert_key(sm, 0.28, mirror_tint)
	lib.add_animation("special_surge", spec_anim)

	if anim_player.has_animation_library(""):
		anim_player.remove_animation_library("")
	anim_player.add_animation_library("", lib)
