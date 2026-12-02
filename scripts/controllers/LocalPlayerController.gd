class_name LocalPlayerController
extends FighterInputController
## Reads independent InputMap actions (p1_ or p2_ prefix) for shared-screen local 1 VS 1.

@export var action_prefix: String = "p1_"


func configure(pid: int) -> void:
	player_id = pid
	action_prefix = "p1_" if pid == 1 else "p2_"


func _sample_input() -> Dictionary:
	var left := Input.is_action_pressed(action_prefix + "move_left")
	var right := Input.is_action_pressed(action_prefix + "move_right")
	var axis := 0.0
	if left and not right:
		axis = -1.0
	elif right and not left:
		axis = 1.0

	return {
		"move_axis": axis,
		"jump_pressed": Input.is_action_just_pressed(action_prefix + "jump"),
		"crouch_held": Input.is_action_pressed(action_prefix + "crouch"),
		"light_pressed": Input.is_action_just_pressed(action_prefix + "light_attack"),
		"heavy_pressed": Input.is_action_just_pressed(action_prefix + "heavy_attack"),
		"block_held": Input.is_action_pressed(action_prefix + "block"),
		"special_pressed": Input.is_action_just_pressed(action_prefix + "special"),
		"dash_pressed": Input.is_action_just_pressed(action_prefix + "dash"),
	}
