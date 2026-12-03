extends Control
## Pause overlay for active matches with Resume, Restart, inline Settings, and Main Menu.

signal resume_requested
signal restart_requested
signal main_menu_requested

@onready var main_box: VBoxContainer = %MainPauseBox
@onready var settings_box: VBoxContainer = %InlineSettingsBox
@onready var btn_resume: Button = %BtnResume
@onready var btn_restart: Button = %BtnRestart
@onready var btn_settings: Button = %BtnSettings
@onready var btn_menu: Button = %BtnMainMenu
@onready var btn_settings_back: Button = %BtnSettingsBack

@onready var master_slider: HSlider = %MasterSlider
@onready var music_slider: HSlider = %MusicSlider
@onready var sfx_slider: HSlider = %SfxSlider
@onready var shake_check: CheckButton = %ShakeCheck
@onready var fullscreen_check: CheckButton = %FullscreenCheck

var _syncing: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_WHEN_PAUSED
	btn_resume.pressed.connect(func():
		AudioManager.play_click()
		resume_requested.emit()
	)
	btn_restart.pressed.connect(func():
		AudioManager.play_click()
		restart_requested.emit()
	)
	btn_settings.pressed.connect(func():
		AudioManager.play_click()
		_open_inline_settings()
	)
	btn_menu.pressed.connect(func():
		AudioManager.play_click()
		main_menu_requested.emit()
	)
	btn_settings_back.pressed.connect(func():
		AudioManager.play_click()
		settings_box.visible = false
		main_box.visible = true
		btn_resume.grab_focus()
	)

	master_slider.value_changed.connect(func(v): _on_vol_changed("master", v))
	music_slider.value_changed.connect(func(v): _on_vol_changed("music", v))
	sfx_slider.value_changed.connect(func(v): _on_vol_changed("sfx", v))
	shake_check.toggled.connect(func(on):
		if not _syncing:
			SettingsManager.screen_shake = on
			SettingsManager.save_settings()
	)
	fullscreen_check.toggled.connect(func(on):
		if not _syncing:
			SettingsManager.fullscreen = on
			SettingsManager.save_settings()
	)


func open_pause() -> void:
	visible = true
	main_box.visible = true
	settings_box.visible = false
	call_deferred("_focus_resume")


func open_settings() -> void:
	visible = true
	_open_inline_settings()


func _focus_resume() -> void:
	if visible and btn_resume != null:
		btn_resume.grab_focus()


func _open_inline_settings() -> void:
	_syncing = true
	master_slider.value = roundf(SettingsManager.master_volume * 100.0)
	music_slider.value = roundf(SettingsManager.music_volume * 100.0)
	sfx_slider.value = roundf(SettingsManager.sfx_volume * 100.0)
	shake_check.button_pressed = SettingsManager.screen_shake
	fullscreen_check.button_pressed = SettingsManager.fullscreen
	_syncing = false
	main_box.visible = false
	settings_box.visible = true
	btn_settings_back.grab_focus()


func _on_vol_changed(which: String, val: float) -> void:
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
