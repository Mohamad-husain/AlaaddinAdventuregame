extends Control
## Two-window lobby with a six-digit code, character selection, and ready states.

const STAGE_ART := preload("res://assets/ui/backgrounds/stage.png")

var status_label: Label
var code_field: LineEdit
var host_button: Button
var join_button: Button
var copy_button: Button
var ready_button: Button
var selection_box: VBoxContainer
var room_label: Label
var cards: Dictionary = {}
var host_state: Label
var guest_state: Label
var main_panel: PanelContainer
var _advancing := false


func _ready() -> void:
	var bg := TextureRect.new()
	bg.texture = STAGE_ART
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var shade := ColorRect.new()
	shade.color = Color(0.035, 0.025, 0.045, 0.78)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(shade)
	main_panel = PanelContainer.new()
	main_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	add_child(main_panel)
	_set_panel_size(Vector2(680, 540))
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.11, 0.068, 0.072, 0.97)
	panel_style.border_color = Color("#b28b50")
	panel_style.set_border_width_all(2)
	panel_style.set_corner_radius_all(12)
	panel_style.set_content_margin_all(24)
	main_panel.add_theme_stylebox_override("panel", panel_style)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	main_panel.add_child(box)
	var title := Label.new()
	title.text = "THE LAMP ROOM"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 34)
	box.add_child(title)
	var help := Label.new()
	help.text = "Two game windows · One duel · Choose your fighter and ready up"
	help.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(help)
	host_button = Button.new()
	host_button.text = "CREATE ROOM"
	host_button.custom_minimum_size.y = 64
	box.add_child(host_button)
	host_button.pressed.connect(_host)
	code_field = LineEdit.new()
	code_field.placeholder_text = "Enter the six-digit room code"
	code_field.custom_minimum_size.y = 56
	code_field.alignment = HORIZONTAL_ALIGNMENT_CENTER
	code_field.add_theme_font_size_override("font_size", 28)
	box.add_child(code_field)
	copy_button = Button.new()
	copy_button.text = "COPY CODE"
	copy_button.visible = false
	box.add_child(copy_button)
	copy_button.pressed.connect(func(): DisplayServer.clipboard_set(code_field.text))
	join_button = Button.new()
	join_button.text = "JOIN ROOM"
	join_button.custom_minimum_size.y = 64
	box.add_child(join_button)
	join_button.pressed.connect(_join)
	selection_box = VBoxContainer.new()
	selection_box.visible = false
	selection_box.add_theme_constant_override("separation", 14)
	box.add_child(selection_box)
	room_label = Label.new()
	room_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	room_label.add_theme_font_size_override("font_size", 18)
	room_label.add_theme_color_override("font_color", Color("#e8bd72"))
	selection_box.add_child(room_label)
	var choose_label := Label.new()
	choose_label.text = "CHOOSE YOUR FIGHTER"
	choose_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	choose_label.add_theme_font_size_override("font_size", 25)
	selection_box.add_child(choose_label)
	var card_row := HBoxContainer.new()
	card_row.add_theme_constant_override("separation", 14)
	selection_box.add_child(card_row)
	for character in GameManager.get_all_characters():
		var character_id: String = character.id
		var card := Button.new()
		card.custom_minimum_size = Vector2(235, 250)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.clip_contents = true
		card.text = ""
		card_row.add_child(card)
		var content := VBoxContainer.new()
		content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		content.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(content)
		var portrait := TextureRect.new()
		portrait.custom_minimum_size.y = 180
		portrait.size_flags_vertical = Control.SIZE_EXPAND_FILL
		portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if ResourceLoader.exists(character.portrait_path):
			portrait.texture = load(character.portrait_path)
		content.add_child(portrait)
		var name_label := Label.new()
		name_label.text = character.display_name.to_upper()
		name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		name_label.add_theme_font_size_override("font_size", 19)
		name_label.add_theme_color_override("font_color", Color("#f7e2bb"))
		name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var name_style := StyleBoxFlat.new()
		name_style.bg_color = Color(0.08, 0.055, 0.07, 0.94)
		name_style.set_content_margin_all(3)
		name_label.add_theme_stylebox_override("normal", name_style)
		content.add_child(name_label)
		cards[character_id] = card
		card.pressed.connect(func(): NetworkManager.choose_character(character_id))
	var ready_row := HBoxContainer.new()
	ready_row.add_theme_constant_override("separation", 16)
	selection_box.add_child(ready_row)
	host_state = Label.new()
	host_state.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	host_state.add_theme_font_size_override("font_size", 17)
	ready_row.add_child(host_state)
	ready_button = Button.new()
	ready_button.text = "READY"
	ready_button.custom_minimum_size = Vector2(260, 56)
	ready_row.add_child(ready_button)
	ready_button.pressed.connect(func(): NetworkManager.set_ready(not (NetworkManager.host_ready if NetworkManager.hosting else NetworkManager.guest_ready)))
	guest_state = Label.new()
	guest_state.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	guest_state.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	guest_state.add_theme_font_size_override("font_size", 17)
	ready_row.add_child(guest_state)
	status_label = Label.new()
	status_label.text = "Create a room here, then enter its code in the second window."
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status_label.custom_minimum_size.y = 36
	box.add_child(status_label)
	var back := Button.new()
	back.text = "BACK"
	box.add_child(back)
	back.pressed.connect(_back)
	NetworkManager.connected.connect(_connected)
	NetworkManager.connection_failed.connect(_failed)
	NetworkManager.disconnected.connect(_disconnected)
	NetworkManager.lobby_updated.connect(_refresh_lobby)
	if NetworkManager.active and (not NetworkManager.hosting or NetworkManager.has_guest()):
		_connected()


func _host() -> void:
	var code := NetworkManager.create_room()
	if code.is_empty():
		return
	status_label.text = "Room code: %s\nEnter this code in the second window." % code
	code_field.text = code
	code_field.editable = false
	copy_button.visible = true
	host_button.disabled = true
	join_button.disabled = true


func _join() -> void:
	if NetworkManager.join_room(code_field.text):
		status_label.text = "Connecting to %s..." % code_field.text.strip_edges()
		host_button.disabled = true
		join_button.disabled = true


func _connected() -> void:
	GameManager.player_mode = GameManager.PLAYER_MODE_NETWORK
	_set_panel_size(Vector2(1080, 640))
	selection_box.visible = true
	host_button.visible = false
	join_button.visible = false
	code_field.visible = false
	copy_button.visible = false
	_refresh_lobby()


func _refresh_lobby() -> void:
	if not NetworkManager.active or not selection_box.visible:
		return
	room_label.text = "ROOM %s  •  TWO PLAYERS CONNECTED" % NetworkManager.join_code
	var my_id := NetworkManager.host_character if NetworkManager.hosting else NetworkManager.guest_character
	for character_id in cards:
		var card: Button = cards[character_id]
		var selected: bool = character_id == my_id
		var style := StyleBoxFlat.new()
		style.bg_color = Color("#4a3022") if selected else Color("#211b22")
		style.border_color = Color("#f0c36d") if selected else Color("#715638")
		style.set_border_width_all(3 if selected else 1)
		style.set_corner_radius_all(8)
		style.set_content_margin_all(6)
		card.add_theme_stylebox_override("normal", style)
		card.add_theme_stylebox_override("hover", style)
		card.add_theme_stylebox_override("pressed", style)
	var my_ready := NetworkManager.host_ready if NetworkManager.hosting else NetworkManager.guest_ready
	ready_button.text = "CANCEL READY" if my_ready else "READY"
	host_state.text = "HOST\n%s · %s" % [NetworkManager.host_character.capitalize(), "READY" if NetworkManager.host_ready else "WAITING"]
	guest_state.text = "GUEST\n%s · %s" % [NetworkManager.guest_character.capitalize(), "READY" if NetworkManager.guest_ready else "WAITING"]
	host_state.add_theme_color_override("font_color", Color("#76ddc4") if NetworkManager.host_ready else Color("#d1b58b"))
	guest_state.add_theme_color_override("font_color", Color("#76ddc4") if NetworkManager.guest_ready else Color("#d1b58b"))
	status_label.text = "Both players ready. Choose the arena..." if NetworkManager.both_ready() else "Select a fighter, then press READY."
	if NetworkManager.hosting and NetworkManager.both_ready() and not _advancing:
		_advancing = true
		GameManager.set_selected_characters(NetworkManager.host_character, NetworkManager.guest_character)
		SceneManager.go_to(Constants.ScreenId.ARENA_SELECT)


func _failed(message: String) -> void:
	status_label.text = message
	host_button.disabled = false
	join_button.disabled = false
	code_field.editable = true
	copy_button.visible = false
	selection_box.visible = false


func _disconnected() -> void:
	_set_panel_size(Vector2(680, 540))
	status_label.text = "The other player disconnected. Create or join a new room."
	host_button.disabled = false
	join_button.disabled = false
	code_field.editable = true
	copy_button.visible = false
	selection_box.visible = false
	host_button.visible = true
	join_button.visible = true
	code_field.visible = true


func _back() -> void:
	NetworkManager.close()
	SceneManager.go_to(Constants.ScreenId.MAIN_MENU)


func _set_panel_size(value: Vector2) -> void:
	main_panel.custom_minimum_size = value
	main_panel.offset_left = -value.x * 0.5
	main_panel.offset_right = value.x * 0.5
	main_panel.offset_top = -value.y * 0.5
	main_panel.offset_bottom = value.y * 0.5
