class_name NetworkInputController
extends FighterInputController
## Host-side input source for the guest's fighter.

var latest: Dictionary = FighterInputController.empty_snapshot()


func receive(snapshot: Dictionary) -> void:
	latest = snapshot.duplicate()


func _sample_input() -> Dictionary:
	var result := latest.duplicate()
	for key in ["jump_pressed", "light_pressed", "heavy_pressed", "special_pressed", "dash_pressed"]:
		latest[key] = false
	return result
