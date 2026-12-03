class_name ArenaBase
extends Node2D
## Builds each arena from its supplied layout and reusable collision primitives.

const ARENA_ASSET_ROOT := "res://assets/arenas"
const ARENA_DIRS := {
	"marketplace": "agrabah_marketplace",
	"palace": "royal_palace",
	"cave": "cave_of_wonders",
	"desert": "arabian_desert",
}
const ENVIRONMENTAL_SWING_START := -1000000
const ARENA_ART_BAND_FILL_SHADER: Shader = preload("res://shaders/arena_band_fill.gdshader")

@export var arena_id: String = "marketplace"
@export var arena_data: ArenaData

@onready var sky_sprite: Sprite2D = $ParallaxSky/SkySprite
@onready var far_sprite: Sprite2D = $ParallaxFar/FarSprite
@onready var mid_sprite: Sprite2D = $ParallaxMid/MidSprite
@onready var ground_layer: TileMapLayer = $GroundLayer
@onready var env_layer: TileMapLayer = $EnvironmentLayer
@onready var decor_layer: TileMapLayer = $DecorationsLayer
@onready var boundary_layer: TileMapLayer = $BoundaryLayer
@onready var spawn_p1: Marker2D = $SpawnP1
@onready var spawn_p2: Marker2D = $SpawnP2
@onready var ambient_particles: CPUParticles2D = $AmbientParticles
@onready var anim_decor_container: Node2D = $AnimatedDecor

var _geometry_root: Node2D
## Visible damage zones (lava, sand pit) in world coordinates; read by the VS AI bot to avoid them.
var hazard_rects: Array[Rect2] = []
var _environmental_swing_id: int = ENVIRONMENTAL_SWING_START
var _wind_elapsed := 0.0


func _ready() -> void:
	process_physics_priority = 20
	setup_arena(arena_id)


func setup_arena(aid: String) -> void:
	arena_id = aid
	if GameManager != null:
		arena_data = GameManager.get_arena(aid)

	var arena_dir := ARENA_ASSET_ROOT.path_join(str(ARENA_DIRS.get(aid, ARENA_DIRS["marketplace"])))
	var layout := _load_layout(arena_dir.path_join("layout.json"))
	var background_candidates := ["background_full.png", "background_screen.png"]
	if aid == "palace":
		background_candidates.append("background.png")
	var background_path := ""
	for filename in background_candidates:
		var candidate_path := arena_dir.path_join(filename)
		if ResourceLoader.exists(candidate_path):
			background_path = candidate_path
			break
	if background_path.is_empty():
		push_error("Missing arena background for: " + aid)
	else:
		_apply_background(background_path, aid, background_path.ends_with("background_full.png"))
	var platform_rects := _platform_rects_for_arena(aid, layout)
	hazard_rects.clear()
	_clear_legacy_tilemaps()
	# Grid owns static arena cells and derives both TileMapLayers and exact physics geometry from them.
	Grid.build_arena_data(layout, platform_rects, aid, [ground_layer, env_layer, boundary_layer, decor_layer])
	_build_world_geometry(aid, arena_dir, layout)
	_configure_spawns(layout)
	_setup_ambient_fx(aid)
	_wind_elapsed = 0.0


func _load_layout(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_error("Missing arena layout: " + path)
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if parsed is Dictionary:
		return parsed
	push_error("Invalid arena layout: " + path)
	return {}


func _apply_background(path: String, aid: String, is_full_background: bool = false) -> void:
	var background := load(path) as Texture2D
	if background != null:
		sky_sprite.texture = background
		sky_sprite.centered = false
		sky_sprite.position = Vector2.ZERO
		sky_sprite.scale = Vector2.ONE
		sky_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		sky_sprite.material = null
		if aid != "palace" and not is_full_background:
			var material := ShaderMaterial.new()
			material.shader = ARENA_ART_BAND_FILL_SHADER
			material.set_shader_parameter("focus", Vector2(0.68, 0.69) if aid == "desert" else Vector2(0.5, 0.69))
			sky_sprite.material = material
	far_sprite.visible = false
	mid_sprite.visible = false


func _clear_legacy_tilemaps() -> void:
	# Keep the old nodes for Grid and scene compatibility, but remove their duplicate floor/decor art and collision.
	for layer in [ground_layer, env_layer, boundary_layer, decor_layer]:
		if layer != null:
			layer.clear()
			layer.collision_enabled = false
			layer.visible = false
	if _geometry_root != null and is_instance_valid(_geometry_root):
		_geometry_root.queue_free()
	_geometry_root = Node2D.new()
	_geometry_root.name = "ArenaGeometry"
	_geometry_root.z_index = 3
	add_child(_geometry_root)


func _build_world_geometry(aid: String, arena_dir: String, layout: Dictionary) -> void:
	var floor_texture := load(arena_dir.path_join("floor.png")) as Texture2D
	var platform_texture := load(arena_dir.path_join("platform.png")) as Texture2D
	var floor_index := 0
	var platform_index := 0
	for surface in Grid.geometry_surfaces:
		var rect: Rect2 = surface["rect"]
		match str(surface["kind"]):
			"ground":
				_create_floor("Floor_%02d" % floor_index, rect, floor_texture)
				floor_index += 1
			"platform":
				_create_platform("Platform_%02d" % platform_index, rect, platform_texture)
				platform_index += 1

	if aid == "marketplace" and layout.has("crate"):
		_create_crate(_rect_from_values(layout["crate"]), load(arena_dir.path_join("crate.png")) as Texture2D)
	elif aid == "cave":
		var lava_values: Array = layout.get("hazards", [])[0].get("rect", [510, 620, 260, 100])
		var lava_rect := _rect_from_values(lava_values)
		lava_rect.position.y = 610.0
		lava_rect.size.y = 110.0
		_create_hazard("LavaHazard", lava_rect, 16.0, "LAVA!", load(arena_dir.path_join("lava.png")) as Texture2D)
	elif aid == "desert":
		var moving: Dictionary = layout.get("moving_platform", {})
		var moving_rect := _rect_from_values(moving.get("rect", [520, 480, 240, 24]))
		_create_moving_platform(moving_rect, platform_texture, float(moving.get("travel_x", 100.0)), float(moving.get("duration_seconds", 2.5)))
		# The fall zone sits just below the floor edges and returns a living fighter to their safe start.
		_create_hazard("DesertFallZone", Rect2(480, 625, 320, 95), 12.0, "SAND PIT", null)


func _platform_rects_for_arena(aid: String, layout: Dictionary) -> Array[Rect2]:
	var rects: Array[Rect2] = []
	var source: Array = layout.get("platform_rects", [])
	match aid:
		"marketplace":
			for value in source:
				var rect := _rect_from_values(value)
				rect.position.y = 500.0 # Low, forgiving jumps while retaining the provided spacing.
				rects.append(rect)
		"palace":
			rects = [
				Rect2(90, 510, 300, 24),
				Rect2(490, 435, 300, 24),
				Rect2(890, 480, 300, 24),
			]
		"cave":
			rects = [
				Rect2(155, 500, 240, 24),
				Rect2(360, 535, 200, 24),
				Rect2(520, 475, 240, 24),
				Rect2(720, 535, 200, 24),
				Rect2(885, 500, 240, 24),
			]
		"desert":
			rects = [
				Rect2(100, 490, 240, 24),
				Rect2(420, 530, 170, 24),
				Rect2(690, 530, 170, 24),
				Rect2(940, 490, 240, 24),
			]
	return rects


func _create_floor(node_name: String, rect: Rect2, texture: Texture2D) -> void:
	var body := StaticBody2D.new()
	body.name = node_name
	body.position = rect.position + rect.size * 0.5
	body.collision_layer = 1
	body.collision_mask = 0
	body.z_index = 4
	var shape := RectangleShape2D.new()
	shape.size = rect.size
	var collision := CollisionShape2D.new()
	collision.shape = shape
	body.add_child(collision)
	if texture != null:
		var source_width := texture.get_width()
		var source_x := clampi(roundi(rect.position.x), 0, maxi(0, source_width - roundi(rect.size.x)))
		var atlas := AtlasTexture.new()
		atlas.atlas = texture
		atlas.region = Rect2(source_x, 0, rect.size.x, rect.size.y)
		var visual := Sprite2D.new()
		visual.texture = atlas
		visual.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		body.add_child(visual)
	_geometry_root.add_child(body)


func _create_platform(node_name: String, rect: Rect2, texture: Texture2D) -> void:
	_create_platform_body(node_name, rect, texture, false)


func _create_platform_body(node_name: String, rect: Rect2, texture: Texture2D, moving: bool) -> PhysicsBody2D:
	var body: PhysicsBody2D = AnimatableBody2D.new() if moving else StaticBody2D.new()
	body.name = node_name
	body.position = rect.position + rect.size * 0.5
	body.collision_layer = 1
	body.collision_mask = 0
	body.z_index = 5
	if moving:
		(body as AnimatableBody2D).sync_to_physics = true
	var shape := RectangleShape2D.new()
	shape.size = rect.size
	var collision := CollisionShape2D.new()
	collision.shape = shape
	collision.one_way_collision = true
	collision.one_way_collision_margin = 8.0
	body.add_child(collision)
	if texture != null:
		var visual := Sprite2D.new()
		visual.texture = texture
		visual.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		visual.scale = Vector2(rect.size.x / texture.get_width(), rect.size.y / texture.get_height())
		body.add_child(visual)
	_geometry_root.add_child(body)
	return body


func _create_moving_platform(rect: Rect2, texture: Texture2D, travel_x: float, duration: float) -> void:
	var platform := _create_platform_body("MovingPlatform", rect, texture, true) as AnimatableBody2D
	var start_position := platform.position
	var tween := create_tween().set_loops()
	tween.tween_property(platform, "position:x", start_position.x + travel_x, duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(platform, "position:x", start_position.x, duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func _create_crate(rect: Rect2, texture: Texture2D) -> void:
	var body := StaticBody2D.new()
	body.name = "MarketplaceCrate"
	body.position = rect.position + rect.size * 0.5
	body.collision_layer = 1
	body.collision_mask = 0
	body.z_index = 5
	var shape := RectangleShape2D.new()
	shape.size = rect.size
	var collision := CollisionShape2D.new()
	collision.shape = shape
	body.add_child(collision)
	if texture != null:
		var visual := Sprite2D.new()
		visual.texture = texture
		visual.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		visual.scale = rect.size / Vector2(texture.get_width(), texture.get_height())
		body.add_child(visual)
	_geometry_root.add_child(body)


func _create_hazard(node_name: String, rect: Rect2, damage: float, hit_label: String, visual_texture: Texture2D) -> void:
	hazard_rects.append(rect)
	var area := Area2D.new()
	area.name = node_name
	area.position = rect.position + rect.size * 0.5
	area.collision_layer = 0
	area.collision_mask = 2 # Fighter CharacterBody2D layer.
	area.monitoring = true
	area.monitorable = false
	area.z_index = 4
	_geometry_root.add_child(area)
	var shape := RectangleShape2D.new()
	shape.size = rect.size
	var collision := CollisionShape2D.new()
	collision.shape = shape
	area.add_child(collision)
	if visual_texture != null:
		var visual := Sprite2D.new()
		visual.texture = visual_texture
		visual.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		visual.position.y = 5.0
		area.add_child(visual)
		if not DisplayServer.get_name() == "headless":
			var pulse := create_tween().set_loops()
			pulse.tween_property(visual, "modulate", Color(1.0, 0.73, 0.45, 0.92), 0.7).set_trans(Tween.TRANS_SINE)
			pulse.tween_property(visual, "modulate", Color.WHITE, 0.7).set_trans(Tween.TRANS_SINE)
	area.body_entered.connect(func(body: Node2D): _on_hazard_body_entered(body, damage, hit_label))


func _on_hazard_body_entered(body: Node2D, damage: float, hit_label: String) -> void:
	if not (body is Fighter):
		return
	var fighter := body as Fighter
	var previous_opponent: Fighter = fighter.opponent
	fighter.opponent = null # Route damage through Fighter.receive_hit without crediting the other player.
	_environmental_swing_id -= 1
	fighter.receive_hit(damage, Vector2(0.0, -360.0), _environmental_swing_id, false, hit_label)
	fighter.opponent = previous_opponent
	if fighter.health > 0.0:
		var safe_spawn := spawn_p1.global_position if fighter.player_id == 1 else spawn_p2.global_position
		fighter.global_position = safe_spawn
		fighter.velocity = Vector2.ZERO


func _configure_spawns(layout: Dictionary) -> void:
	var spawns: Array = layout.get("spawn_points", [[180, 600], [1100, 600]])
	if spawns.size() >= 2:
		spawn_p1.position = Vector2(float(spawns[0][0]), float(spawns[0][1]))
		spawn_p2.position = Vector2(float(spawns[1][0]), float(spawns[1][1]))
	# Spawn cells are derived from the same points in Grid.build_arena_data().


func _rect_from_values(values: Array) -> Rect2:
	return Rect2(float(values[0]), float(values[1]), float(values[2]), float(values[3]))


func _physics_process(delta: float) -> void:
	if arena_id != "desert":
		return
	_wind_elapsed += delta
	var cycle_phase := fmod(_wind_elapsed, 6.0)
	var active := cycle_phase >= 1.5 and cycle_phase < 3.5
	var direction := 1.0 if int(floor(_wind_elapsed / 6.0)) % 2 == 0 else -1.0
	if ambient_particles != null:
		ambient_particles.emitting = active and DisplayServer.get_name() != "headless"
		ambient_particles.gravity = Vector2(170.0 * direction, 14.0)
	for fighter_node in get_tree().get_nodes_in_group("arena_fighters"):
		if fighter_node is Fighter:
			(fighter_node as Fighter).environmental_wind_x = direction * 42.0 if active else 0.0


func _exit_tree() -> void:
	for fighter_node in get_tree().get_nodes_in_group("arena_fighters"):
		if fighter_node is Fighter:
			(fighter_node as Fighter).environmental_wind_x = 0.0


func _setup_ambient_fx(aid: String) -> void:
	if ambient_particles != null:
		match aid:
			"marketplace":
				ambient_particles.color = Color(1.0, 0.85, 0.45, 0.55)
				ambient_particles.gravity = Vector2(18, -12)
				ambient_particles.amount = 22
				ambient_particles.emitting = DisplayServer.get_name() != "headless"
			"palace":
				ambient_particles.color = Color(0.45, 0.97, 0.92, 0.45)
				ambient_particles.gravity = Vector2(0, -16)
				ambient_particles.amount = 20
				ambient_particles.emitting = DisplayServer.get_name() != "headless"
			"cave":
				ambient_particles.color = Color(0.95, 0.46, 0.18, 0.55)
				ambient_particles.gravity = Vector2(0, -28)
				ambient_particles.amount = 34
				ambient_particles.emitting = DisplayServer.get_name() != "headless"
			"desert":
				ambient_particles.color = Color(0.86, 0.78, 0.60, 0.48)
				ambient_particles.gravity = Vector2(170, 14)
				ambient_particles.amount = 42
				ambient_particles.emitting = false

	if anim_decor_container == null:
		return
	for child in anim_decor_container.get_children():
		child.queue_free()
	if DisplayServer.get_name() == "headless":
		return
	match aid:
		"marketplace":
			for x in [220.0, 640.0, 1060.0]:
				var flag := Polygon2D.new()
				flag.polygon = PackedVector2Array([Vector2(0, 0), Vector2(34, 8), Vector2(0, 18)])
				flag.color = Color("#D9434E") if int(x) % 2 == 0 else Color("#F2B63D")
				flag.position = Vector2(x, 150.0)
				anim_decor_container.add_child(flag)
				var tween := create_tween().set_loops()
				tween.tween_property(flag, "scale:y", 0.78, 0.8).set_trans(Tween.TRANS_SINE)
				tween.tween_property(flag, "scale:y", 1.15, 0.8).set_trans(Tween.TRANS_SINE)
		"palace":
			for x in [180.0, 1100.0]:
				var curtain := Polygon2D.new()
				curtain.polygon = PackedVector2Array([Vector2(-24, 0), Vector2(24, 0), Vector2(30, 260), Vector2(-30, 260)])
				curtain.color = Color(0.48, 0.17, 0.75, 0.52)
				curtain.position = Vector2(x, 60.0)
				anim_decor_container.add_child(curtain)
				var tween := create_tween().set_loops()
				tween.tween_property(curtain, "skew", 0.05, 1.4).set_trans(Tween.TRANS_SINE)
				tween.tween_property(curtain, "skew", -0.05, 1.4).set_trans(Tween.TRANS_SINE)
		"cave":
			for x in [190.0, 390.0, 890.0, 1090.0]:
				var glow := Polygon2D.new()
				glow.polygon = PackedVector2Array([Vector2(0, -18), Vector2(14, 0), Vector2(0, 18), Vector2(-14, 0)])
				glow.color = Color(0.45, 0.97, 0.92, 0.40)
				glow.position = Vector2(x, 380.0)
				anim_decor_container.add_child(glow)
				var tween := create_tween().set_loops()
				tween.tween_property(glow, "modulate:a", 0.9, 1.0)
				tween.tween_property(glow, "modulate:a", 0.25, 1.0)

