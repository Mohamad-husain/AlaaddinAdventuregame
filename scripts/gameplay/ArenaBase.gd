class_name ArenaBase
extends Node2D
## Reusable fighting arena base with TileMapLayer ground/environment/decorations/boundaries,
## Grid.gd alignment, parallax layers, and animated ambient effects.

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


func _ready() -> void:
	setup_arena(arena_id)


func setup_arena(aid: String) -> void:
	arena_id = aid
	if GameManager != null:
		arena_data = GameManager.get_arena(aid)

	_apply_parallax_textures(aid)
	_populate_tilemap_layers(aid)
	Grid.register_arena_layers([ground_layer, env_layer, decor_layer, boundary_layer], Rect2i(0, 0, 40, 23))
	Grid.register_spawn_cell(1, Vector2i(10, 18))
	Grid.register_spawn_cell(2, Vector2i(29, 18))

	if spawn_p1 != null:
		spawn_p1.position = Grid.align_spawn_point(Vector2i(10, 18))
	if spawn_p2 != null:
		spawn_p2.position = Grid.align_spawn_point(Vector2i(29, 18))

	_setup_ambient_fx(aid)


func _apply_parallax_textures(aid: String) -> void:
	var sky_path := "res://assets/arenas/%s_sky.png" % aid
	var far_path := "res://assets/arenas/%s_far.png" % aid
	var mid_path := "res://assets/arenas/%s_mid.png" % aid
	if sky_sprite != null and ResourceLoader.exists(sky_path):
		sky_sprite.texture = load(sky_path)
		sky_sprite.scale = Vector2(2.0, 2.0)
	if far_sprite != null and ResourceLoader.exists(far_path):
		far_sprite.texture = load(far_path)
		far_sprite.scale = Vector2(2.0, 2.0)
	if mid_sprite != null and ResourceLoader.exists(mid_path):
		mid_sprite.texture = load(mid_path)
		mid_sprite.scale = Vector2(2.0, 2.0)


func _populate_tilemap_layers(aid: String) -> void:
	var row := 0
	match aid:
		"marketplace":
			row = 0
		"palace":
			row = 1
		"cave":
			row = 2
		"desert":
			row = 3

	for l in [ground_layer, env_layer, decor_layer, boundary_layer]:
		if l != null:
			l.clear()

	# Ground row 18..22 across columns 0..39
	for x in range(40):
		var col := x % 4
		if x >= 14 and x <= 25:
			col = 4 + (x % 2) # Center rug / crystal / oasis inlay
		if ground_layer != null:
			ground_layer.set_cell(Vector2i(x, 18), 0, Vector2i(col, row))
			for sub_y in range(19, 23):
				ground_layer.set_cell(Vector2i(x, sub_y), 0, Vector2i(x % 4, row))

	# Arena Left & Right Collision Boundaries (x=1 and x=38)
	if boundary_layer != null:
		for y in range(2, 18):
			boundary_layer.set_cell(Vector2i(1, y), 0, Vector2i(6 + (y % 2), row))
			boundary_layer.set_cell(Vector2i(38, y), 0, Vector2i(6 + (y % 2), row))
			if aid == "cave":
				boundary_layer.set_cell(Vector2i(1, y), 0, Vector2i(7, 4))
				boundary_layer.set_cell(Vector2i(38, y), 0, Vector2i(7, 4))

	# Environment & Decorations per Arena Theme (placed high or in background so fighters stay readable)
	if decor_layer != null:
		match aid:
			"marketplace":
				for ax in [4, 5, 6, 17, 18, 19, 32, 33, 34]:
					decor_layer.set_cell(Vector2i(ax, 10), 0, Vector2i(0, 4)) # Awnings
				for lx in [8, 14, 25, 31]:
					decor_layer.set_cell(Vector2i(lx, 6), 0, Vector2i(1, 4)) # Hanging lanterns
			"palace":
				for px in [5, 13, 26, 34]:
					decor_layer.set_cell(Vector2i(px, 5), 0, Vector2i(2, 4)) # Royal banners
					decor_layer.set_cell(Vector2i(px, 17), 0, Vector2i(6, 4)) # Arch base
			"cave":
				for cx in [4, 8, 31, 35]:
					decor_layer.set_cell(Vector2i(cx, 17), 0, Vector2i(3, 4)) # Glowing crystals
				for gx in [5, 6, 33, 34]:
					decor_layer.set_cell(Vector2i(gx, 17), 0, Vector2i(4, 4)) # Golden treasure piles
			"desert":
				for dx in [4, 9, 30, 35]:
					decor_layer.set_cell(Vector2i(dx, 17), 0, Vector2i(5, 4)) # Desert shrubs/rocks

	# Spawn markers on EnvironmentLayer
	if env_layer != null:
		env_layer.set_cell(Vector2i(10, 18), 0, Vector2i(0, 5))
		env_layer.set_cell(Vector2i(29, 18), 0, Vector2i(1, 5))


func _setup_ambient_fx(aid: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	if ambient_particles != null:
		match aid:
			"marketplace":
				ambient_particles.color = Color(1.0, 0.85, 0.45, 0.55)
				ambient_particles.gravity = Vector2(18, -12)
				ambient_particles.amount = 22
			"palace":
				ambient_particles.color = Color(0.45, 0.97, 0.92, 0.45)
				ambient_particles.gravity = Vector2(0, -16)
				ambient_particles.amount = 20
			"cave":
				ambient_particles.color = Color(0.75, 0.45, 1.0, 0.65)
				ambient_particles.gravity = Vector2(0, -24)
				ambient_particles.amount = 34
			"desert":
				ambient_particles.color = Color(0.86, 0.78, 0.60, 0.45)
				ambient_particles.gravity = Vector2(160, 12)
				ambient_particles.amount = 42
		ambient_particles.emitting = true

	# Add animated swaying flags / lanterns / crystals / drifting clouds
	if anim_decor_container != null:
		for c in anim_decor_container.get_children():
			c.queue_free()
		if aid == "marketplace":
			for fx in [220.0, 640.0, 1060.0]:
				var flag := Polygon2D.new()
				flag.polygon = PackedVector2Array([Vector2(0, 0), Vector2(34, 8), Vector2(0, 18)])
				flag.color = Color("#D9434E") if int(fx) % 2 == 0 else Color("#F2B63D")
				flag.position = Vector2(fx, 150.0)
				anim_decor_container.add_child(flag)
				var tw := create_tween().set_loops()
				tw.tween_property(flag, "scale:y", 0.78, 0.8).set_trans(Tween.TRANS_SINE)
				tw.tween_property(flag, "scale:y", 1.15, 0.8).set_trans(Tween.TRANS_SINE)
		elif aid == "palace":
			for cx in [180.0, 1100.0]:
				var curtain := Polygon2D.new()
				curtain.polygon = PackedVector2Array([Vector2(-24, 0), Vector2(24, 0), Vector2(30, 260), Vector2(-30, 260)])
				curtain.color = Color(0.48, 0.17, 0.75, 0.52)
				curtain.position = Vector2(cx, 60.0)
				anim_decor_container.add_child(curtain)
				var tw := create_tween().set_loops()
				tw.tween_property(curtain, "skew", 0.05, 1.4).set_trans(Tween.TRANS_SINE)
				tw.tween_property(curtain, "skew", -0.05, 1.4).set_trans(Tween.TRANS_SINE)
		elif aid == "cave":
			for cx in [190.0, 390.0, 890.0, 1090.0]:
				var glow := Polygon2D.new()
				glow.polygon = PackedVector2Array([Vector2(0, -18), Vector2(14, 0), Vector2(0, 18), Vector2(-14, 0)])
				glow.color = Color(0.45, 0.97, 0.92, 0.40)
				glow.position = Vector2(cx, 380.0)
				anim_decor_container.add_child(glow)
				var tw := create_tween().set_loops()
				tw.tween_property(glow, "modulate:a", 0.9, 1.0)
				tw.tween_property(glow, "modulate:a", 0.25, 1.0)
		elif aid == "desert":
			for cy in [90.0, 145.0]:
				var cloud := Polygon2D.new()
				cloud.polygon = PackedVector2Array([Vector2(-70, 0), Vector2(70, 0), Vector2(95, 18), Vector2(-95, 18)])
				cloud.color = Color(0.45, 0.55, 0.78, 0.25)
				cloud.position = Vector2(200.0 if cy < 110.0 else 820.0, cy)
				anim_decor_container.add_child(cloud)
				var tw := create_tween().set_loops()
				tw.tween_property(cloud, "position:x", cloud.position.x + 120.0, 8.0)
				tw.tween_property(cloud, "position:x", cloud.position.x, 8.0)
