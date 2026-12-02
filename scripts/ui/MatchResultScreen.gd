extends Control
## Post-match victory screen displaying winner portrait, victory animation, round history, stats, and rematch actions.

@onready var winner_title: Label = %WinnerTitle
@onready var winner_portrait: TextureRect = %WinnerPortrait
@onready var victory_sprite: AnimatedSprite2D = %VictorySprite
@onready var round_results_lbl: Label = %RoundResultsLabel
@onready var duration_lbl: Label = %DurationLabel
@onready var stats_lbl: Label = %StatsLabel

@onready var btn_rematch: Button = %BtnRematch
@onready var btn_chars: Button = %BtnChars
@onready var btn_arena: Button = %BtnArena
@onready var btn_menu: Button = %BtnMenu


func _ready() -> void:
	AudioManager.play_bgm("bgm_menu")
	_populate_summary()

	btn_rematch.pressed.connect(func():
		AudioManager.play_click()
		SceneManager.go_to(Constants.ScreenId.VS_LOADING)
	)
	btn_chars.pressed.connect(func():
		AudioManager.play_click()
		SceneManager.go_to(Constants.ScreenId.CHAR_SELECT)
	)
	btn_arena.pressed.connect(func():
		AudioManager.play_click()
		SceneManager.go_to(Constants.ScreenId.ARENA_SELECT)
	)
	btn_menu.pressed.connect(func():
		AudioManager.play_click()
		SceneManager.go_to(Constants.ScreenId.MAIN_MENU)
	)
	call_deferred("_focus_default")


func _focus_default() -> void:
	if btn_rematch != null:
		btn_rematch.grab_focus()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause_game"):
		get_viewport().set_input_as_handled()
		SceneManager.go_to(Constants.ScreenId.MAIN_MENU)


func _populate_summary() -> void:
	var s := GameManager.last_match_summary
	var win_pid := int(s.get("winner_player_id", 1))
	var win_cid := str(s.get("winner_character_id", GameManager.p1_character_id))
	var ch := GameManager.get_character(win_cid)

	if ch != null:
		winner_title.text = "PLAYER %d WINS! — %s" % [win_pid, ch.display_name.to_upper()]
		if ResourceLoader.exists(ch.portrait_path):
			winner_portrait.texture = load(ch.portrait_path)
		_play_victory_sprite(ch.sprite_sheet_path)
	else:
		winner_title.text = "PLAYER %d WINS!" % win_pid

	var p1w := int(s.get("p1_wins", 0))
	var p2w := int(s.get("p2_wins", 0))
	var dur := float(s.get("duration_seconds", 0.0))
	duration_lbl.text = "Final Score: P1 %d – %d P2   |   Match Duration: %.1fs" % [p1w, p2w, dur]

	var lines: PackedStringArray = []
	for r in s.get("round_history", []):
		var rw := int(r.get("winner", 0))
		var rtxt := "Draw" if rw == 0 else ("Player %d" % rw)
		lines.append("Round %d: %s (%s) — P1 HP: %d | P2 HP: %d" % [
			int(r.get("round", 1)),
			rtxt,
			str(r.get("reason", "")),
			int(r.get("p1_hp", 0)),
			int(r.get("p2_hp", 0)),
		])
	round_results_lbl.text = "\n".join(lines) if not lines.is_empty() else "Match completed."

	var st1: Dictionary = s.get("p1_stats", {})
	var st2: Dictionary = s.get("p2_stats", {})
	stats_lbl.text = "P1 Stats — Damage: %d  |  Hits: %d  |  Max Combo: %d  |  Blocks: %d  |  Specials: %d\nP2 Stats — Damage: %d  |  Hits: %d  |  Max Combo: %d  |  Blocks: %d  |  Specials: %d" % [
		int(st1.get("damage_dealt", 0)),
		int(st1.get("hits_landed", 0)),
		int(st1.get("max_combo", 0)),
		int(st1.get("blocks", 0)),
		int(st1.get("specials_used", 0)),
		int(st2.get("damage_dealt", 0)),
		int(st2.get("hits_landed", 0)),
		int(st2.get("max_combo", 0)),
		int(st2.get("blocks", 0)),
		int(st2.get("specials_used", 0)),
	]


func _play_victory_sprite(sheet_path: String) -> void:
	if victory_sprite == null or not ResourceLoader.exists(sheet_path):
		return
	var tex: Texture2D = load(sheet_path)
	var sf := SpriteFrames.new()
	if sf.has_animation("default"):
		sf.remove_animation("default")
	sf.add_animation("victory")
	sf.set_animation_speed("victory", 8.0)
	sf.set_animation_loop("victory", true)
	for i in range(4):
		var cell := 40 + i
		var atlas := AtlasTexture.new()
		atlas.atlas = tex
		atlas.region = Rect2((cell % 8) * 64, (cell / 8) * 64, 64, 64)
		sf.add_frame("victory", atlas)
	victory_sprite.sprite_frames = sf
	victory_sprite.play("victory")
