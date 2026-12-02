extends Control
## Animated Splash Screen transitioning cleanly to the Main Menu.

@onready var logo_panel: Control = %LogoPanel
@onready var loading_bar: ProgressBar = %LoadingBar
@onready var status_label: Label = %StatusLabel

var _skipped: bool = false


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		return
	AudioManager.play_bgm("bgm_menu")
	logo_panel.modulate.a = 0.0
	logo_panel.scale = Vector2(0.90, 0.90)
	logo_panel.pivot_offset = logo_panel.size * 0.5

	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(logo_panel, "modulate:a", 1.0, 0.55).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(logo_panel, "scale", Vector2.ONE, 0.55).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.chain().tween_property(loading_bar, "value", 100.0, 1.35).set_trans(Tween.TRANS_SINE)
	tw.chain().tween_callback(_finish_splash)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_confirm") or event.is_action_pressed("p1_confirm") or event.is_action_pressed("pause_game"):
		_finish_splash()
	elif event is InputEventMouseButton and event.pressed:
		_finish_splash()


func _finish_splash() -> void:
	if _skipped:
		return
	_skipped = true
	status_label.text = "Entering Agrabah..."
	SceneManager.go_to(Constants.ScreenId.MAIN_MENU)
