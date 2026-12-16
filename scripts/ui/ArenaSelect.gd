extends Control
## Four arena previews, preserving the existing selection and transition flow.

@onready var arenas_grid: GridContainer = %ArenasGrid
@onready var btn_confirm: Button = %BtnConfirm
@onready var btn_back: Button = %BtnBack

const DIFFICULTIES := {
	"marketplace": "EASY",
	"palace": "MEDIUM",
	"cave": "HARD",
	"desert": "VERY HARD",
}
const CARD_SIZE := Vector2(596, 270)

var _mgr := ArenaSelectionManager.new()
var _cards: Array[PanelContainer] = []
var _card_buttons: Array[Button] = []
var _card_styles: Array[StyleBoxFlat] = []


func _ready() -> void:
	var list := GameManager.get_all_arenas()
	_mgr.initialize(list, GameManager.selected_arena_id)
	_build_cards(list)
	btn_confirm.pressed.connect(_on_confirm_pressed)
	btn_back.pressed.connect(func():
		AudioManager.play_click()
		_go_back()
	)
	_refresh_selection()
	call_deferred("_focus_selected")


func _focus_selected() -> void:
	if not _card_buttons.is_empty():
		_card_buttons[_mgr.selected_index].grab_focus()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause_game"):
		get_viewport().set_input_as_handled()
		AudioManager.play_click()
		_go_back()
	elif event.is_action_pressed("p1_move_left") or event.is_action_pressed("p2_move_left") or event.is_action_pressed("ui_left"):
		get_viewport().set_input_as_handled()
		_move_selection(-1)
	elif event.is_action_pressed("p1_move_right") or event.is_action_pressed("p2_move_right") or event.is_action_pressed("ui_right"):
		get_viewport().set_input_as_handled()
		_move_selection(1)
	elif event.is_action_pressed("ui_up"):
		get_viewport().set_input_as_handled()
		_move_selection(-2)
	elif event.is_action_pressed("ui_down"):
		get_viewport().set_input_as_handled()
		_move_selection(2)
	elif event.is_action_pressed("ui_confirm"):
		get_viewport().set_input_as_handled()
		_on_confirm_pressed()


func _go_back() -> void:
	if GameManager.player_mode == GameManager.PLAYER_MODE_NETWORK:
		NetworkManager.return_to_lobby()
	else:
		SceneManager.go_to(Constants.ScreenId.CHAR_SELECT)


func _move_selection(delta_index: int) -> void:
	if _cards.is_empty():
		return
	_mgr.select_index(posmod(_mgr.selected_index + delta_index, _cards.size()))
	AudioManager.play_hover()
	_refresh_selection()
	_card_buttons[_mgr.selected_index].grab_focus()


func _build_cards(list: Array[ArenaData]) -> void:
	for child in arenas_grid.get_children():
		child.queue_free()
	_cards.clear()
	_card_buttons.clear()
	_card_styles.clear()

	for i in range(list.size()):
		var arena := list[i]
		var card := PanelContainer.new()
		card.custom_minimum_size = CARD_SIZE
		card.mouse_filter = Control.MOUSE_FILTER_PASS
		var card_style := StyleBoxFlat.new()
		card_style.bg_color = Color(0.105, 0.073, 0.13, 0.94)
		card_style.border_color = Color("80613e")
		card_style.set_border_width_all(1)
		card_style.set_corner_radius_all(7)
		card_style.set_content_margin_all(13)
		card.add_theme_stylebox_override("panel", card_style)
		_card_styles.append(card_style)

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 16)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(row)

		var preview := TextureRect.new()
		preview.custom_minimum_size = Vector2(300, 169)
		preview.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		preview.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var preview_path: String = arena.preview_path
		if ResourceLoader.exists(preview_path):
			preview.texture = load(preview_path)
		else:
			push_warning("Arena preview not found for: " + arena.id)
		row.add_child(preview)

		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		info.add_theme_constant_override("separation", 10)
		info.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(info)

		var title := Label.new()
		title.text = arena.display_name.to_upper()
		title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		title.add_theme_color_override("font_color", Color("f3dfb5"))
		title.add_theme_font_size_override("font_size", 23)
		title.mouse_filter = Control.MOUSE_FILTER_IGNORE
		info.add_child(title)

		var divider := ColorRect.new()
		divider.custom_minimum_size = Vector2(70, 2)
		divider.color = Color("c89d51")
		divider.mouse_filter = Control.MOUSE_FILTER_IGNORE
		info.add_child(divider)

		var difficulty := Label.new()
		difficulty.text = str(DIFFICULTIES.get(arena.id, ""))
		difficulty.add_theme_color_override("font_color", Color("e2b65f"))
		difficulty.add_theme_font_size_override("font_size", 18)
		difficulty.mouse_filter = Control.MOUSE_FILTER_IGNORE
		info.add_child(difficulty)

		var hit_target := Button.new()
		hit_target.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		hit_target.focus_mode = Control.FOCUS_ALL
		hit_target.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		hit_target.add_theme_stylebox_override("normal", _transparent_style())
		hit_target.add_theme_stylebox_override("hover", _transparent_style())
		hit_target.add_theme_stylebox_override("pressed", _transparent_style())
		hit_target.add_theme_stylebox_override("focus", _transparent_style())
		hit_target.text = ""
		hit_target.pressed.connect(_on_card_pressed.bind(i))
		hit_target.mouse_entered.connect(_on_card_hovered.bind(i))
		card.add_child(hit_target)
		_card_buttons.append(hit_target)
		_cards.append(card)
		arenas_grid.add_child(card)


func _transparent_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0, 0, 0, 0)
	style.set_border_width_all(0)
	style.set_content_margin_all(0)
	return style


func _on_card_pressed(index: int) -> void:
	_mgr.select_index(index)
	AudioManager.play_click()
	_refresh_selection()


func _on_card_hovered(index: int) -> void:
	_card_buttons[index].grab_focus()
	var tween := create_tween()
	tween.tween_property(_cards[index], "modulate", Color(1.08, 1.05, 0.97), 0.12)
	tween.tween_property(_cards[index], "modulate", Color.WHITE, 0.18)


func _refresh_selection() -> void:
	for i in range(_cards.size()):
		var selected := i == _mgr.selected_index
		var style := _card_styles[i]
		style.border_color = Color("e3b550") if selected else Color("80613e")
		style.set_border_width_all(3 if selected else 1)
		var tween := create_tween()
		tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		tween.tween_property(_cards[i], "scale", Vector2.ONE * (1.008 if selected else 1.0), 0.14)


func _on_confirm_pressed() -> void:
	AudioManager.play_click()
	var chosen := _mgr.get_selected_arena()
	if chosen != null:
		GameManager.set_selected_arena(chosen.id)
		if GameManager.player_mode == GameManager.PLAYER_MODE_NETWORK:
			if not NetworkManager.has_guest():
				return
			NetworkManager.begin_match(GameManager.p1_character_id, GameManager.p2_character_id, chosen.id)
		SceneManager.go_to(Constants.ScreenId.VS_LOADING)

