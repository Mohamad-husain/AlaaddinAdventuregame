extends Node2D
## Visual burst & floating text feedback for hits, blocks, and combos.

@onready var sprite: Sprite2D = $Sprite2D
@onready var particles: CPUParticles2D = $Particles
@onready var popup_label: Label = $PopupLabel


func setup(frame_idx: int, label_text: String = "", tint: Color = Color.WHITE) -> void:
	if sprite != null:
		sprite.frame = clampi(frame_idx, 0, 3)
		sprite.modulate = tint
	if particles != null:
		particles.color = tint
		if DisplayServer.get_name() != "headless":
			particles.emitting = true
	if popup_label != null:
		popup_label.text = label_text
		popup_label.visible = not label_text.is_empty()
		popup_label.add_theme_color_override("font_color", tint)


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		queue_free()
		return
	scale = Vector2(0.7, 0.7)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(self, "scale", Vector2(1.45, 1.45), 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(sprite, "modulate:a", 0.0, 0.24).set_delay(0.06)
	if popup_label != null:
		tw.tween_property(popup_label, "position:y", popup_label.position.y - 36.0, 0.45)
		tw.tween_property(popup_label, "modulate:a", 0.0, 0.45)
	tw.chain().tween_callback(queue_free)
