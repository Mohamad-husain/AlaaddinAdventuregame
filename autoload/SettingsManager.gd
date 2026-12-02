extends Node
## Persistent settings manager using ConfigFile (user://settings.cfg).
## Manages audio volumes, fullscreen/resolution, screen shake, AI model path, and InputMap bindings.

signal settings_changed

var settings_path: String = Constants.SETTINGS_PATH

var master_volume: float = 0.90
var music_volume: float = 0.70
var sfx_volume: float = 0.85
var fullscreen: bool = false
var resolution: Vector2i = Constants.DEFAULT_RESOLUTION
var screen_shake: bool = true
var custom_model_path: String = ""

# Default InputMap definitions (primary + laptop-friendly secondary keys)
const DEFAULT_ACTIONS: Dictionary = {
	# Player 1
	"p1_move_left": [KEY_A],
	"p1_move_right": [KEY_D],
	"p1_jump": [KEY_W],
	"p1_crouch": [KEY_S],
	"p1_light_attack": [KEY_F],
	"p1_heavy_attack": [KEY_G],
	"p1_block": [KEY_H],
	"p1_special": [KEY_R],
	"p1_dash": [KEY_SHIFT],
	"p1_confirm": [KEY_SPACE, KEY_E],
	# Player 2 (Numpad + Laptop-friendly UIO/JKL/Enter/Backslash alternatives)
	"p2_move_left": [KEY_LEFT],
	"p2_move_right": [KEY_RIGHT],
	"p2_jump": [KEY_UP],
	"p2_crouch": [KEY_DOWN],
	"p2_light_attack": [KEY_KP_1, KEY_J],
	"p2_heavy_attack": [KEY_KP_2, KEY_K],
	"p2_block": [KEY_KP_3, KEY_L],
	"p2_special": [KEY_KP_0, KEY_U],
	"p2_dash": [KEY_SLASH, KEY_O],
	"p2_confirm": [KEY_ENTER, KEY_KP_ENTER],
	# General
	"pause_game": [KEY_ESCAPE],
	"ui_confirm": [KEY_ENTER, KEY_KP_ENTER],
	"toggle_fullscreen": [KEY_F11],
}

var custom_bindings: Dictionary = {} # action_name -> int (primary keycode)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	load_settings()
	_ensure_input_map_actions()
	apply_settings()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_fullscreen"):
		fullscreen = not fullscreen
		save_settings()
		get_viewport().set_input_as_handled()


func load_settings() -> void:
	_apply_default_values()
	var cfg := ConfigFile.new()
	if cfg.load(settings_path) != OK:
		return

	master_volume = clampf(float(cfg.get_value("audio", "master_volume", 0.90)), 0.0, 1.0)
	music_volume = clampf(float(cfg.get_value("audio", "music_volume", 0.70)), 0.0, 1.0)
	sfx_volume = clampf(float(cfg.get_value("audio", "sfx_volume", 0.85)), 0.0, 1.0)
	fullscreen = bool(cfg.get_value("display", "fullscreen", false))
	var rw := int(cfg.get_value("display", "width", Constants.DEFAULT_RESOLUTION.x))
	var rh := int(cfg.get_value("display", "height", Constants.DEFAULT_RESOLUTION.y))
	resolution = Vector2i(clampi(rw, 640, 3840), clampi(rh, 360, 2160))
	screen_shake = bool(cfg.get_value("display", "screen_shake", true))
	custom_model_path = str(cfg.get_value("ai", "model_path", ""))

	for action_name in DEFAULT_ACTIONS:
		if cfg.has_section_key("controls", action_name):
			var kc := int(cfg.get_value("controls", action_name, 0))
			if kc > 0:
				custom_bindings[action_name] = kc


func _apply_default_values() -> void:
	master_volume = 0.90
	music_volume = 0.70
	sfx_volume = 0.85
	fullscreen = false
	resolution = Constants.DEFAULT_RESOLUTION
	screen_shake = true
	custom_model_path = ""
	custom_bindings.clear()


func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("audio", "master_volume", clampf(master_volume, 0.0, 1.0))
	cfg.set_value("audio", "music_volume", clampf(music_volume, 0.0, 1.0))
	cfg.set_value("audio", "sfx_volume", clampf(sfx_volume, 0.0, 1.0))
	cfg.set_value("display", "fullscreen", fullscreen)
	cfg.set_value("display", "width", resolution.x)
	cfg.set_value("display", "height", resolution.y)
	cfg.set_value("display", "screen_shake", screen_shake)
	cfg.set_value("ai", "model_path", custom_model_path)
	for action_name in custom_bindings:
		cfg.set_value("controls", action_name, int(custom_bindings[action_name]))
	cfg.save(settings_path)
	_ensure_input_map_actions()
	apply_settings()
	settings_changed.emit()


func reset_to_defaults() -> void:
	_apply_default_values()
	save_settings()


func apply_settings() -> void:
	_set_bus_linear("Master", master_volume)
	_set_bus_linear("Music", music_volume)
	_set_bus_linear("SFX", sfx_volume)
	Engine.max_fps = Constants.TARGET_FPS

	if DisplayServer.get_name() != "headless":
		var target_mode := DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED
		if DisplayServer.window_get_mode() != target_mode:
			DisplayServer.window_set_mode(target_mode)
		if not fullscreen:
			var cur_size := DisplayServer.window_get_size()
			if cur_size != resolution:
				DisplayServer.window_set_size(resolution)


func _set_bus_linear(bus_name: String, linear_vol: float) -> void:
	var idx := AudioServer.get_bus_index(bus_name)
	if idx == -1:
		return
	var clamped := clampf(linear_vol, 0.0, 1.0)
	AudioServer.set_bus_mute(idx, clamped <= 0.001)
	if clamped > 0.001:
		AudioServer.set_bus_volume_db(idx, linear_to_db(clamped))


func set_action_keycode(action_name: String, keycode: int) -> void:
	if not DEFAULT_ACTIONS.has(action_name):
		return
	custom_bindings[action_name] = keycode
	save_settings()


func get_action_primary_key_name(action_name: String) -> String:
	if custom_bindings.has(action_name):
		return OS.get_keycode_string(int(custom_bindings[action_name]))
	if InputMap.has_action(action_name):
		var evs := InputMap.action_get_events(action_name)
		for ev in evs:
			if ev is InputEventKey:
				return ev.as_text_keycode()
	return "Unbound"


func _ensure_input_map_actions() -> void:
	for action_name in DEFAULT_ACTIONS:
		if not InputMap.has_action(action_name):
			InputMap.add_action(action_name, 0.2)
		# Only replace events if custom override exists or action has no events
		var existing := InputMap.action_get_events(action_name)
		if custom_bindings.has(action_name) or existing.is_empty():
			InputMap.action_erase_events(action_name)
			var keys: Array = [int(custom_bindings[action_name])] if custom_bindings.has(action_name) else DEFAULT_ACTIONS[action_name]
			for kc in keys:
				var ev := InputEventKey.new()
				ev.keycode = int(kc) as Key
				# Right Shift specifically for p2_dash when primary, Left Shift for p1_dash
				if action_name == "p1_dash" and int(kc) == KEY_SHIFT:
					ev.location = KEY_LOCATION_LEFT
				elif action_name == "p2_dash" and int(kc) == KEY_SHIFT:
					ev.location = KEY_LOCATION_RIGHT
				InputMap.action_add_event(action_name, ev)
			if action_name == "p2_dash" and not custom_bindings.has(action_name):
				var rshift := InputEventKey.new()
				rshift.keycode = KEY_SHIFT
				rshift.location = KEY_LOCATION_RIGHT
				InputMap.action_add_event(action_name, rshift)
		_add_gamepad_defaults(action_name)


func _add_gamepad_defaults(action_name: String) -> void:
	# Bind optional controller 0 for P1 and controller 1 for P2 if not already present
	var existing := InputMap.action_get_events(action_name)
	for ev in existing:
		if ev is InputEventJoypadButton or ev is InputEventJoypadMotion:
			return
	var dev := -1
	var suffix := ""
	if action_name.begins_with("p1_"):
		dev = 0
		suffix = action_name.substr(3)
	elif action_name.begins_with("p2_"):
		dev = 1
		suffix = action_name.substr(3)
	else:
		return

	match suffix:
		"move_left":
			var b := InputEventJoypadButton.new()
			b.device = dev
			b.button_index = JOY_BUTTON_DPAD_LEFT
			InputMap.action_add_event(action_name, b)
			var m := InputEventJoypadMotion.new()
			m.device = dev
			m.axis = JOY_AXIS_LEFT_X
			m.axis_value = -1.0
			InputMap.action_add_event(action_name, m)
		"move_right":
			var b := InputEventJoypadButton.new()
			b.device = dev
			b.button_index = JOY_BUTTON_DPAD_RIGHT
			InputMap.action_add_event(action_name, b)
			var m := InputEventJoypadMotion.new()
			m.device = dev
			m.axis = JOY_AXIS_LEFT_X
			m.axis_value = 1.0
			InputMap.action_add_event(action_name, m)
		"jump":
			var b := InputEventJoypadButton.new()
			b.device = dev
			b.button_index = JOY_BUTTON_DPAD_UP
			InputMap.action_add_event(action_name, b)
		"crouch":
			var b := InputEventJoypadButton.new()
			b.device = dev
			b.button_index = JOY_BUTTON_DPAD_DOWN
			InputMap.action_add_event(action_name, b)
		"light_attack":
			var b := InputEventJoypadButton.new()
			b.device = dev
			b.button_index = JOY_BUTTON_X
			InputMap.action_add_event(action_name, b)
		"heavy_attack":
			var b := InputEventJoypadButton.new()
			b.device = dev
			b.button_index = JOY_BUTTON_Y
			InputMap.action_add_event(action_name, b)
		"block":
			var b := InputEventJoypadButton.new()
			b.device = dev
			b.button_index = JOY_BUTTON_B
			InputMap.action_add_event(action_name, b)
		"special":
			var b := InputEventJoypadButton.new()
			b.device = dev
			b.button_index = JOY_BUTTON_RIGHT_SHOULDER
			InputMap.action_add_event(action_name, b)
		"dash":
			var b := InputEventJoypadButton.new()
			b.device = dev
			b.button_index = JOY_BUTTON_LEFT_SHOULDER
			InputMap.action_add_event(action_name, b)
		"confirm":
			var b := InputEventJoypadButton.new()
			b.device = dev
			b.button_index = JOY_BUTTON_A
			InputMap.action_add_event(action_name, b)
