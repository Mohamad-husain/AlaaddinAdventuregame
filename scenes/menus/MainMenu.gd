extends Control
## Main Menu displaying all Phase 1 functional modes and screens with animated Arabian styling.

@onready var btn_play: Button = %BtnPlay
@onready var btn_genie: Button = %BtnGenie
@onready var btn_how_to_play: Button = %BtnHowToPlay
@onready var btn_settings: Button = %BtnSettings
@onready var btn_credits: Button = %BtnCredits
@onready var btn_exit: Button = %BtnExit
@onready var ai_badge_label: Label = %AIBadgeLabel
@onready var card_panel: Control = %MenuPanel
@onready var magic_particles: CPUParticles2D = %MagicParticles


func _ready() -> void:
	AudioManager.play_bgm("bgm_menu")
	_wire_button(btn_play, func(): SceneManager.go_to(Constants.ScreenId.CHAR_SELECT))
	_wire_button(btn_genie, func(): SceneManager.go_to(Constants.ScreenId.GENIE_AI))
	_wire_button(btn_how_to_play, func(): SceneManager.go_to(Constants.ScreenId.HOW_TO_PLAY))
	_wire_button(btn_settings, func(): SceneManager.open_settings(Constants.ScreenId.MAIN_MENU))
	_wire_button(btn_credits, func(): SceneManager.go_to(Constants.ScreenId.CREDITS))
	_wire_button(btn_exit, func(): get_tree().quit())

	_refresh_ai_badge()

	if DisplayServer.get_name() != "headless":
		magic_particles.emitting = true
		card_panel.modulate.a = 0.0
		var tw := create_tween()
		tw.tween_property(card_panel, "modulate:a", 1.0, 0.35)
		call_deferred("_focus_default")


func _focus_default() -> void:
	if btn_play != null and btn_play.is_inside_tree():
		btn_play.grab_focus()


func _refresh_ai_badge() -> void:
	if AIService != null and AIService.is_model_available():
		ai_badge_label.text = "Genie AI: Ready (Local Offline GGUF)"
		ai_badge_label.add_theme_color_override("font_color", Constants.COLOR_TURQUOISE_BRIGHT)
	else:
		ai_badge_label.text = "Genie AI: Offline FAQ Mode (Place .gguf in models/ for LLM)"
		ai_badge_label.add_theme_color_override("font_color", Constants.COLOR_GOLD_BRIGHT)


func _wire_button(btn: Button, action: Callable) -> void:
	btn.pivot_offset = btn.custom_minimum_size * 0.5
	btn.pressed.connect(func():
		AudioManager.play_click()
		action.call()
	)
	btn.mouse_entered.connect(func():
		AudioManager.play_hover()
		_animate_btn_scale(btn, 1.03)
	)
	btn.mouse_exited.connect(func(): _animate_btn_scale(btn, 1.0))
	btn.focus_entered.connect(func(): _animate_btn_scale(btn, 1.03))
	btn.focus_exited.connect(func(): _animate_btn_scale(btn, 1.0))


func _animate_btn_scale(btn: Button, target: float) -> void:
	if DisplayServer.get_name() == "headless":
		return
	btn.pivot_offset = btn.size * 0.5
	var tw := create_tween()
	tw.tween_property(btn, "scale", Vector2(target, target), 0.10).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
