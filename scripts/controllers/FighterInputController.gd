class_name FighterInputController
extends Node
## Abstract input provider separating control source (local keyboard/gamepad, future bot, future network)
## from Fighter gameplay logic.

@export var player_id: int = 1
@export var enabled: bool = true


func set_enabled(value: bool) -> void:
	enabled = value


func get_input_snapshot() -> Dictionary:
	if not enabled:
		return empty_snapshot()
	return _sample_input()


func _sample_input() -> Dictionary:
	return empty_snapshot()


static func empty_snapshot() -> Dictionary:
	return {
		"move_axis": 0.0,
		"jump_pressed": false,
		"crouch_held": false,
		"light_pressed": false,
		"heavy_pressed": false,
		"block_held": false,
		"special_pressed": false,
		"dash_pressed": false,
	}
