extends Control
## Animated Splash Screen transitioning cleanly to the Main Menu.

@onready var logo_panel: Control = %LogoPanel
@onready var lamp_icon: TextureRect = %LampIcon
@onready var loading_bar: ProgressBar = %LoadingBar

var _skipped: bool = false


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		return
	AudioManager.play_bgm("bgm_menu")
	call_deferred("_animate_splash")


func _animate_splash() -> void:
	logo_panel.modulate.a = 0.0
	logo_panel.scale = Vector2(0.98, 0.98)
	logo_panel.pivot_offset = logo_panel.size * 0.5

	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(logo_panel, "modulate:a", 1.0, 0.55).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(logo_panel, "scale", Vector2.ONE, 0.55).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.chain().tween_property(loading_bar, "value", 100.0, 1.35).set_trans(Tween.TRANS_SINE)
	tw.chain().tween_callback(_finish_splash)
	_start_lamp_float()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_confirm") or event.is_action_pressed("p1_confirm") or event.is_action_pressed("pause_game"):
		_finish_splash()
	elif event is InputEventMouseButton and event.pressed:
		_finish_splash()


func _finish_splash() -> void:
	if _skipped:
		return
	_skipped = true
	SceneManager.go_to(Constants.ScreenId.MAIN_MENU, 0.28)


func _start_lamp_float() -> void:
	if DisplayServer.get_name() == "headless" or not is_instance_valid(lamp_icon):
		return
	var rest_y := lamp_icon.position.y
	var tween := create_tween().set_loops()
	tween.tween_property(lamp_icon, "position:y", rest_y - 3.0, 1.25).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(lamp_icon, "position:y", rest_y + 3.0, 1.25).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
