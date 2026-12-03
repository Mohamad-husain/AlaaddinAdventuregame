extends Control
## Match introduction screen. Keeps the existing selection and loading flow intact.

const ARENA_ASSET_ROOT := "res://assets/arenas"
const ARENA_DIRS := {
	"marketplace": "agrabah_marketplace",
	"palace": "royal_palace",
	"cave": "cave_of_wonders",
	"desert": "arabian_desert",
}

@onready var background: TextureRect = %BG
@onready var p1_sprite: AnimatedSprite2D = %P1Sprite
@onready var p1_name: Label = %P1Name
@onready var p2_sprite: AnimatedSprite2D = %P2Sprite
@onready var p2_name: Label = %P2Name
@onready var vs_label: Label = %VSLabel
@onready var arena_label: Label = %ArenaLabel
@onready var load_bar: ProgressBar = %LoadBar


func _ready() -> void:
	var c1 := GameManager.get_character(GameManager.p1_character_id)
	var c2 := GameManager.get_character(GameManager.p2_character_id)
	var arena := GameManager.get_arena(GameManager.selected_arena_id)

	if c1 != null:
		p1_name.text = c1.display_name.to_upper()
		_setup_fighter(p1_sprite, c1, true)
	if c2 != null:
		p2_name.text = c2.display_name.to_upper()
		_setup_fighter(p2_sprite, c2, false)

	if arena != null:
		arena_label.text = arena.display_name.to_upper()
		var arena_dir: String = ARENA_DIRS.get(arena.id, ARENA_DIRS["marketplace"])
		var arena_path := ARENA_ASSET_ROOT.path_join(arena_dir)
		var screen_background_path := arena_path.path_join("background_screen.png")
		var full_background_path := arena_path.path_join("background_full.png")
		var background_candidates := [screen_background_path, full_background_path]
		if arena.id == "palace":
			background_candidates.append(arena_path.path_join("background.png"))
		var background_path := ""
		for candidate_path in background_candidates:
			if ResourceLoader.exists(candidate_path):
				background_path = candidate_path
				break
		if not background_path.is_empty():
			background.texture = load(background_path) as Texture2D
		else:
			push_warning("VS loading background not found for arena: " + arena.id)

	if DisplayServer.get_name() == "headless":
		return
	_animate_intro()
	var loading_tween := create_tween()
	loading_tween.tween_property(load_bar, "value", 100.0, 1.35).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	loading_tween.tween_callback(func(): SceneManager.go_to(Constants.ScreenId.GAMEPLAY))


func _setup_fighter(sprite: AnimatedSprite2D, character: CharacterData, faces_right: bool) -> void:
	var sheet_path := character.sprite_sheet_path
	if not ResourceLoader.exists(sheet_path):
		return

	sprite.flip_h = faces_right != CharacterVisuals.base_faces_right(sheet_path)
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	var illustrated_frames := CharacterVisuals.build_frames(sheet_path, [["idle", 0, 1, 1.0, true]])
	if illustrated_frames != null:
		sprite.sprite_frames = illustrated_frames
	else:
		var texture := load(sheet_path) as Texture2D
		if texture == null:
			return
		var frames := SpriteFrames.new()
		if frames.has_animation("default"):
			frames.remove_animation("default")
		frames.add_animation("idle")
		frames.set_animation_loop("idle", true)
		var atlas := AtlasTexture.new()
		atlas.atlas = texture
		atlas.region = Rect2(0, 0, 64, 64)
		frames.add_frame("idle", atlas)
		sprite.sprite_frames = frames
	sprite.play("idle")


func _animate_intro() -> void:
	var p1_target := Vector2(350.0, 355.0)
	var p2_target := Vector2(930.0, 355.0)
	p1_sprite.position = p1_target + Vector2(-54.0, 0.0)
	p2_sprite.position = p2_target + Vector2(54.0, 0.0)
	p1_sprite.scale = Vector2(0.78, 0.78)
	p2_sprite.scale = Vector2(0.78, 0.78)
	p1_sprite.modulate.a = 0.0
	p2_sprite.modulate.a = 0.0

	vs_label.pivot_offset = vs_label.size * 0.5
	vs_label.scale = Vector2(0.55, 0.55)
	vs_label.modulate.a = 0.0

	var intro := create_tween().set_parallel(true)
	intro.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	intro.tween_property(p1_sprite, "position", p1_target, 0.58)
	intro.tween_property(p2_sprite, "position", p2_target, 0.58)
	intro.tween_property(p1_sprite, "modulate:a", 1.0, 0.45)
	intro.tween_property(p2_sprite, "modulate:a", 1.0, 0.45)
	intro.tween_property(p1_sprite, "scale", Vector2(0.84, 0.84), 0.58)
	intro.tween_property(p2_sprite, "scale", Vector2(0.84, 0.84), 0.58)
	intro.tween_property(vs_label, "scale", Vector2.ONE, 0.48).set_trans(Tween.TRANS_BACK)
	intro.tween_property(vs_label, "modulate:a", 1.0, 0.42)

