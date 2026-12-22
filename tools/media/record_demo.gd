extends SceneTree
## Drives the real game scenes for the landing-page videos. Nothing here is shipped (tools/ is
## excluded from exports) and no gameplay code is changed: the script only instantiates the
## game's own scenes and, for Player 1, attaches the game's own BotController so the footage is
## real engine gameplay without a human at the keyboard. Captions say so on screen.
##
## Gameplay (Godot Movie Maker, fixed 30 fps, game audio included):
##   godot --path . --write-movie out.avi --fixed-fps 30 --script res://tools/media/record_demo.gd -- --mode=gameplay --no-model-download
## AI demo (Movie Maker as well, but capped at 30 real fps so the local model's response
## speed in the video matches real time; needs the verified local model to be installed):
##   godot --path . --write-movie ai.avi --fixed-fps 30 --script res://tools/media/record_demo.gd -- --mode=ai --no-model-download

const BATTLE_SCENE := "res://scenes/gameplay/BattleScene.tscn"
const FONT_PATH := "res://assets/fonts/Skranji-Bold.tres"

var mode := "gameplay"
var _caption: Label
var _panel: PanelContainer
var _watch_bot: Node
var _bot_script: GDScript
var _bot_prefix := ""

## Player-friendly names for BotController.BotState, shown live during the CPU segment.
const BOT_ACTIONS := {
	"IDLE": "Watching", "APPROACH": "Closing in", "SPACING": "Finding range",
	"RETREAT": "Backing off", "ATTACK": "Attacking", "BLOCK": "Blocking",
	"EVADE": "Evading", "JUMP": "Jumping", "CROUCH": "Ducking", "RECOVER": "Recovering",
}


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--mode="):
			mode = a.substr(7)
	_run.call_deferred()


func _process(_delta: float) -> bool:
	if not _bot_prefix.is_empty() and is_instance_valid(_watch_bot) and _watch_bot.fighter != null:
		var states: Dictionary = _bot_script.get_script_constant_map()["BotState"]
		var action: String = BOT_ACTIONS.get(str(states.find_key(_watch_bot.bot_state)), "")
		_caption.text = "%s:  %s" % [_bot_prefix, action]
	return false


# --- helpers -------------------------------------------------------------------------------

func _frames(n: int) -> void:
	for _i in n:
		await process_frame


func _seconds(s: float) -> void:
	if mode == "gameplay":
		await _frames(int(s * 30.0))
	else:
		await create_timer(s).timeout


## One compact caption line. "bottom" sits on the floor strip / between the menu buttons;
## "top" sits in the Genie screen's title bar between BACK and CLEAR CHAT. Both spots were
## checked on recorded frames so the caption never covers chat, inputs, buttons or health bars.
func _make_overlay() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 120
	root.add_child(layer)
	_panel = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.09, 0.03, 0.14, 0.86)
	sb.border_color = Color(0.95, 0.72, 0.3)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(18)
	sb.content_margin_left = 22; sb.content_margin_right = 22
	sb.content_margin_top = 4; sb.content_margin_bottom = 6
	_panel.add_theme_stylebox_override("panel", sb)
	_panel.anchor_left = 0.5; _panel.anchor_right = 0.5
	_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	layer.add_child(_panel)
	_caption = Label.new()
	_caption.add_theme_font_override("font", load(FONT_PATH))
	_caption.add_theme_font_size_override("font_size", 22)
	_caption.add_theme_color_override("font_color", Color(1.0, 0.84, 0.46))
	_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_panel.add_child(_caption)
	_panel.visible = false


func _say(text: String, where: String = "bottom") -> void:
	_bot_prefix = ""
	_caption.text = text
	_panel.visible = not text.is_empty()
	_panel.size = Vector2.ZERO
	if where == "top":
		_panel.anchor_top = 0.0; _panel.anchor_bottom = 0.0
		_panel.grow_vertical = Control.GROW_DIRECTION_END
		_panel.offset_top = 14; _panel.offset_bottom = 14
	else:
		_panel.anchor_top = 1.0; _panel.anchor_bottom = 1.0
		_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
		_panel.offset_top = -8; _panel.offset_bottom = -8
	_panel.offset_left = 0; _panel.offset_right = 0


func _show(scene_path: String) -> Node:
	paused = false
	if current_scene:
		current_scene.queue_free()
	await process_frame
	var node: Node = load(scene_path).instantiate()
	root.add_child(node)
	current_scene = node
	return node


## Starts a Player VS AI battle with the game's own scene. Player 1 is driven by a second
## BotController (automated input), Player 2 by the CPU opponent at `cpu_difficulty`.
func _battle(p2: String, arena: String, cpu_difficulty: String, p1_difficulty: String, seed_value: int) -> Node:
	var gm := root.get_node("/root/GameManager")
	gm.player_mode = gm.PLAYER_MODE_SINGLE
	gm.set_ai_difficulty(cpu_difficulty)
	gm.set_selected_characters("aladdin", p2)
	gm.set_selected_arena(arena)
	var b := await _show(BATTLE_SCENE)
	b.set("auto_navigate_on_match_end", false)
	await process_frame
	var cpu: Node = b.p2_fighter.input_controller
	cpu.configure_bot(2, cpu_difficulty, seed_value)
	var old: Node = b.p1_fighter.input_controller
	var auto: Node = _bot_script.new()
	auto.name = "AutoPlayer1"
	auto.configure_bot(1, p1_difficulty, seed_value + 101)
	auto.projectile_root = b.fx_holder
	auto.hazard_rects = b.arena_holder.get_child(b.arena_holder.get_child_count() - 1).hazard_rects
	b.p1_fighter.input_controller = auto
	b.p1_fighter.add_child(auto)
	old.queue_free()
	return b


func _type(input: LineEdit, text: String) -> void:
	input.text = ""
	for ch in text:
		input.text += ch
		input.caret_column = input.text.length()
		await create_timer(0.045).timeout


func _ask(genie: Node, question: String, max_wait: float, hold: float = 5.5) -> void:
	await _type(genie.prompt_input, question)
	await create_timer(0.5).timeout
	var ai := root.get_node("/root/AIService")
	var done := [false]
	var cb := func(_rid: int, _resp: Dictionary): done[0] = true
	ai.request_completed.connect(cb)
	genie.btn_send.pressed.emit()
	var t := 0.0
	while not done[0] and t < max_wait:
		await create_timer(0.1).timeout
		t += 0.1
	ai.request_completed.disconnect(cb)
	await create_timer(hold).timeout


# --- sequences -----------------------------------------------------------------------------

func _run() -> void:
	_bot_script = load("res://scripts/controllers/BotController.gd")
	DisplayServer.window_set_size(Vector2i(1280, 720))
	if mode == "ai":
		# Movie Maker renders faster than real time; cap at 30 fps so video time matches real
		# time and the local model's response speed is shown truthfully.
		Engine.max_fps = 30
	_make_overlay()
	if mode == "ai":
		await _ai_demo()
	else:
		await _gameplay()
	print("RECORDING DONE")
	quit(0)


func _gameplay() -> void:
	var gm := root.get_node("/root/GameManager")
	gm.player_mode = gm.PLAYER_MODE_SINGLE
	await _show("res://scenes/menus/MainMenu.tscn")
	_say("Gameplay showcase - both fighters are AI-controlled")
	await _seconds(5.0)
	await _show("res://scenes/menus/CharacterSelect.tscn")
	_say("Four fighters, each with a unique special ability")
	await _seconds(4.0)
	await _show("res://scenes/menus/ArenaSelect.tscn")
	_say("Four arenas, from the marketplace to the desert")
	await _seconds(4.0)
	var battles := [
		["jafar", "marketplace", "medium", "hard", 11, "Agrabah Marketplace", 32.0],
		["genie", "palace", "medium", "hard", 23, "Royal Palace", 26.0],
		["jasmine", "cave", "hard", "hard", 37, "Cave of Wonders - mind the lava", 26.0],
		["jafar", "desert", "hard", "hard", 41, "Arabian Desert - sand pit and moving platform", 26.0],
	]
	for spec in battles:
		await _battle(spec[0], spec[1], spec[2], spec[3], spec[4])
		_say(spec[5])
		await _seconds(4.0)
		_say("")
		await _seconds(float(spec[6]) - 4.0)
	await _show("res://scenes/menus/MainMenu.tscn")
	_say("Free for Windows and macOS")
	await _seconds(4.0)


func _ai_demo() -> void:
	var genie := await _show("res://scenes/ai/GenieAssistant.tscn")
	# The model file name is a development detail; everything else on screen is untouched.
	genie.model_info_label.visible = false
	_say("Meet the Genie, your in-game AI guide", "top")
	var ai := root.get_node("/root/AIService")
	var t := 0.0
	while t < 40.0 and not ai.is_model_loaded():
		await create_timer(0.25).timeout
		t += 0.25
	await create_timer(1.5).timeout
	_say("Runs on your computer - no account or API key", "top")
	await _ask(genie, "What is Jafar's special ability?", 40.0)
	_say("Ask in Arabic, get answers in Arabic", "top")
	await _ask(genie, "ما هي القدرة الخاصة لياسمين؟", 40.0)
	_say("Rules come straight from the game's verified guide", "top")
	await _ask(genie, "كيف أفوز بالمباراة؟", 20.0, 8.0)
	_say("")
	var b := await _battle("jafar", "palace", "hard", "hard", 7)
	_watch_bot = b.p2_fighter.input_controller
	_say("Player VS AI - the CPU reacts to every move")
	await _seconds(4.0)
	_say("Hard CPU")
	_bot_prefix = "Hard CPU" # _process now shows what the CPU is doing, live
	await _seconds(14.0)
	await _show("res://scenes/menus/MainMenu.tscn")
	_say("Easy, Medium or Hard - pick your challenge")
	await _seconds(4.5)
