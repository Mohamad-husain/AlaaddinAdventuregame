extends Control
## Full Settings screen with Master/Music/SFX audio sliders, Fullscreen, Resolution,
## Screen Shake toggle, interactive keyboard bindings, and Reset to Defaults.

@onready var master_slider: HSlider = %MasterSlider
@onready var master_val: Label = %MasterValue
@onready var music_slider: HSlider = %MusicSlider
@onready var music_val: Label = %MusicValue
@onready var sfx_slider: HSlider = %SfxSlider
@onready var sfx_val: Label = %SfxValue

@onready var fullscreen_check: CheckButton = %FullscreenCheck
@onready var shake_check: CheckButton = %ShakeCheck
@onready var resolution_opt: OptionButton = %ResolutionOption
@onready var bindings_grid: GridContainer = %BindingsGrid

@onready var btn_reset: Button = %BtnReset
@onready var btn_back: Button = %BtnBack

var _syncing: bool = false
var _rebinding_action: String = ""
var _rebinding_btn: Button = null
var _binding_buttons: Dictionary = {}

const REBINDABLE_ACTIONS := [
	["P1 Left", "p1_move_left"],
	["P1 Right", "p1_move_right"],
	["P1 Jump", "p1_jump"],
	["P1 Crouch", "p1_crouch"],
	["P1 Light", "p1_light_attack"],
	["P1 Heavy", "p1_heavy_attack"],
	["P1 Block", "p1_block"],
	["P1 Special", "p1_special"],
	["P1 Dash", "p1_dash"],
	["P2 Left", "p2_move_left"],
	["P2 Right", "p2_move_right"],
	["P2 Jump", "p2_jump"],
	["P2 Crouch", "p2_crouch"],
	["P2 Light", "p2_light_attack"],
	["P2 Heavy", "p2_heavy_attack"],
	["P2 Block", "p2_block"],
	["P2 Special", "p2_special"],
	["P2 Dash", "p2_dash"],
]


func _ready() -> void:
	_populate_resolutions()
	_build_bindings_grid()
	_sync_ui()

	master_slider.value_changed.connect(func(v): _on_slider_changed("master", v))
	music_slider.value_changed.connect(func(v): _on_slider_changed("music", v))
	sfx_slider.value_changed.connect(func(v): _on_slider_changed("sfx", v))
	fullscreen_check.toggled.connect(func(on):
		if not _syncing:
			AudioManager.play_click()
			SettingsManager.fullscreen = on
			SettingsManager.save_settings()
	)
	shake_check.toggled.connect(func(on):
		if not _syncing:
			AudioManager.play_click()
			SettingsManager.screen_shake = on
			SettingsManager.save_settings()
	)
	resolution_opt.item_selected.connect(_on_resolution_selected)
	btn_reset.pressed.connect(func():
		AudioManager.play_click()
		SettingsManager.reset_to_defaults()
		_sync_ui()
	)
	btn_back.pressed.connect(_on_back_pressed)
	call_deferred("_focus_back")


func _focus_back() -> void:
	if btn_back != null:
		btn_back.grab_focus()


func _unhandled_input(event: InputEvent) -> void:
	if not _rebinding_action.is_empty():
		if event is InputEventKey and event.pressed and not event.echo:
			get_viewport().set_input_as_handled()
			if event.keycode != KEY_ESCAPE:
				SettingsManager.set_action_keycode(_rebinding_action, event.keycode)
			_rebinding_action = ""
			_rebinding_btn = null
			_refresh_binding_labels()
		return

	if event.is_action_pressed("pause_game"):
		get_viewport().set_input_as_handled()
		_on_back_pressed()


func _populate_resolutions() -> void:
	resolution_opt.clear()
	for r in Constants.RESOLUTION_OPTIONS:
		resolution_opt.add_item("%d × %d" % [r.x, r.y])


func _build_bindings_grid() -> void:
	for c in bindings_grid.get_children():
		c.queue_free()
	_binding_buttons.clear()

	for entry in REBINDABLE_ACTIONS:
		var lbl := Label.new()
		lbl.text = entry[0]
		lbl.add_theme_font_size_override("font_size", 13)
		bindings_grid.add_child(lbl)

		var b := Button.new()
		b.custom_minimum_size = Vector2(115, 30)
		b.add_theme_font_size_override("font_size", 13)
		var act_name: String = entry[1]
		b.pressed.connect(func():
			AudioManager.play_click()
			_rebinding_action = act_name
			_rebinding_btn = b
			b.text = "Press Key..."
		)
		bindings_grid.add_child(b)
		_binding_buttons[act_name] = b


func _sync_ui() -> void:
	_syncing = true
	master_slider.value = roundf(SettingsManager.master_volume * 100.0)
	music_slider.value = roundf(SettingsManager.music_volume * 100.0)
	sfx_slider.value = roundf(SettingsManager.sfx_volume * 100.0)
	master_val.text = "%d%%" % int(master_slider.value)
	music_val.text = "%d%%" % int(music_slider.value)
	sfx_val.text = "%d%%" % int(sfx_slider.value)
	fullscreen_check.button_pressed = SettingsManager.fullscreen
	shake_check.button_pressed = SettingsManager.screen_shake

	var sel_idx := 0
	for i in range(Constants.RESOLUTION_OPTIONS.size()):
		if Constants.RESOLUTION_OPTIONS[i] == SettingsManager.resolution:
			sel_idx = i
			break
	resolution_opt.selected = sel_idx
	_refresh_binding_labels()
	_syncing = false


func _refresh_binding_labels() -> void:
	for act_name in _binding_buttons:
		var b: Button = _binding_buttons[act_name]
		b.text = SettingsManager.get_action_primary_key_name(act_name)


func _on_slider_changed(which: String, val: float) -> void:
	master_val.text = "%d%%" % int(master_slider.value)
	music_val.text = "%d%%" % int(music_slider.value)
	sfx_val.text = "%d%%" % int(sfx_slider.value)
	if _syncing:
		return
	var lin := clampf(val / 100.0, 0.0, 1.0)
	match which:
		"master":
			SettingsManager.master_volume = lin
		"music":
			SettingsManager.music_volume = lin
		"sfx":
			SettingsManager.sfx_volume = lin
	SettingsManager.save_settings()


func _on_resolution_selected(idx: int) -> void:
	if _syncing or idx < 0 or idx >= Constants.RESOLUTION_OPTIONS.size():
		return
	AudioManager.play_click()
	SettingsManager.resolution = Constants.RESOLUTION_OPTIONS[idx]
	SettingsManager.save_settings()


func _on_back_pressed() -> void:
	AudioManager.play_click()
	SettingsManager.save_settings()
	SceneManager.go_to(SceneManager.get_settings_return_screen())
