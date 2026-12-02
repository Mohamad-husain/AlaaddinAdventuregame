extends Area2D
## Magical projectile spawned by character special abilities.

signal projectile_hit(target_player_id: int, damage: float, blocked: bool)

var owner_player_id: int = 1
var swing_id: int = 0
var direction: float = 1.0
var speed: float = 640.0
var damage: float = 20.0
var knockback_x: float = 280.0
var lifetime: float = 1.6
var ability_label: String = "Magic"
var _consumed: bool = false

@onready var sprite: Sprite2D = $Sprite2D
@onready var trail_particles: CPUParticles2D = $TrailParticles


func setup(p_owner: int, p_swing: int, p_dir: float, p_frame: int, p_damage: float, p_speed: float, p_tint: Color, p_label: String) -> void:
	owner_player_id = p_owner
	swing_id = p_swing
	direction = 1.0 if p_dir >= 0.0 else -1.0
	damage = p_damage
	speed = p_speed
	ability_label = p_label
	if sprite != null:
		sprite.frame = clampi(p_frame, 0, 7)
		sprite.flip_h = (direction < 0.0)
		sprite.modulate = p_tint
	if trail_particles != null:
		trail_particles.color = p_tint
		if DisplayServer.get_name() != "headless":
			trail_particles.emitting = true


func _ready() -> void:
	area_entered.connect(_on_area_entered)


func _physics_process(delta: float) -> void:
	if _consumed:
		return
	position.x += direction * speed * delta
	lifetime -= delta
	if lifetime <= 0.0 or position.x < -80.0 or position.x > 1360.0:
		queue_free()


func _on_area_entered(area: Area2D) -> void:
	if _consumed or area == null:
		return
	# Clash with opponent projectile
	if area.is_in_group("magic_projectile"):
		var other_owner := int(area.get("owner_player_id"))
		if other_owner != owner_player_id:
			_consumed = true
			area.set("_consumed", true)
			area.queue_free()
			queue_free()
			return

	# Check fighter hurtbox
	if area.is_in_group("fighter_hurtbox"):
		var fighter := area.get_parent()
		if fighter == null:
			return
		if int(fighter.get("player_id")) == owner_player_id:
			return
		_consumed = true
		if fighter.has_method("receive_hit"):
			var blocked: bool = fighter.receive_hit(damage, Vector2(direction * knockback_x, -120.0), swing_id, true, ability_label)
			projectile_hit.emit(int(fighter.get("player_id")), damage, blocked)
		queue_free()
