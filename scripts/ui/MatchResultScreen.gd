extends Control
## Post-match celebration using the selected arena and existing game menu assets.

const ARENA_ASSET_ROOT := "res://assets/arenas"
const ARENA_DIRS := {
	"marketplace": "agrabah_marketplace",
	"palace": "royal_palace",
	"cave": "cave_of_wonders",
	"desert": "arabian_desert",
}
const ARENA_ART_BAND_CENTER := 0.69
const ARENA_ART_BAND_HEIGHT := 0.30

@onready var background: TextureRect = $BG
@onready var winner_title: Label = %WinnerTitle
@onready var winner_name: Label = %WinnerName
@onready var score_label: Label = %ScoreLabel
@onready var victory_sprite: AnimatedSprite2D = %VictorySprite
@onready var btn_rematch: Button = %BtnRematch
@onready var btn_chars: Button = %BtnChars
@onready var btn_menu: Button = %BtnMenu

var _button_tweens: Dictionary = {}
var _sprite_base_scale := Vector2(0.62, 0.62)


func _ready() -> void:
	AudioManager.play_bgm("bgm_menu")
	_populate_summary()
	btn_rematch.pressed.connect(func():
		AudioManager.play_click()
		# GameManager selections and player_mode remain intact through VS_LOADING.
		if GameManager.player_mode == GameManager.PLAYER_MODE_NETWORK and NetworkManager.hosting:
			NetworkManager.begin_match(GameManager.p1_character_id, GameManager.p2_character_id, GameManager.selected_arena_id)
		SceneManager.go_to(Constants.ScreenId.VS_LOADING)
	)
	btn_chars.pressed.connect(func():
		AudioManager.play_click()
		if GameManager.player_mode == GameManager.PLAYER_MODE_NETWORK:
			NetworkManager.return_to_lobby()
		else:
			SceneManager.go_to(Constants.ScreenId.CHAR_SELECT)
	)
	btn_menu.pressed.connect(func():
		AudioManager.play_click()
		if GameManager.player_mode == GameManager.PLAYER_MODE_NETWORK:
			NetworkManager.close()
		SceneManager.go_to(Constants.ScreenId.MAIN_MENU)
	)
	if GameManager.player_mode == GameManager.PLAYER_MODE_NETWORK and not NetworkManager.hosting:
		btn_rematch.visible = false
		btn_chars.visible = false
		btn_menu.text = "LEAVE ROOM"
	for button in [btn_rematch, btn_chars, btn_menu]:
		_wire_button_feedback(button)
	call_deferred("_focus_default")
	call_deferred("_animate_entrance")


func _focus_default() -> void:
	if btn_rematch != null:
		btn_rematch.grab_focus()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause_game"):
		get_viewport().set_input_as_handled()
		if GameManager.player_mode == GameManager.PLAYER_MODE_NETWORK:
			NetworkManager.close()
		SceneManager.go_to(Constants.ScreenId.MAIN_MENU)


func _populate_summary() -> void:
	var summary: Dictionary = GameManager.last_match_summary
	var winner_pid := clampi(int(summary.get("winner_player_id", 1)), 1, 2)
	var default_winner_id := GameManager.p1_character_id if winner_pid == 1 else GameManager.p2_character_id
	var winner_character_id := str(summary.get("winner_character_id", default_winner_id))
	var winner_character := GameManager.get_character(winner_character_id)
	if winner_character == null:
		winner_character = GameManager.get_character(default_winner_id)

	if GameManager.player_mode == 1:
		winner_title.text = "VICTORY" if winner_pid == 1 else "DEFEAT"
	else:
		winner_title.text = "PLAYER %d WINS" % winner_pid
	if winner_character != null:
		winner_name.text = winner_character.display_name.to_upper()
		_play_victory_sprite(winner_character.sprite_sheet_path, winner_pid)
	else:
		winner_name.text = "WINNER"

	var p1_wins := int(summary.get("p1_wins", 0))
	var p2_wins := int(summary.get("p2_wins", 0))
	score_label.text = "%d  —  %d" % [p1_wins, p2_wins]

	var arena_id := str(summary.get("arena_id", GameManager.selected_arena_id))
	var arena_dir: String = ARENA_DIRS.get(arena_id, ARENA_DIRS["marketplace"])
	var arena_path := ARENA_ASSET_ROOT.path_join(arena_dir)
	var screen_background_path := arena_path.path_join("background_screen.png")
	var full_background_path := arena_path.path_join("background_full.png")
	var has_screen_background := ResourceLoader.exists(screen_background_path)
	var has_full_background := ResourceLoader.exists(full_background_path)
	var background_candidates := [screen_background_path, full_background_path]
	if arena_id == "palace":
		background_candidates.append(arena_path.path_join("background.png"))
	var background_path := ""
	for candidate_path in background_candidates:
		if ResourceLoader.exists(candidate_path):
			background_path = candidate_path
			break
	if not background_path.is_empty():
		background.texture = load(background_path) as Texture2D
		background.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		call_deferred("_frame_arena_art", arena_id, has_screen_background or has_full_background)


func _frame_arena_art(arena_id: String, is_full_background: bool) -> void:
	if background.texture == null:
		return
	# Palace and the updated arena art are already complete full-screen scenes.
	if arena_id == "palace" or is_full_background:
		background.position = Vector2.ZERO
		background.scale = Vector2.ONE
		return
	var image_size := background.texture.get_size()
	var viewport_size := get_viewport_rect().size
	if image_size.y <= 0.0 or viewport_size.y <= 0.0:
		return

	# The arena package uses a wide scenic strip centered in large dark sky/floor areas.
	# Zoom into that existing artwork so it fills the result screen without stretching it.
	var zoom := viewport_size.y / (image_size.y * ARENA_ART_BAND_HEIGHT)
	var art_center_y := image_size.y * ARENA_ART_BAND_CENTER
	var art_center_x := image_size.x * (0.68 if arena_id == "desert" else 0.5)
	background.pivot_offset = background.size * 0.5
	background.scale = Vector2.ONE * zoom
	background.position = Vector2(
		-(art_center_x - image_size.x * 0.5) * zoom,
		-(art_center_y - image_size.y * 0.5) * zoom
	)


func _play_victory_sprite(sheet_path: String, winner_pid: int) -> void:
	if not ResourceLoader.exists(sheet_path):
		return
	var should_face_right := winner_pid == 1
	var base_faces_right := CharacterVisuals.base_faces_right(sheet_path)
	victory_sprite.flip_h = should_face_right != base_faces_right

	var illustrated_frames := CharacterVisuals.build_frames(sheet_path, [["victory", 40, 1, 1.0, true]])
	if illustrated_frames != null:
		victory_sprite.sprite_frames = illustrated_frames
		_sprite_base_scale = Vector2(0.60, 0.60)
		victory_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	else:
		var texture := load(sheet_path) as Texture2D
		if texture == null:
			return
		var frames := SpriteFrames.new()
		if frames.has_animation("default"):
			frames.remove_animation("default")
		frames.add_animation("victory")
		frames.set_animation_speed("victory", 8.0)
		frames.set_animation_loop("victory", true)
		for cell in range(40, 44):
			var atlas := AtlasTexture.new()
			atlas.atlas = texture
			atlas.region = Rect2((cell % 8) * 64, (cell / 8) * 64, 64, 64)
			frames.add_frame("victory", atlas)
		victory_sprite.sprite_frames = frames
		_sprite_base_scale = Vector2(3.6, 3.6)
		victory_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

	victory_sprite.position = Vector2(640, 455)
	victory_sprite.scale = _sprite_base_scale
	victory_sprite.play("victory")


func _animate_entrance() -> void:
	score_label.pivot_offset = score_label.size * 0.5
	modulate.a = 0.0
	winner_name.modulate.a = 0.0
	score_label.modulate.a = 0.0
	score_label.scale = Vector2(0.94, 0.94)
	victory_sprite.modulate.a = 0.0
	victory_sprite.position.y += 24.0
	victory_sprite.scale = _sprite_base_scale * 0.94
	if DisplayServer.get_name() == "headless":
		modulate.a = 1.0
		winner_name.modulate.a = 1.0
		score_label.modulate.a = 1.0
		victory_sprite.modulate.a = 1.0
		victory_sprite.position.y -= 24.0
		victory_sprite.scale = _sprite_base_scale
		return

	var intro := create_tween().set_parallel(true)
	intro.tween_property(self, "modulate:a", 1.0, 0.32)
	intro.tween_property(winner_name, "modulate:a", 1.0, 0.3).set_delay(0.08)
	intro.tween_property(score_label, "modulate:a", 1.0, 0.32).set_delay(0.14)
	intro.tween_property(score_label, "scale", Vector2.ONE, 0.34).set_delay(0.12).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	intro.tween_property(victory_sprite, "modulate:a", 1.0, 0.4).set_delay(0.1)
	intro.tween_property(victory_sprite, "position:y", 455.0, 0.48).set_delay(0.08).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	intro.tween_property(victory_sprite, "scale", _sprite_base_scale, 0.42).set_delay(0.08).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	var breathing := create_tween().set_loops()
	breathing.tween_interval(0.52)
	breathing.tween_property(victory_sprite, "scale:y", _sprite_base_scale.y * 1.018, 1.55).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	breathing.tween_property(victory_sprite, "scale:y", _sprite_base_scale.y, 1.55).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func _wire_button_feedback(button: Button) -> void:
	button.pivot_offset = button.custom_minimum_size * 0.5
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.mouse_entered.connect(_tween_button_scale.bind(button, 1.025, 0.12))
	button.mouse_exited.connect(_tween_button_scale.bind(button, 1.0, 0.14))
	button.button_down.connect(_tween_button_scale.bind(button, 0.975, 0.07))
	button.button_up.connect(_tween_button_scale.bind(button, 1.015, 0.09))


func _tween_button_scale(button: Button, target_scale: float, duration: float) -> void:
	var key := button.get_instance_id()
	if _button_tweens.has(key):
		var previous: Tween = _button_tweens[key]
		if previous.is_running():
			previous.kill()
	var tween := create_tween()
	tween.tween_property(button, "scale", Vector2.ONE * target_scale, duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_button_tweens[key] = tween

