extends Control
## Animated VS Match Loading Screen showcasing both fighters and the selected arena.

@onready var p1_portrait: TextureRect = %P1Portrait
@onready var p1_name: Label = %P1Name
@onready var p2_portrait: TextureRect = %P2Portrait
@onready var p2_name: Label = %P2Name
@onready var vs_label: Label = %VSLabel
@onready var arena_label: Label = %ArenaLabel
@onready var arena_preview: TextureRect = %ArenaPreview
@onready var load_bar: ProgressBar = %LoadBar


func _ready() -> void:
	var c1 := GameManager.get_character(GameManager.p1_character_id)
	var c2 := GameManager.get_character(GameManager.p2_character_id)
	var arena := GameManager.get_arena(GameManager.selected_arena_id)

	if c1 != null:
		p1_name.text = "PLAYER 1\n" + c1.display_name.to_upper()
		if ResourceLoader.exists(c1.portrait_path):
			p1_portrait.texture = load(c1.portrait_path)
	if c2 != null:
		p2_name.text = "PLAYER 2\n" + c2.display_name.to_upper()
		if ResourceLoader.exists(c2.portrait_path):
			p2_portrait.texture = load(c2.portrait_path)
	if arena != null:
		arena_label.text = "ARENA: " + arena.display_name.to_upper()
		if ResourceLoader.exists(arena.preview_path):
			arena_preview.texture = load(arena.preview_path)

	if DisplayServer.get_name() == "headless":
		return

	vs_label.scale = Vector2(0.4, 0.4)
	vs_label.pivot_offset = vs_label.size * 0.5
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(vs_label, "scale", Vector2(1.15, 1.15), 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(load_bar, "value", 100.0, 1.35).set_trans(Tween.TRANS_SINE)
	tw.chain().tween_callback(func(): SceneManager.go_to(Constants.ScreenId.GAMEPLAY))
