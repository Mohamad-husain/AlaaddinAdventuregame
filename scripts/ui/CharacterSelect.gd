extends Control
## Aladdin stays on the left while a rival is chosen from the center cards.

const ALADDIN_ID := "aladdin"
const COLOR_PURPLE := Color("#17111F")
const COLOR_GOLD := Color("#B58A4B")
const COLOR_GOLD_BRIGHT := Color("#F0C66D")

@onready var page_layout: MarginContainer = %Margin
@onready var header_label: Label = %HeaderLabel
@onready var mode_label: Label = %ModeLabel
@onready var lantern_left: TextureRect = $LanternLeft
@onready var lantern_right: TextureRect = $LanternRight
@onready var cards_grid: GridContainer = %CardsGrid
@onready var p1_panel: PanelContainer = $Margin/RootVBox/BodyRow/P1Panel
@onready var p1_preview_sprite: AnimatedSprite2D = %P1PreviewSprite
@onready var p1_name_label: Label = %P1NameLabel
@onready var p1_role_label: Label = %P1RoleLabel
@onready var p2_panel: PanelContainer = $Margin/RootVBox/BodyRow/P2Panel
@onready var p2_preview_sprite: AnimatedSprite2D = %P2PreviewSprite
@onready var p2_name_label: Label = %P2NameLabel
@onready var p2_role_label: Label = %P2RoleLabel
@onready var btn_continue: Button = %BtnContinue
@onready var btn_back: Button = %BtnBack

var _opponents: Array[CharacterData] = []
var _selected_index := 0
var _card_nodes: Array[Dictionary] = []
var _motion_tweens: Dictionary = {}
var _preview_tweens: Dictionary = {}
var _last_selected_index := -1
var _p1_preview_ready := false
var _displayed_opponent_id := ""


func _ready() -> void:
	AudioManager.play_bgm("bgm_menu")
	header_label.text = "CHOOSE YOUR RIVAL"
	mode_label.text = ("VS AI — %s" % BotDifficulty.display_name(GameManager.ai_difficulty).to_upper()) if GameManager.is_vs_ai() else ("WI-FI DUEL" if GameManager.player_mode == GameManager.PLAYER_MODE_NETWORK else "LOCAL DUEL")
	_apply_panel_style(p1_panel)
	_apply_panel_style(p2_panel)
	_wire_button_interactions(btn_back)
	_wire_button_interactions(btn_continue)
	btn_back.pressed.connect(func():
		AudioManager.play_click()
		if GameManager.player_mode == GameManager.PLAYER_MODE_NETWORK:
			NetworkManager.close()
		SceneManager.go_to(Constants.ScreenId.MAIN_MENU)
	)
	btn_continue.pressed.connect(_on_continue_pressed)

	for character in GameManager.get_all_characters():
		if character.id != ALADDIN_ID:
			_opponents.append(character)
	_build_cards()
	_refresh_ui()
	call_deferred("_refresh_ui")
	call_deferred("_center_large_previews")
	call_deferred("_focus_selected_card")
	_animate_entrance()
	_start_lantern_sway()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause_game"):
		get_viewport().set_input_as_handled()
		AudioManager.play_click()
		SceneManager.go_to(Constants.ScreenId.MAIN_MENU)
	elif event.is_action_pressed("p2_move_left"):
		get_viewport().set_input_as_handled()
		_move_selection(-1)
	elif event.is_action_pressed("p2_move_right"):
		get_viewport().set_input_as_handled()
		_move_selection(1)
	elif event.is_action_pressed("p2_confirm") or event.is_action_pressed("ui_confirm"):
		get_viewport().set_input_as_handled()
		_on_continue_pressed()


func _build_cards() -> void:
	for child in cards_grid.get_children():
		child.queue_free()
	_card_nodes.clear()

	for index in range(_opponents.size()):
		var character := _opponents[index]
		var card_index := index
		var card := Button.new()
		card.custom_minimum_size = Vector2(184, 426)
		card.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		card.focus_mode = Control.FOCUS_ALL
		card.text = ""
		card.mouse_filter = Control.MOUSE_FILTER_STOP
		_apply_card_styles(card, false, false)

		var margin := MarginContainer.new()
		margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		margin.add_theme_constant_override("margin_left", 9)
		margin.add_theme_constant_override("margin_top", 10)
		margin.add_theme_constant_override("margin_right", 9)
		margin.add_theme_constant_override("margin_bottom", 9)
		margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(margin)

		var content := VBoxContainer.new()
		content.add_theme_constant_override("separation", 4)
		content.mouse_filter = Control.MOUSE_FILTER_IGNORE
		margin.add_child(content)

		var sprite_host := Control.new()
		sprite_host.custom_minimum_size = Vector2(160, 330)
		sprite_host.size_flags_vertical = Control.SIZE_EXPAND_FILL
		sprite_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
		content.add_child(sprite_host)

		var preview := AnimatedSprite2D.new()
		_apply_preview_frames(preview, character.sprite_sheet_path)
		preview.scale = Vector2.ONE * _preview_scale(character.id, false)
		preview.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR if CharacterVisuals.is_illustrated(character.sprite_sheet_path) else CanvasItem.TEXTURE_FILTER_NEAREST
		var face_right := card_index == 0
		preview.flip_h = face_right != CharacterVisuals.base_faces_right(character.sprite_sheet_path)
		preview.play("idle")
		preview.position = Vector2(80, 165)
		sprite_host.add_child(preview)
		sprite_host.resized.connect(func(): preview.position = sprite_host.size * Vector2(0.5, 0.5))

		var name_label := Label.new()
		name_label.text = character.display_name.to_upper()
		name_label.custom_minimum_size = Vector2(0, 34)
		name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		name_label.add_theme_color_override("font_color", Color("#F0E8D9"))
		name_label.add_theme_font_size_override("font_size", 20)
		name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		content.add_child(name_label)

		card.pressed.connect(func():
			AudioManager.play_click()
			_select_opponent(card_index)
		)
		card.mouse_entered.connect(func(): _hover_card(card_index, true))
		card.mouse_exited.connect(func(): _hover_card(card_index, false))
		card.focus_entered.connect(func(): _select_opponent(card_index))
		cards_grid.add_child(card)
		_card_nodes.append({
			"card": card,
			"preview": preview,
			"name": name_label,
			"hovered": false,
		})
		_set_preview_breathing(preview, -card_index - 1, character)


func _refresh_ui() -> void:
	var aladdin := GameManager.get_character(ALADDIN_ID)
	p1_name_label.text = "ALADDIN"
	p1_role_label.text = "Player 1"
	if aladdin != null and not _p1_preview_ready:
		_configure_preview(p1_preview_sprite, aladdin, true, true)
		_p1_preview_ready = true

	for index in range(_card_nodes.size()):
		var entry: Dictionary = _card_nodes[index]
		var selected := index == _selected_index
		var card: Button = entry["card"]
		_apply_card_styles(card, selected, bool(entry["hovered"]))
		entry["name"].add_theme_color_override("font_color", COLOR_GOLD_BRIGHT if selected else Color("#F0E8D9"))
		entry["preview"].modulate = Color.WHITE if selected else Color(0.88, 0.84, 0.78, 1.0)
		if selected and _last_selected_index != index:
			_animate_card_selection(card)
	_last_selected_index = _selected_index

	if _opponents.is_empty():
		btn_continue.disabled = true
		p2_name_label.text = "NO RIVAL"
		return

	var opponent := _opponents[_selected_index]
	p2_name_label.text = opponent.display_name.to_upper()
	p2_role_label.text = "AI Opponent (%s)" % BotDifficulty.display_name(GameManager.ai_difficulty) if GameManager.is_vs_ai() else "Opponent"
	if _displayed_opponent_id != opponent.id:
		_configure_preview(p2_preview_sprite, opponent, false, true)
		_displayed_opponent_id = opponent.id
	btn_continue.disabled = false


func _configure_preview(sprite: AnimatedSprite2D, character: CharacterData, faces_right: bool, large: bool) -> void:
	_apply_preview_frames(sprite, character.sprite_sheet_path)
	sprite.scale = Vector2.ONE * _preview_scale(character.id, large)
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR if CharacterVisuals.is_illustrated(character.sprite_sheet_path) else CanvasItem.TEXTURE_FILTER_NEAREST
	sprite.flip_h = faces_right != CharacterVisuals.base_faces_right(character.sprite_sheet_path)
	sprite.modulate = Color.WHITE
	var sprite_host := sprite.get_parent() as Control
	if sprite_host != null:
		sprite.position = sprite_host.size * Vector2(0.5, 0.54)
	sprite.play("idle")
	_set_preview_breathing(sprite, 1 if faces_right else 2, character)
	call_deferred("_center_large_previews")


func _center_large_previews() -> void:
	var p1_host := p1_preview_sprite.get_parent() as Control
	var p2_host := p2_preview_sprite.get_parent() as Control
	if p1_host != null:
		p1_preview_sprite.position = p1_host.size * Vector2(0.5, 0.54)
	if p2_host != null:
		p2_preview_sprite.position = p2_host.size * Vector2(0.5, 0.54)


func _preview_scale(character_id: String, large: bool) -> float:
	if large:
		match character_id:
			"jafar":
				return 0.50
			"genie":
				return 0.71
			"jasmine":
				return 0.70
			_:
				return 0.67
	match character_id:
		"jafar":
			return 0.35
		"genie":
			return 0.56
		"jasmine":
			return 0.55
		_:
			return 0.54


func _apply_preview_frames(sprite: AnimatedSprite2D, sheet_path: String) -> void:
	if sprite == null or not ResourceLoader.exists(sheet_path):
		return
	var illustrated_frames := CharacterVisuals.build_frames(sheet_path, [["idle", 0, 1, 7.0, true]])
	if illustrated_frames != null:
		sprite.sprite_frames = illustrated_frames
		return
	var texture: Texture2D = load(sheet_path)
	var frames := SpriteFrames.new()
	if frames.has_animation("default"):
		frames.remove_animation("default")
	frames.add_animation("idle")
	frames.set_animation_speed("idle", 7.0)
	frames.set_animation_loop("idle", true)
	for cell in range(4):
		var atlas := AtlasTexture.new()
		atlas.atlas = texture
		atlas.region = Rect2((cell % 8) * 64, (cell / 8) * 64, 64, 64)
		frames.add_frame("idle", atlas)
	sprite.sprite_frames = frames


func _set_preview_breathing(sprite: AnimatedSprite2D, key: int, character: CharacterData) -> void:
	if _preview_tweens.has(key) and is_instance_valid(_preview_tweens[key]):
		_preview_tweens[key].kill()
	if DisplayServer.get_name() == "headless" or not CharacterVisuals.is_illustrated(character.sprite_sheet_path):
		return
	var base_scale := sprite.scale
	var factor := 1.012 if key > 0 else 1.008
	var tween := create_tween().set_loops()
	_preview_tweens[key] = tween
	tween.tween_property(sprite, "scale", base_scale * factor, 1.35).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(sprite, "scale", base_scale, 1.35).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func _select_opponent(index: int) -> void:
	if _opponents.is_empty() or index < 0 or index >= _opponents.size():
		return
	if index == _selected_index:
		return
	_selected_index = index
	AudioManager.play_hover()
	_refresh_ui()


func _move_selection(delta: int) -> void:
	if _opponents.is_empty():
		return
	_selected_index = posmod(_selected_index + delta, _opponents.size())
	AudioManager.play_hover()
	_refresh_ui()
	_focus_selected_card()


func _focus_selected_card() -> void:
	if _selected_index >= 0 and _selected_index < _card_nodes.size():
		(_card_nodes[_selected_index]["card"] as Button).grab_focus()


func _apply_card_styles(card: Button, selected: bool, hovered: bool) -> void:
	card.add_theme_stylebox_override("normal", _make_card_style(selected, false))
	card.add_theme_stylebox_override("hover", _make_card_style(selected, hovered or selected))
	card.add_theme_stylebox_override("pressed", _make_card_style(true, true))
	card.add_theme_stylebox_override("focus", _make_card_style(selected, true))


func _make_card_style(selected: bool, hovered: bool) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#21192A") if selected else COLOR_PURPLE
	style.set_content_margin_all(0.0)
	style.set_corner_radius_all(5)
	style.set_border_width_all(2 if selected or hovered else 1)
	style.border_color = COLOR_GOLD_BRIGHT if selected else (Color("#D0A457") if hovered else COLOR_GOLD)
	style.shadow_color = Color(0.02, 0.01, 0.03, 0.25)
	style.shadow_size = 5
	style.shadow_offset = Vector2(0, 2)
	return style


func _apply_panel_style(panel: PanelContainer) -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#17111F")
	style.set_content_margin_all(14.0)
	style.set_border_width_all(1)
	style.border_color = COLOR_GOLD
	style.set_corner_radius_all(7)
	style.shadow_color = Color(0.02, 0.01, 0.03, 0.28)
	style.shadow_size = 6
	style.shadow_offset = Vector2(0, 2)
	panel.add_theme_stylebox_override("panel", style)


func _wire_button_interactions(button: Button) -> void:
	button.mouse_entered.connect(func():
		AudioManager.play_hover()
		_tween_control_scale(button, 1.018, 0.12)
	)
	button.mouse_exited.connect(func(): _tween_control_scale(button, 1.0, 0.14))
	button.focus_entered.connect(func(): _tween_control_scale(button, 1.018, 0.12))
	button.focus_exited.connect(func(): _tween_control_scale(button, 1.0, 0.14))
	button.pressed.connect(func(): _pulse_control(button))


func _hover_card(index: int, hovering: bool) -> void:
	if index < 0 or index >= _card_nodes.size():
		return
	var entry: Dictionary = _card_nodes[index]
	entry["hovered"] = hovering
	if hovering:
		AudioManager.play_hover()
	var card: Button = entry["card"]
	_apply_card_styles(card, index == _selected_index, hovering)
	_tween_control_scale(card, 1.012 if hovering else 1.0, 0.12)


func _tween_control_scale(control: Control, target: float, duration: float) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var key := control.get_instance_id()
	if _motion_tweens.has(key) and is_instance_valid(_motion_tweens[key]):
		_motion_tweens[key].kill()
	control.pivot_offset = control.size * 0.5
	var tween := create_tween()
	_motion_tweens[key] = tween
	tween.tween_property(control, "scale", Vector2.ONE * target, duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


func _pulse_control(control: Control) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var key := control.get_instance_id()
	if _motion_tweens.has(key) and is_instance_valid(_motion_tweens[key]):
		_motion_tweens[key].kill()
	control.pivot_offset = control.size * 0.5
	var tween := create_tween()
	_motion_tweens[key] = tween
	tween.tween_property(control, "scale", Vector2.ONE * 0.985, 0.06).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(control, "scale", Vector2.ONE, 0.12).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


func _animate_card_selection(card: Control) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var key := card.get_instance_id()
	if _motion_tweens.has(key) and is_instance_valid(_motion_tweens[key]):
		_motion_tweens[key].kill()
	card.pivot_offset = card.size * 0.5
	var tween := create_tween()
	_motion_tweens[key] = tween
	tween.tween_property(card, "scale", Vector2.ONE * 0.99, 0.07).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tween.tween_property(card, "scale", Vector2.ONE, 0.14).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


func _animate_entrance() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var target := page_layout.position
	page_layout.modulate.a = 0.0
	page_layout.position = target + Vector2(0, 12)
	var tween := create_tween().set_parallel(true)
	tween.tween_property(page_layout, "position", target, 0.35).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(page_layout, "modulate:a", 1.0, 0.28)


func _start_lantern_sway() -> void:
	if DisplayServer.get_name() == "headless":
		return
	for pair in [[lantern_left, 0.014], [lantern_right, -0.014]]:
		var lantern: TextureRect = pair[0]
		lantern.pivot_offset = Vector2(lantern.size.x * 0.5, 5.0)
		var tween := create_tween().set_loops()
		tween.tween_property(lantern, "rotation", float(pair[1]), 2.0).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		tween.tween_property(lantern, "rotation", -float(pair[1]), 2.0).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func _on_continue_pressed() -> void:
	if _opponents.is_empty():
		return
	AudioManager.play_click()
	GameManager.set_selected_characters(ALADDIN_ID, _opponents[_selected_index].id)
	SceneManager.go_to(Constants.ScreenId.ARENA_SELECT)
