extends SceneTree
## Builds the shared 32x32 TileSet (with collision shapes & custom data layers)
## and the Arabian Fantasy UI Theme (with Arabic/Latin Cairo font).

func _init() -> void:
	_build_tileset()
	if "--tileset-only" in OS.get_cmdline_user_args():
		print("Agrabah TileSet built successfully.")
		quit(0)
		return
	_build_theme()
	print("Agrabah TileSet and Theme built successfully.")
	quit(0)


func _build_tileset() -> void:
	var tex: Texture2D = load("res://assets/tilesets/agrabah_tileset.png")
	if tex == null:
		push_error("Failed to load agrabah_tileset.png")
		quit(1)
		return

	var ts := TileSet.new()
	ts.tile_size = Vector2i(32, 32)
	ts.add_terrain_set()
	ts.set_terrain_set_mode(0, TileSet.TERRAIN_MODE_MATCH_CORNERS_AND_SIDES)

	# Physics Layer 0 for solid ground & arena boundaries
	ts.add_physics_layer(0)
	ts.set_physics_layer_collision_layer(0, 1)
	ts.set_physics_layer_collision_mask(0, 1)

	# Custom Data Layers: walkable (bool), tile_kind (String), surface (String)
	ts.add_custom_data_layer(0)
	ts.set_custom_data_layer_name(0, "walkable")
	ts.set_custom_data_layer_type(0, TYPE_BOOL)

	ts.add_custom_data_layer(1)
	ts.set_custom_data_layer_name(1, "tile_kind")
	ts.set_custom_data_layer_type(1, TYPE_STRING)

	ts.add_custom_data_layer(2)
	ts.set_custom_data_layer_name(2, "surface")
	ts.set_custom_data_layer_type(2, TYPE_STRING)

	var atlas := TileSetAtlasSource.new()
	atlas.texture = tex
	atlas.texture_region_size = Vector2i(32, 32)
	ts.add_source(atlas, 0)

	var full_box := PackedVector2Array([
		Vector2(-16, -16), Vector2(16, -16),
		Vector2(16, 16), Vector2(-16, 16)
	])

	var surface_names := ["sand", "marble", "basalt", "moon_sand"]
	for terrain_id in range(surface_names.size()):
		ts.add_terrain(0)
		ts.set_terrain_name(0, terrain_id, surface_names[terrain_id])

	for y in range(6):
		for x in range(8):
			var coords := Vector2i(x, y)
			atlas.create_tile(coords)
			var td: TileData = atlas.get_tile_data(coords, 0)
			if y < 4:
				var surf: String = surface_names[y]
				td.set_terrain_set(0)
				td.set_terrain(y)
				if x < 6:
					# Solid arena ground / rug floor tiles
					td.set_custom_data("walkable", false)
					td.set_custom_data("tile_kind", "ground")
					td.set_custom_data("surface", surf)
					td.add_collision_polygon(0)
					td.set_collision_polygon_points(0, 0, full_box)
				else:
					# Solid arena boundary walls / pillars
					td.set_custom_data("walkable", false)
					td.set_custom_data("tile_kind", "boundary")
					td.set_custom_data("surface", surf)
					td.add_collision_polygon(0)
					td.set_collision_polygon_points(0, 0, full_box)
			elif y == 4:
				if x == 7:
					# Boundary rune wall (collision enabled)
					td.set_custom_data("walkable", false)
					td.set_custom_data("tile_kind", "boundary")
					td.set_custom_data("surface", "magic")
					td.add_collision_polygon(0)
					td.set_collision_polygon_points(0, 0, full_box)
				else:
					# Non-solid decorative props
					td.set_custom_data("walkable", true)
					td.set_custom_data("tile_kind", "decor")
					td.set_custom_data("surface", "decor")
			else:
				# Row 5: Spawn marker pads (non-solid)
				td.set_custom_data("walkable", true)
				td.set_custom_data("tile_kind", "spawn")
				td.set_custom_data("surface", "marker")

	DirAccess.make_dir_recursive_absolute("res://assets/tilesets")
	var err := ResourceSaver.save(ts, "res://resources/tilesets/agrabah_tileset.tres")
	if err != OK:
		push_error("Failed to save agrabah_tileset.tres: %d" % err)


func _build_theme() -> void:
	var theme := Theme.new()
	var font: Font = load("res://assets/fonts/Cairo-Regular.ttf")
	if font != null:
		theme.default_font = font
	theme.default_font_size = 18

	var panel_sb := _make_box(Color("#0E162B", 0.94), Color("#F2B63D"), 2, 12, 8)
	var card_sb := _make_box(Color("#0B1021", 0.95), Color("#25B5A6"), 2, 10, 8)
	var btn_normal := _make_box(Color("#1A274A"), Color("#F2B63D"), 2, 10, 6)
	var btn_hover := _make_box(Color("#2D1E4F"), Color("#72F7EA"), 2, 10, 6)
	var btn_pressed := _make_box(Color("#136F6B"), Color("#FFF099"), 2, 10, 6)
	var btn_disabled := _make_box(Color("#151C2E"), Color("#4B556E"), 2, 10, 6)
	var btn_focus := _make_box(Color(0, 0, 0, 0), Color("#72F7EA"), 2, 10, 6)
	btn_focus.expand_margin_left = 3
	btn_focus.expand_margin_right = 3
	btn_focus.expand_margin_top = 3
	btn_focus.expand_margin_bottom = 3

	theme.set_stylebox("panel", "PanelContainer", panel_sb)
	theme.set_stylebox("panel", "PopupPanel", card_sb)

	theme.set_stylebox("normal", "Button", btn_normal)
	theme.set_stylebox("hover", "Button", btn_hover)
	theme.set_stylebox("pressed", "Button", btn_pressed)
	theme.set_stylebox("disabled", "Button", btn_disabled)
	theme.set_stylebox("focus", "Button", btn_focus)

	theme.set_color("font_color", "Button", Color("#FFFDF5"))
	theme.set_color("font_hover_color", "Button", Color("#FFF099"))
	theme.set_color("font_pressed_color", "Button", Color("#FFF099"))
	theme.set_color("font_focus_color", "Button", Color("#72F7EA"))
	theme.set_color("font_disabled_color", "Button", Color("#7C8BA6"))
	theme.set_font_size("font_size", "Button", 18)

	theme.set_color("font_color", "Label", Color("#F4D89B"))
	theme.set_font_size("font_size", "Label", 17)

	var line_edit_sb := _make_box(Color("#090E1C"), Color("#25B5A6"), 2, 8, 6)
	var line_edit_focus := _make_box(Color("#0D1429"), Color("#F2B63D"), 2, 8, 6)
	theme.set_stylebox("normal", "LineEdit", line_edit_sb)
	theme.set_stylebox("focus", "LineEdit", line_edit_focus)
	theme.set_color("font_color", "LineEdit", Color("#FFFDF5"))
	theme.set_color("font_placeholder_color", "LineEdit", Color("#8795B5"))
	theme.set_font_size("font_size", "LineEdit", 17)

	var slider_bg := _make_box(Color("#0B1021"), Color("#F2B63D"), 1, 4, 4)
	slider_bg.content_margin_top = 4
	slider_bg.content_margin_bottom = 4
	var slider_fill := _make_box(Color("#25B5A6"), Color("#72F7EA"), 1, 4, 4)
	theme.set_stylebox("slider", "HSlider", slider_bg)
	theme.set_stylebox("grabber_area", "HSlider", slider_fill)
	theme.set_stylebox("grabber_area_highlight", "HSlider", slider_fill)

	theme.set_color("font_color", "CheckButton", Color("#FFFDF5"))
	theme.set_color("font_hover_color", "CheckButton", Color("#FFF099"))
	theme.set_color("font_focus_color", "CheckButton", Color("#72F7EA"))
	theme.set_stylebox("focus", "CheckButton", btn_focus)

	var pb_bg := _make_box(Color("#0A0F1F"), Color("#F2B63D"), 2, 2, 4)
	var pb_fill := _make_box(Color("#25B5A6"), Color("#72F7EA"), 1, 2, 3)
	theme.set_stylebox("background", "ProgressBar", pb_bg)
	theme.set_stylebox("fill", "ProgressBar", pb_fill)

	DirAccess.make_dir_recursive_absolute("res://resources/themes")
	var err := ResourceSaver.save(theme, "res://resources/themes/agrabah_theme.tres")
	if err != OK:
		push_error("Failed to save agrabah_theme.tres: %d" % err)


func _make_box(bg: Color, border: Color, border_w: int, pad: int, radius: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	sb.set_content_margin_all(pad)
	return sb
