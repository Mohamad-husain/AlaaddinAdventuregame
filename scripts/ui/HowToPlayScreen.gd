extends Control
## How To Play screen explaining controls (including laptop no-numpad bindings) and arcade combat rules.

@onready var btn_back: Button = %BtnBack


func _ready() -> void:
	btn_back.pressed.connect(func():
		AudioManager.play_click()
		SceneManager.go_to(Constants.ScreenId.MAIN_MENU)
	)
	call_deferred("_focus_back")


func _focus_back() -> void:
	if btn_back != null:
		btn_back.grab_focus()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause_game"):
		get_viewport().set_input_as_handled()
		SceneManager.go_to(Constants.ScreenId.MAIN_MENU)
