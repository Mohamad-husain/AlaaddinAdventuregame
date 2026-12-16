extends Node
## Centralized screen & scene transition manager with smooth fade transitions.

signal screen_changed(screen_id: Constants.ScreenId)

var current_screen: Constants.ScreenId = Constants.ScreenId.SPLASH
var _overlay_layer: CanvasLayer
var _fade_rect: ColorRect
var _transitioning: bool = false

const SCREEN_SCENES: Dictionary = {
	Constants.ScreenId.SPLASH: "res://scenes/menus/SplashScreen.tscn",
	Constants.ScreenId.MAIN_MENU: "res://scenes/menus/MainMenu.tscn",
	Constants.ScreenId.NETWORK_LOBBY: "res://scenes/menus/NetworkLobby.tscn",
	Constants.ScreenId.CHAR_SELECT: "res://scenes/menus/CharacterSelect.tscn",
	Constants.ScreenId.ARENA_SELECT: "res://scenes/menus/ArenaSelect.tscn",
	Constants.ScreenId.VS_LOADING: "res://scenes/menus/VSLoadingScreen.tscn",
	Constants.ScreenId.GAMEPLAY: "res://scenes/gameplay/BattleScene.tscn",
	Constants.ScreenId.MATCH_RESULT: "res://scenes/menus/MatchResultScreen.tscn",
	Constants.ScreenId.GENIE_AI: "res://scenes/ai/GenieAssistant.tscn",
	Constants.ScreenId.HOW_TO_PLAY: "res://scenes/menus/HowToPlayScreen.tscn",
	Constants.ScreenId.SETTINGS: "res://scenes/menus/SettingsScreen.tscn",
	Constants.ScreenId.CREDITS: "res://scenes/menus/CreditsScreen.tscn",
}

var _settings_return_screen: Constants.ScreenId = Constants.ScreenId.MAIN_MENU


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_setup_fade_overlay()


func _setup_fade_overlay() -> void:
	_overlay_layer = CanvasLayer.new()
	_overlay_layer.layer = 100
	add_child(_overlay_layer)

	_fade_rect = ColorRect.new()
	_fade_rect.color = Color(0.04, 0.06, 0.13, 1.0)
	_fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade_rect.modulate.a = 0.0
	_fade_rect.visible = false
	_overlay_layer.add_child(_fade_rect)


func go_to(screen_id: Constants.ScreenId, fade_duration: float = 0.18) -> void:
	if _transitioning:
		return
	var scene_path: String = str(SCREEN_SCENES.get(screen_id, ""))
	if scene_path.is_empty():
		push_error("SceneManager: unknown screen_id %d" % int(screen_id))
		return

	get_tree().paused = false
	if DisplayServer.get_name() == "headless" or fade_duration <= 0.0:
		_switch_scene_immediate(screen_id, scene_path)
		return

	_transitioning = true
	_fade_rect.visible = true
	_fade_rect.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(_fade_rect, "modulate:a", 1.0, fade_duration)
	tw.tween_callback(func(): _switch_scene_immediate(screen_id, scene_path))
	tw.tween_property(_fade_rect, "modulate:a", 0.0, fade_duration)
	tw.tween_callback(func():
		_fade_rect.visible = false
		_transitioning = false
	)


func _switch_scene_immediate(screen_id: Constants.ScreenId, scene_path: String) -> void:
	current_screen = screen_id
	var err := get_tree().change_scene_to_file(scene_path)
	if err != OK:
		push_error("SceneManager: failed to change scene to %s (err=%d)" % [scene_path, err])
		return
	screen_changed.emit(screen_id)


func open_settings(return_to: Constants.ScreenId = Constants.ScreenId.MAIN_MENU) -> void:
	_settings_return_screen = return_to
	go_to(Constants.ScreenId.SETTINGS)


func get_settings_return_screen() -> Constants.ScreenId:
	return _settings_return_screen
