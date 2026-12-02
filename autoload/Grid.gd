extends Node
## Reusable 2D grid and tilemap utilities supporting arena construction,
## bounds validation, and spawn-point alignment while fighter movement remains smooth.

signal grid_initialized(bounds: Rect2i)
signal cell_changed(cell: Vector2i)

var tile_size: int = Constants.TILE_SIZE
var bounds: Rect2i = Rect2i(0, 0, 40, 23)
var cells: Dictionary = {} # Vector2i -> { "walkable": bool, "tile_kind": String, "surface": String }
var spawn_cells: Dictionary = {1: Vector2i(10, 17), 2: Vector2i(29, 17)}
var ground_row: int = 18


func reset() -> void:
	tile_size = Constants.TILE_SIZE
	bounds = Rect2i(0, 0, 40, 23)
	cells.clear()
	spawn_cells = {1: Vector2i(10, 17), 2: Vector2i(29, 17)}
	ground_row = 18


func register_arena_layers(layers: Array[TileMapLayer], explicit_bounds: Rect2i = Rect2i(0, 0, 40, 23)) -> void:
	reset()
	var computed := Rect2i()
	var has_any := false
	for layer in layers:
		if layer == null:
			continue
		var used := layer.get_used_rect()
		if used.size != Vector2i.ZERO:
			if not has_any:
				computed = used
				has_any = true
			else:
				computed = computed.merge(used)

	bounds = explicit_bounds if explicit_bounds.size != Vector2i.ZERO else computed
	if bounds.size == Vector2i.ZERO:
		bounds = Rect2i(0, 0, 40, 23)

	var detected_ground_row := 18
	var found_ground := false

	for y in range(bounds.position.y, bounds.position.y + bounds.size.y):
		for x in range(bounds.position.x, bounds.position.x + bounds.size.x):
			var c := Vector2i(x, y)
			var walkable := true
			var tile_kind := "air"
			var surface := "none"

			for layer in layers:
				if layer == null:
					continue
				var td := layer.get_cell_tile_data(c)
				if td == null:
					continue
				var layer_walkable := bool(td.get_custom_data("walkable"))
				var layer_kind := str(td.get_custom_data("tile_kind"))
				var layer_surface := str(td.get_custom_data("surface"))
				if not layer_walkable:
					walkable = false
				if not layer_kind.is_empty():
					tile_kind = layer_kind
				if not layer_surface.is_empty():
					surface = layer_surface
				if layer_kind == "ground" and not found_ground:
					detected_ground_row = y
					found_ground = true

			cells[c] = {
				"walkable": walkable,
				"tile_kind": tile_kind,
				"surface": surface,
			}

	ground_row = detected_ground_row
	grid_initialized.emit(bounds)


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
