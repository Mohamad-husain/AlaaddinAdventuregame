class_name CharacterVisuals
extends RefCounted
## Shared illustrated-sprite mapping for character previews and combat.

const ILLUSTRATED_ROOTS := [
	"res://assets/characters/"
]


static func is_illustrated(sheet_path: String) -> bool:
	for root in ILLUSTRATED_ROOTS:
		if sheet_path.begins_with(root):
			return true
	return false


static func base_faces_right(sheet_path: String) -> bool:
	# Jafar's illustrated art faces left; Aladdin, Genie, and Jasmine face right.
	return not sheet_path.contains("/jafar/")


static func build_frames(sheet_path: String, animation_layout: Array) -> SpriteFrames:
	if not is_illustrated(sheet_path):
		return null

	var character_dir := sheet_path.get_base_dir()
	var idle_frames: Array[String] = [character_dir.path_join("idle/idle_01.png")]
	var walk_frames: Array[String] = []
	for frame_index in range(1, 5):
		walk_frames.append(character_dir.path_join("walk/walk_%02d.png" % frame_index))
	var attack_frames: Array[String] = []
	for frame_index in range(1, 4):
		attack_frames.append(character_dir.path_join("attack/attack_%02d.png" % frame_index))
	var jump_frames: Array[String] = [character_dir.path_join("jump/jump_01.png")]
	var block_frames: Array[String] = [character_dir.path_join("block/block_01.png")]
	var defeat_frames: Array[String] = [character_dir.path_join("knockout/fallen_01.png")]
	if not ResourceLoader.exists(defeat_frames[0]):
		defeat_frames = block_frames

	var sf := SpriteFrames.new()
	if sf.has_animation("default"):
		sf.remove_animation("default")

	for entry in animation_layout:
		var animation_name: String = entry[0]
		var fps: float = entry[3]
		var should_loop: bool = entry[4]
		var sources := _frames_for_animation(animation_name, idle_frames, walk_frames, attack_frames, jump_frames, block_frames, defeat_frames)
		if sources.is_empty():
			continue
		sf.add_animation(animation_name)
		sf.set_animation_speed(animation_name, fps)
		sf.set_animation_loop(animation_name, should_loop)
		for source_path in sources:
			if not ResourceLoader.exists(source_path):
				push_error("Missing illustrated character frame: " + source_path)
				continue
			var texture := load(source_path) as Texture2D
			if texture != null:
				sf.add_frame(animation_name, texture)

	return sf


static func _frames_for_animation(animation_name: String, idle: Array[String], walk: Array[String], attack: Array[String], jump: Array[String], block: Array[String], defeat: Array[String]) -> Array[String]:
	match animation_name:
		"idle", "land", "recovery", "victory":
			return idle
		"walk_forward", "walk_backward", "dash":
			return walk
		"jump", "fall":
			return jump
		"light_attack", "heavy_attack", "special":
			return attack
		"crouch", "block", "hit":
			return block
		"defeat":
			return defeat
	return []

