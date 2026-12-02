extends Control
## Character Selection screen allowing independent P1 and P2 fighter selection and confirmation.

@onready var cards_grid: GridContainer = %CardsGrid
@onready var p1_preview_sprite: AnimatedSprite2D = %P1PreviewSprite
@onready var p1_name_lbl: Label = %P1NameLabel
@onready var p1_desc_lbl: Label = %P1DescLabel
@onready var p1_stats_lbl: Label = %P1StatsLabel
@onready var p1_status_lbl: Label = %P1StatusLabel
@onready var btn_p1_confirm: Button = %BtnP1Confirm

@onready var p2_preview_sprite: AnimatedSprite2D = %P2PreviewSprite
@onready var p2_name_lbl: Label = %P2NameLabel
@onready var p2_desc_lbl: Label = %P2DescLabel
@onready var p2_stats_lbl: Label = %P2StatsLabel
@onready var p2_status_lbl: Label = %P2StatusLabel
@onready var btn_p2_confirm: Button = %BtnP2Confirm

@onready var btn_continue: Button = %BtnContinue
@onready var btn_back: Button = %BtnBack

var _mgr := CharacterSelectionManager.new()
var _card_nodes: Array[Dictionary] = []


func _ready() -> void:
	AudioManager.play_bgm("bgm_menu")
	var chars := GameManager.get_all_characters()
	_mgr.initialize(chars)
	_build_cards(chars)

	btn_p1_confirm.pressed.connect(func():
		AudioManager.play_click()
		_mgr.toggle_confirm(1)
		_refresh_ui()
	)
	btn_p2_confirm.pressed.connect(func():
		AudioManager.play_click()
		_mgr.toggle_confirm(2)
		_refresh_ui()
	)
	btn_continue.pressed.connect(_on_continue_pressed)
	btn_back.pressed.connect(func():
		AudioManager.play_click()
		SceneManager.go_to(Constants.ScreenId.MAIN_MENU)
	)
	_refresh_ui()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause_game"):
		get_viewport().set_input_as_handled()
		AudioManager.play_click()
		SceneManager.go_to(Constants.ScreenId.MAIN_MENU)
		return

	# Independent P1 keyboard controls (A / D / Space / E)
	if event.is_action_pressed("p1_move_left"):
		get_viewport().set_input_as_handled()
		_mgr.move_selection(1, -1)
		AudioManager.play_hover()
		_refresh_ui()
	elif event.is_action_pressed("p1_move_right"):
		get_viewport().set_input_as_handled()
		_mgr.move_selection(1, 1)
		AudioManager.play_hover()
		_refresh_ui()
	elif event.is_action_pressed("p1_confirm"):
		get_viewport().set_input_as_handled()
		_mgr.toggle_confirm(1)
		AudioManager.play_click()
		_refresh_ui()

	# Independent P2 keyboard controls (Left / Right / Enter)
	elif event.is_action_pressed("p2_move_left"):
		get_viewport().set_input_as_handled()
		_mgr.move_selection(2, -1)
		AudioManager.play_hover()
		_refresh_ui()
	elif event.is_action_pressed("p2_move_right"):
		get_viewport().set_input_as_handled()
		_mgr.move_selection(2, 1)
		AudioManager.play_hover()
		_refresh_ui()
	elif event.is_action_pressed("p2_confirm"):
		get_viewport().set_input_as_handled()
		if _mgr.can_continue():
			_on_continue_pressed()
		else:
			_mgr.toggle_confirm(2)
			AudioManager.play_click()
			_refresh_ui()


func _build_cards(chars: Array[CharacterData]) -> void:
	for c in cards_grid.get_children():
		c.queue_free()
	_card_nodes.clear()

	for idx in range(chars.size()):
		var ch := chars[idx]
		var panel := PanelContainer.new()
		panel.custom_minimum_size = Vector2(260, 210)
		var vbox := VBoxContainer.new()
		vbox.add_theme_constant_override("separation", 6)
		panel.add_child(vbox)

		var badge_row := HBoxContainer.new()
		badge_row.alignment = BoxContainer.ALIGNMENT_CENTER
		badge_row.add_theme_constant_override("separation", 8)
		vbox.add_child(badge_row)

		var p1_badge := Label.new()
		p1_badge.text = "P1"
		p1_badge.add_theme_color_override("font_color", Constants.COLOR_TURQUOISE_BRIGHT)
		badge_row.add_child(p1_badge)

		var name_lbl := Label.new()
		name_lbl.text = ch.display_name.to_upper()
		name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_lbl.add_theme_color_override("font_color", Constants.COLOR_GOLD_BRIGHT)
		badge_row.add_child(name_lbl)

		var p2_badge := Label.new()
		p2_badge.text = "P2"
		p2_badge.add_theme_color_override("font_color", Constants.COLOR_PURPLE_BRIGHT)
		badge_row.add_child(p2_badge)

		var portrait := TextureRect.new()
		portrait.custom_minimum_size = Vector2(96, 96)
		portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		portrait.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		if ResourceLoader.exists(ch.portrait_path):
			portrait.texture = load(ch.portrait_path)
		vbox.add_child(portrait)

		var btn_row := HBoxContainer.new()
		btn_row.add_theme_constant_override("separation", 6)
		vbox.add_child(btn_row)

		var pick_p1 := Button.new()
		pick_p1.text = "Pick P1"
		pick_p1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pick_p1.pressed.connect(func():
			AudioManager.play_click()
			_mgr.set_confirmed(1, false)
			_mgr.set_selection(1, idx)
			_refresh_ui()
		)
		btn_row.add_child(pick_p1)

		var pick_p2 := Button.new()
		pick_p2.text = "Pick P2"
		pick_p2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pick_p2.pressed.connect(func():
			AudioManager.play_click()
			_mgr.set_confirmed(2, false)
			_mgr.set_selection(2, idx)
			_refresh_ui()
		)
		btn_row.add_child(pick_p2)

		cards_grid.add_child(panel)
		_card_nodes.append({"panel": panel, "p1_badge": p1_badge, "p2_badge": p2_badge})


func _refresh_ui() -> void:
	var c1 := _mgr.get_character(1)
	var c2 := _mgr.get_character(2)
	var mirror := (c1 != null and c2 != null and c1.id == c2.id)

	for i in range(_card_nodes.size()):
		var entry: Dictionary = _card_nodes[i]
		var is_p1 := (i == _mgr.p1_index)
		var is_p2 := (i == _mgr.p2_index)
		entry["p1_badge"].visible = is_p1
		entry["p2_badge"].visible = is_p2
		var panel: PanelContainer = entry["panel"]
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color("#0E1730") if (is_p1 or is_p2) else Color("#0B1021")
		sb.set_border_width_all(3 if (is_p1 or is_p2) else 1)
		sb.set_corner_radius_all(8)
		sb.set_content_margin_all(10)
		if is_p1 and is_p2:
			sb.border_color = Constants.COLOR_GOLD_BRIGHT
		elif is_p1:
			sb.border_color = Constants.COLOR_TURQUOISE_BRIGHT
		elif is_p2:
			sb.border_color = Constants.COLOR_PURPLE_BRIGHT
		else:
			sb.border_color = Color("#39486E")
		panel.add_theme_stylebox_override("panel", sb)

	_update_player_panel(1, c1, _mgr.p1_confirmed, false, p1_preview_sprite, p1_name_lbl, p1_desc_lbl, p1_stats_lbl, p1_status_lbl, btn_p1_confirm)
	_update_player_panel(2, c2, _mgr.p2_confirmed, mirror, p2_preview_sprite, p2_name_lbl, p2_desc_lbl, p2_stats_lbl, p2_status_lbl, btn_p2_confirm)

	btn_continue.disabled = not _mgr.can_continue()


func _update_player_panel(pid: int, data: CharacterData, confirmed: bool, use_alt: bool, spr: AnimatedSprite2D, name_l: Label, desc_l: Label, stats_l: Label, status_l: Label, btn: Button) -> void:
	if data == null:
		return
	name_l.text = "P%d: %s%s" % [pid, data.display_name, " (Alt)" if use_alt else ""]
	desc_l.text = "%s\nAbilities: %s" % [data.description, ", ".join(data.ability_names)]
	stats_l.text = "SPD: %d  |  PWR: %d  |  MAG: %d  |  HP: %d" % [
		int(data.move_speed / 4.0),
		int(data.heavy_damage * 5.0),
		int(data.special_damage * 4.0),
		int(data.max_health),
	]
	status_l.text = "CONFIRMED!" if confirmed else ("Press Space/E or Click" if pid == 1 else "Press Enter or Click")
	status_l.add_theme_color_override("font_color", Constants.COLOR_GOLD_BRIGHT if confirmed else Color("#9AA8C7"))
	btn.text = ("UNLOCK P%d" if confirmed else "CONFIRM P%d") % pid

	_apply_preview_frames(spr, data.sprite_sheet_path)
	spr.modulate = data.p2_alt_tint if use_alt else Color.WHITE
	spr.flip_h = (pid == 2)
	spr.play("victory" if confirmed else "idle")


func _apply_preview_frames(spr: AnimatedSprite2D, sheet_path: String) -> void:
	if spr == null or not ResourceLoader.exists(sheet_path):
		return
	var tex: Texture2D = load(sheet_path)
	var sf := SpriteFrames.new()
	if sf.has_animation("default"):
		sf.remove_animation("default")
	for spec in [["idle", 0, 4, 7.0], ["victory", 40, 4, 8.0]]:
		sf.add_animation(spec[0])
		sf.set_animation_speed(spec[0], spec[3])
		sf.set_animation_loop(spec[0], true)
		for i in range(spec[2]):
			var cell: int = spec[1] + i
			var atlas := AtlasTexture.new()
			atlas.atlas = tex
			atlas.region = Rect2((cell % 8) * 64, (cell / 8) * 64, 64, 64)
			sf.add_frame(spec[0], atlas)
	spr.sprite_frames = sf


func _on_continue_pressed() -> void:
	if not _mgr.can_continue():
		return
	AudioManager.play_click()
	var c1 := _mgr.get_character(1)
	var c2 := _mgr.get_character(2)
	GameManager.set_selected_characters(c1.id, c2.id)
	SceneManager.go_to(Constants.ScreenId.ARENA_SELECT)
