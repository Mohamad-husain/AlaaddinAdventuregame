extends Control
## Arena Selection screen with 4 selectable Arabian fantasy fighting stages.

@onready var arenas_grid: GridContainer = %ArenasGrid
@onready var btn_confirm: Button = %BtnConfirm
@onready var btn_back: Button = %BtnBack

var _mgr := ArenaSelectionManager.new()
var _cards: Array[PanelContainer] = []


func _ready() -> void:
	var list := GameManager.get_all_arenas()
	_mgr.initialize(list, GameManager.selected_arena_id)
	_build_cards(list)

	btn_confirm.pressed.connect(_on_confirm_pressed)
	btn_back.pressed.connect(func():
		AudioManager.play_click()
		SceneManager.go_to(Constants.ScreenId.CHAR_SELECT)
	)
	_refresh_selection()
	call_deferred("_focus_confirm")


func _focus_confirm() -> void:
	if btn_confirm != null:
		btn_confirm.grab_focus()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause_game"):
		get_viewport().set_input_as_handled()
		AudioManager.play_click()
		SceneManager.go_to(Constants.ScreenId.CHAR_SELECT)
	elif event.is_action_pressed("p1_move_left") or event.is_action_pressed("p2_move_left"):
		get_viewport().set_input_as_handled()
		_mgr.move_selection(-1)
		AudioManager.play_hover()
		_refresh_selection()
	elif event.is_action_pressed("p1_move_right") or event.is_action_pressed("p2_move_right"):
		get_viewport().set_input_as_handled()
		_mgr.move_selection(1)
		AudioManager.play_hover()
		_refresh_selection()
	elif event.is_action_pressed("ui_confirm"):
		get_viewport().set_input_as_handled()
		_on_confirm_pressed()


func _build_cards(list: Array[ArenaData]) -> void:
	for c in arenas_grid.get_children():
		c.queue_free()
	_cards.clear()

	for i in range(list.size()):
		var a := list[i]
		var panel := PanelContainer.new()
		panel.custom_minimum_size = Vector2(540, 225)
		var hbox := HBoxContainer.new()
		hbox.add_theme_constant_override("separation", 14)
		panel.add_child(hbox)

		var preview := TextureRect.new()
		preview.custom_minimum_size = Vector2(270, 152)
		preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		if ResourceLoader.exists(a.preview_path):
			preview.texture = load(a.preview_path)
		hbox.add_child(preview)

		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.add_theme_constant_override("separation", 8)
		hbox.add_child(info)

		var title := Label.new()
		title.text = a.display_name.to_upper()
		title.add_theme_color_override("font_color", Constants.COLOR_GOLD_BRIGHT)
		title.add_theme_font_size_override("font_size", 20)
		info.add_child(title)

		var desc := Label.new()
		desc.text = a.description
		desc.size_flags_vertical = Control.SIZE_EXPAND_FILL
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc.add_theme_font_size_override("font_size", 14)
		info.add_child(desc)

		var pick_btn := Button.new()
		pick_btn.text = "SELECT ARENA"
		pick_btn.pressed.connect(func():
			AudioManager.play_click()
			_mgr.select_index(i)
			_refresh_selection()
		)
		info.add_child(pick_btn)

		arenas_grid.add_child(panel)
		_cards.append(panel)


func _refresh_selection() -> void:
	for i in range(_cards.size()):
		var selected := (i == _mgr.selected_index)
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color("#121D3A") if selected else Color("#0B1021")
		sb.set_border_width_all(3 if selected else 1)
		sb.border_color = Constants.COLOR_GOLD_BRIGHT if selected else Color("#3A476B")
		sb.set_corner_radius_all(8)
		sb.set_content_margin_all(12)
		_cards[i].add_theme_stylebox_override("panel", sb)


func _on_confirm_pressed() -> void:
	AudioManager.play_click()
	var chosen := _mgr.get_selected_arena()
	if chosen != null:
		GameManager.set_selected_arena(chosen.id)
	SceneManager.go_to(Constants.ScreenId.VS_LOADING)
