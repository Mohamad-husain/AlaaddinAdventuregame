extends Control
## Left-aligned main menu with mode and settings dialogs.

@onready var main_content: VBoxContainer = %MainContent
@onready var lantern: TextureRect = %LanternAccent
@onready var btn_play: Button = %BtnPlay
@onready var btn_genie: Button = %BtnGenie
@onready var btn_settings: Button = %BtnSettings
@onready var btn_exit: Button = %BtnExit
@onready var btn_credits: Button = %BtnCredits
@onready var modal_shade: ColorRect = %ModalShade
@onready var mode_dialog: PanelContainer = %ModeDialog
@onready var settings_dialog: PanelContainer = %SettingsDialog
@onready var btn_one_player: Button = %BtnOnePlayer
@onready var btn_two_players: Button = %BtnTwoPlayers
@onready var btn_online: Button = %BtnOnline
@onready var btn_mode_back: Button = %BtnModeBack
@onready var difficulty_dialog: PanelContainer = %DifficultyDialog
@onready var btn_easy: Button = %BtnEasy
@onready var btn_medium: Button = %BtnMedium
@onready var btn_hard: Button = %BtnHard
@onready var btn_difficulty_back: Button = %BtnDifficultyBack
@onready var btn_settings_open: Button = %BtnSettingsOpen
@onready var btn_how_to_play: Button = %BtnHowToPlay
@onready var btn_settings_back: Button = %BtnSettingsBack

var _motion_tweens: Dictionary = {}
var _active_dialog: String = ""
var _modal_return_button: Button


func _ready() -> void:
	AudioManager.play_bgm("bgm_menu")
	_wire_button(btn_play, _open_mode_dialog)
	_wire_button(btn_genie, func(): SceneManager.go_to(Constants.ScreenId.GENIE_AI))
	_wire_button(btn_settings, _open_settings_dialog)
	_wire_button(btn_exit, func(): GameManager.quit_game())
	_wire_button(btn_credits, func(): SceneManager.go_to(Constants.ScreenId.CREDITS))
	btn_one_player.tooltip_text = "Player 1 fights a computer-controlled opponent (offline combat AI)."
	_wire_button(btn_one_player, _open_difficulty_dialog)
	_wire_button(btn_two_players, func(): _start_mode(GameManager.PLAYER_MODE_LOCAL))
	_wire_button(btn_online, func(): SceneManager.go_to(Constants.ScreenId.NETWORK_LOBBY))
	_wire_button(btn_mode_back, _close_dialog)
	for entry in [[btn_easy, BotDifficulty.EASY, "%EasySubtitle"], [btn_medium, BotDifficulty.MEDIUM, "%MediumSubtitle"], [btn_hard, BotDifficulty.HARD, "%HardSubtitle"]]:
		var difficulty_id: String = entry[1]
		(get_node(entry[2]) as Label).text = BotDifficulty.DESCRIPTIONS[difficulty_id]
		_wire_button(entry[0], func(): _start_vs_ai(difficulty_id))
	_wire_button(btn_difficulty_back, _back_to_mode_dialog)
	_wire_button(btn_settings_open, func(): SceneManager.open_settings(Constants.ScreenId.MAIN_MENU))
	_wire_button(btn_how_to_play, func(): SceneManager.go_to(Constants.ScreenId.HOW_TO_PLAY))
	_wire_button(btn_settings_back, _close_dialog)
	call_deferred("_animate_entrance")
	call_deferred("_focus_default")
	_start_lantern_sway()


func _focus_default() -> void:
	if btn_play != null and btn_play.is_inside_tree():
		btn_play.grab_focus()


func _wire_button(button: Button, action: Callable) -> void:
	button.pressed.connect(func():
		AudioManager.play_click()
		_pulse_button(button)
		action.call()
	)
	button.mouse_entered.connect(func():
		AudioManager.play_hover()
		_tween_button_scale(button, 1.018)
	)
	button.mouse_exited.connect(func(): _tween_button_scale(button, 1.0))
	button.focus_entered.connect(func(): _tween_button_scale(button, 1.018))
	button.focus_exited.connect(func(): _tween_button_scale(button, 1.0))


func _open_mode_dialog() -> void:
	_show_dialog(mode_dialog, "mode", btn_one_player)


func _open_difficulty_dialog() -> void:
	mode_dialog.visible = false
	var focus_button := btn_medium
	match GameManager.ai_difficulty:
		BotDifficulty.EASY:
			focus_button = btn_easy
		BotDifficulty.HARD:
			focus_button = btn_hard
	_show_dialog(difficulty_dialog, "difficulty", focus_button)


func _back_to_mode_dialog() -> void:
	difficulty_dialog.visible = false
	_show_dialog(mode_dialog, "mode", btn_one_player)


func _start_vs_ai(difficulty_id: String) -> void:
	GameManager.set_ai_difficulty(difficulty_id)
	_start_mode(GameManager.PLAYER_MODE_SINGLE)


func _open_settings_dialog() -> void:
	_show_dialog(settings_dialog, "settings", btn_settings_open)


func _show_dialog(dialog: Control, dialog_id: String, first_button: Button) -> void:
	_active_dialog = dialog_id
	_modal_return_button = btn_settings if dialog_id == "settings" else btn_play
	modal_shade.visible = true
	dialog.visible = true
	dialog.modulate.a = 0.0
	dialog.scale = Vector2(0.97, 0.97)
	dialog.pivot_offset = dialog.size * 0.5
	modal_shade.modulate.a = 0.0
	var tween := create_tween().set_parallel(true)
	tween.tween_property(modal_shade, "modulate:a", 1.0, 0.16)
	tween.tween_property(dialog, "modulate:a", 1.0, 0.18)
	tween.tween_property(dialog, "scale", Vector2.ONE, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	first_button.grab_focus()


func _close_dialog() -> void:
	if _active_dialog.is_empty():
		return
	_active_dialog = ""
	mode_dialog.visible = false
	difficulty_dialog.visible = false
	settings_dialog.visible = false
	modal_shade.visible = false
	if is_instance_valid(_modal_return_button):
		_modal_return_button.grab_focus()


func _start_mode(player_count: int) -> void:
	GameManager.player_mode = player_count
	_active_dialog = ""
	SceneManager.go_to(Constants.ScreenId.CHAR_SELECT)


func _animate_entrance() -> void:
	if DisplayServer.get_name() == "headless" or not is_instance_valid(main_content):
		return
	var target_position := main_content.position
	main_content.modulate.a = 0.0
	main_content.position = target_position + Vector2(-18.0, 0.0)
	var tween := create_tween().set_parallel(true)
	tween.tween_property(main_content, "position", target_position, 0.42).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(main_content, "modulate:a", 1.0, 0.30)


func _start_lantern_sway() -> void:
	if DisplayServer.get_name() == "headless" or not is_instance_valid(lantern):
		return
	lantern.pivot_offset = Vector2(lantern.size.x * 0.5, 4.0)
	var tween := create_tween().set_loops()
	tween.tween_property(lantern, "rotation", 0.022, 2.1).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(lantern, "rotation", -0.022, 2.1).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	var bob := create_tween().set_loops()
	bob.tween_property(lantern, "position:y", lantern.position.y + 2.0, 2.4).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	bob.tween_property(lantern, "position:y", lantern.position.y - 2.0, 2.4).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func _tween_button_scale(button: Button, target: float) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var key := button.get_instance_id()
	if _motion_tweens.has(key) and is_instance_valid(_motion_tweens[key]):
		_motion_tweens[key].kill()
	button.pivot_offset = button.size * 0.5
	var tween := create_tween()
	_motion_tweens[key] = tween
	tween.tween_property(button, "scale", Vector2.ONE * target, 0.12).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


func _pulse_button(button: Button) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var key := button.get_instance_id()
	if _motion_tweens.has(key) and is_instance_valid(_motion_tweens[key]):
		_motion_tweens[key].kill()
	button.pivot_offset = button.size * 0.5
	var tween := create_tween()
	_motion_tweens[key] = tween
	tween.tween_property(button, "scale", Vector2(0.985, 0.985), 0.06).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(button, "scale", Vector2.ONE, 0.12).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


func _unhandled_input(event: InputEvent) -> void:
	if not _active_dialog.is_empty() and (event.is_action_pressed("pause_game") or event.is_action_pressed("ui_cancel")):
		get_viewport().set_input_as_handled()
		if _active_dialog == "difficulty":
			_back_to_mode_dialog()
		else:
			_close_dialog()
