extends Node
## Reusable 2D grid and tilemap utilities supporting arena construction,
## bounds validation, and spawn-point alignment while fighter movement remains smooth.

signal grid_initialized(bounds: Rect2i)
signal cell_changed(cell: Vector2i)

var tile_size: int = Constants.TILE_SIZE
var bounds: Rect2i = Rect2i(0, 0, 40, 23)
var cells: Dictionary = {} # Vector2i -> { "walkable": bool, "tile_kind": String, "surface": String }
var geometry_surfaces: Array[Dictionary] = [] # Canonical static collider rectangles, in world pixels.
var spawn_cells: Dictionary = {1: Vector2i(10, 17), 2: Vector2i(29, 17)}
var ground_row: int = 18
var arena_surface_names: PackedStringArray = ["sand", "marble", "basalt", "moon_sand"]


func reset() -> void:
	tile_size = Constants.TILE_SIZE
	bounds = Rect2i(0, 0, 40, 23)
	cells.clear()
	geometry_surfaces.clear()
	spawn_cells = {1: Vector2i(10, 17), 2: Vector2i(29, 17)}
	ground_row = 18


func build_arena_data(layout: Dictionary, static_platforms: Array[Rect2], arena_id: String, layers: Array[TileMapLayer]) -> void:
	## The pixel-aligned physics rectangles stay authoritative for collision; cells and TileMapLayers
	## are derived semantic data, preserving continuous CharacterBody2D movement and exact legacy geometry.
	reset()
	var viewport: Array = layout.get("viewport", [1280, 720])
	bounds = Rect2i(0, 0, ceili(float(viewport[0]) / tile_size), ceili(float(viewport[1]) / tile_size))
	var tile_row := 0
	if GameManager != null:
		var arena: ArenaData = GameManager.get_arena(arena_id)
		if arena != null:
			tile_row = clampi(arena.tile_row, 0, arena_surface_names.size() - 1)
	var surface_name := arena_surface_names[tile_row]
	var floors: Array = layout.get("floor_rects", [])
	for values in floors:
		var rect := _rect_from_values(values)
		geometry_surfaces.append({"kind": "ground", "rect": rect, "surface": surface_name})
		_stamp_rect(rect, "ground", surface_name)
		ground_row = ceili(rect.position.y / tile_size)
	for rect in static_platforms:
		geometry_surfaces.append({"kind": "platform", "rect": rect, "surface": surface_name})
		_stamp_rect(rect, "platform", surface_name)
	for pair in [["boundary", Rect2(0, 0, 64, 720)], ["boundary", Rect2(1216, 0, 64, 720)]]:
		geometry_surfaces.append({"kind": pair[0], "rect": pair[1], "surface": surface_name})
		_stamp_rect(pair[1], pair[0], surface_name)
	var spawn_points: Array = layout.get("spawn_points", [[180, 600], [1100, 600]])
	for i in range(mini(spawn_points.size(), 2)):
		var point: Array = spawn_points[i]
		var player_id := i + 1
		var spawn_cell := world_to_grid(Vector2(float(point[0]), float(point[1])))
		register_spawn_cell(player_id, spawn_cell)
	_populate_layers(layers, tile_row)
	grid_initialized.emit(bounds)


func _stamp_rect(rect: Rect2, kind: String, surface: String) -> void:
	var first := world_to_grid(rect.position)
	var last := world_to_grid(rect.end - Vector2(0.001, 0.001))
	for y in range(first.y, last.y + 1):
		for x in range(first.x, last.x + 1):
			var cell := Vector2i(x, y)
			var old: Dictionary = cells.get(cell, {"walkable": true, "tile_kind": "air", "surface": "none"})
			old["walkable"] = false
			old["tile_kind"] = kind
			old["surface"] = surface
			cells[cell] = old


func _populate_layers(layers: Array[TileMapLayer], tile_row: int) -> void:
	for layer in layers:
		if layer != null:
			layer.clear()
			# Existing geometry uses non-grid-aligned, one-way 24 px platforms and 600 px floors.
			# Exact floor/platform collision bodies are created from geometry_surfaces; boundaries align to tiles.
			layer.collision_enabled = false
			layer.visible = false # Illustrated arena art remains the visual layer; TileMaps are semantic/physics data.
	for cell_variant in cells:
		var cell: Vector2i = cell_variant
		var info: Dictionary = cells[cell]
		var kind := str(info["tile_kind"])
		var layer_index := -1
		var atlas_x := 0
		match kind:
			"ground":
				layer_index = 0
				atlas_x = posmod(cell.x + cell.y, 6)
			"platform":
				layer_index = 1
				atlas_x = posmod(cell.x, 6)
			"boundary":
				layer_index = 2
				atlas_x = 6 + posmod(cell.y, 2)
		if layer_index >= 0 and layer_index < layers.size() and layers[layer_index] != null:
			layers[layer_index].set_cell(cell, 0, Vector2i(atlas_x, tile_row))
	if layers.size() > 2 and layers[2] != null:
		# Boundary cells are exactly 32 px aligned, so their authored TileSet polygons are the live colliders.
		layers[2].collision_enabled = true
	if layers.size() > 3 and layers[3] != null:
		for spawn_cell in spawn_cells.values():
			layers[3].set_cell(spawn_cell, 0, Vector2i(0, 5))


func _rect_from_values(values: Array) -> Rect2:
	return Rect2(float(values[0]), float(values[1]), float(values[2]), float(values[3]))


func world_to_grid(world_pos: Vector2) -> Vector2i:
	return Vector2i((world_pos / float(tile_size)).floor())


func grid_to_world(cell: Vector2i) -> Vector2:
	return (Vector2(cell) + Vector2(0.5, 0.5)) * float(tile_size)


func grid_to_world_top_left(cell: Vector2i) -> Vector2:
	return Vector2(cell) * float(tile_size)


func is_in_bounds(cell: Vector2i) -> bool:
	return bounds.has_point(cell)


func is_cell_solid(cell: Vector2i) -> bool:
	if not is_in_bounds(cell):
		return true
	var info: Dictionary = cells.get(cell, {})
	return not bool(info.get("walkable", true))


func set_cell_metadata(cell: Vector2i, walkable: bool, tile_kind: String, surface: String = "stone") -> void:
	cells[cell] = {
		"walkable": walkable,
		"tile_kind": tile_kind,
		"surface": surface,
	}
	cell_changed.emit(cell)


func align_spawn_point(cell: Vector2i, feet_offset_y: float = 0.0) -> Vector2:
	# Align horizontally to cell center and vertically to top of ground row (or cell bottom)
	var x := (float(cell.x) + 0.5) * float(tile_size)
	var y := float(ground_row) * float(tile_size) + feet_offset_y
	return Vector2(x, y)


func register_spawn_cell(player_id: int, cell: Vector2i) -> void:
	spawn_cells[player_id] = cell


func get_ground_world_y() -> float:
	return float(ground_row) * float(tile_size)


func get_arena_playable_rect() -> Rect2:
	var left := float(bounds.position.x + 2) * float(tile_size)
	var right := float(bounds.position.x + bounds.size.x - 2) * float(tile_size)
	var top := float(bounds.position.y) * float(tile_size)
	var bottom := get_ground_world_y()
	return Rect2(left, top, maxf(64.0, right - left), maxf(64.0, bottom - top))
