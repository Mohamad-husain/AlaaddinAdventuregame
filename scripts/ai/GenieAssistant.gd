extends Control
## Genie AI Assistant screen powered by NobodyWho and a local offline GGUF model.
## Supports English and Arabic, streaming responses, suggested prompts, retry, cancel, and clear FAQ fallback.

@onready var genie_sprite: AnimatedSprite2D = %GenieSprite
@onready var status_label: Label = %StatusLabel
@onready var model_info_label: Label = %ModelInfoLabel
@onready var chat_scroll: ScrollContainer = %ChatScroll
@onready var chat_list: VBoxContainer = %ChatList
@onready var prompt_input: LineEdit = %PromptInput
@onready var btn_send: Button = %BtnSend
@onready var btn_stop: Button = %BtnStop
@onready var btn_clear: Button = %BtnClear
@onready var btn_retry: Button = %BtnRetry
@onready var btn_faq: Button = %BtnFaqFallback
@onready var btn_back: Button = %BtnBack
@onready var suggestions_row: HBoxContainer = %SuggestionsRow

var _active_genie_label: Label = null
var _last_prompt: String = ""

const SUGGESTIONS := [
	"How do P1 and P2 controls work?",
	"Tell me about the 4 characters and abilities",
	"What arenas and match rules exist?",
	"ما هي قواعد اللعبة وكيف يفوز اللاعب؟",
]


func _ready() -> void:
	AudioManager.play_bgm("bgm_menu")
	_setup_genie_sprite()
	_build_suggestions()

	btn_send.pressed.connect(_on_send_pressed)
	prompt_input.text_submitted.connect(func(_t): _on_send_pressed())
	btn_stop.pressed.connect(func(): AIService.cancel_generation())
	btn_clear.pressed.connect(_on_clear_pressed)
	btn_retry.pressed.connect(_on_retry_pressed)
	btn_faq.pressed.connect(_on_faq_pressed)
	btn_back.pressed.connect(_on_back_pressed)

	_connect_ai_signals()
	_add_bubble("Genie", "Greetings, traveler! I am the Genie of the Lamp. Ask me anything in English or Arabic about controls, characters, arenas, or match rules!", false)
	_refresh_controls()

	# Load model asynchronously on entering the Genie screen (never during active matches)
	if AIService.is_model_available() and not AIService.is_model_loaded():
		AIService.load_model()
	call_deferred("_focus_input")


func _exit_tree() -> void:
	if AIService.is_generating():
		AIService.cancel_generation()


func _focus_input() -> void:
	if prompt_input != null and prompt_input.is_inside_tree():
		prompt_input.grab_focus()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause_game"):
		get_viewport().set_input_as_handled()
		_on_back_pressed()


func _connect_ai_signals() -> void:
	if not AIService.model_loading_started.is_connected(_on_model_loading):
		AIService.model_loading_started.connect(_on_model_loading)
	if not AIService.model_loaded.is_connected(_on_model_loaded):
		AIService.model_loaded.connect(_on_model_loaded)
	if not AIService.model_load_failed.is_connected(_on_model_failed):
		AIService.model_load_failed.connect(_on_model_failed)
	if not AIService.generation_started.is_connected(_on_gen_started):
		AIService.generation_started.connect(_on_gen_started)
	if not AIService.token_received.is_connected(_on_token_received):
		AIService.token_received.connect(_on_token_received)
	if not AIService.generation_completed.is_connected(_on_gen_completed):
		AIService.generation_completed.connect(_on_gen_completed)
	if not AIService.generation_failed.is_connected(_on_gen_failed):
		AIService.generation_failed.connect(_on_gen_failed)
	if not AIService.generation_cancelled.is_connected(_on_gen_cancelled):
		AIService.generation_cancelled.connect(_on_gen_cancelled)


func _setup_genie_sprite() -> void:
	var path := "res://assets/characters/genie/genie_sheet.png"
	if genie_sprite == null or not ResourceLoader.exists(path):
		return
	var tex: Texture2D = load(path)
	var sf := SpriteFrames.new()
	if sf.has_animation("default"):
		sf.remove_animation("default")
	for spec in [["idle", 0, 4, 6.0], ["special", 32, 4, 10.0]]:
		sf.add_animation(spec[0])
		sf.set_animation_speed(spec[0], spec[3])
		sf.set_animation_loop(spec[0], true)
		for i in range(spec[2]):
			var cell: int = spec[1] + i
			var atlas := AtlasTexture.new()
			atlas.atlas = tex
			atlas.region = Rect2((cell % 8) * 64, (cell / 8) * 64, 64, 64)
			sf.add_frame(spec[0], atlas)
	genie_sprite.sprite_frames = sf
	genie_sprite.play("idle")


func _build_suggestions() -> void:
	for c in suggestions_row.get_children():
		c.queue_free()
	for q in SUGGESTIONS:
		var b := Button.new()
		b.text = q
		b.add_theme_font_size_override("font_size", 13)
		b.pressed.connect(func():
			AudioManager.play_click()
			prompt_input.text = q
			_on_send_pressed()
		)
		suggestions_row.add_child(b)


func _on_send_pressed() -> void:
	var txt := prompt_input.text.strip_edges()
	if txt.is_empty():
		return
	if AIService.is_generating() or AIService.is_loading():
		return
	AudioManager.play_click()
	prompt_input.clear()
	_submit_question(txt)


func _submit_question(txt: String) -> void:
	_last_prompt = txt
	btn_retry.visible = false
	_add_bubble("You", txt, true)

	if not AIService.is_model_available():
		status_label.text = "GGUF model missing — showing Offline FAQ Fallback (non-AI)."
		status_label.add_theme_color_override("font_color", Constants.COLOR_GOLD_BRIGHT)
		_add_bubble("Genie (Offline FAQ Fallback)", AIService.get_fallback_faq_response(txt), false)
		return

	_active_genie_label = _add_bubble("Genie", "...", false)
	AIService.ask_genie(txt)


func _on_retry_pressed() -> void:
	if _last_prompt.is_empty():
		AIService.load_model()
	else:
		_submit_question(_last_prompt)


func _on_faq_pressed() -> void:
	AudioManager.play_click()
	var q := _last_prompt if not _last_prompt.is_empty() else prompt_input.text.strip_edges()
	_add_bubble("Genie (Offline FAQ Fallback)", AIService.get_fallback_faq_response(q), false)


func _on_clear_pressed() -> void:
	AudioManager.play_click()
	for c in chat_list.get_children():
		c.queue_free()
	_active_genie_label = null
	await AIService.clear_conversation()
	_add_bubble("Genie", "Conversation cleared! Ask your next wish or game question.", false)


func _on_back_pressed() -> void:
	AudioManager.play_click()
	if AIService.is_generating():
		AIService.cancel_generation()
	SceneManager.go_to(Constants.ScreenId.MAIN_MENU)


func _on_model_loading() -> void:
	status_label.text = "Loading local GGUF model via NobodyWho..."
	status_label.add_theme_color_override("font_color", Constants.COLOR_GOLD_BRIGHT)
	_refresh_controls()


func _on_model_loaded(mpath: String) -> void:
	status_label.text = "Genie AI Ready (100% Offline NobodyWho Inference)"
	status_label.add_theme_color_override("font_color", Constants.COLOR_TURQUOISE_BRIGHT)
	model_info_label.text = "Model: " + mpath.get_file()
	_refresh_controls()


func _on_model_failed(reason: String) -> void:
	status_label.text = "Model Error: " + reason
	status_label.add_theme_color_override("font_color", Constants.COLOR_CRIMSON)
	btn_retry.visible = true
	_refresh_controls()


func _on_gen_started() -> void:
	status_label.text = "Genie is conjuring an answer..."
	status_label.add_theme_color_override("font_color", Constants.COLOR_PURPLE_BRIGHT)
	if genie_sprite != null:
		genie_sprite.play("special")
	if _active_genie_label != null:
		_active_genie_label.text = ""
	_refresh_controls()


func _on_token_received(tok: String) -> void:
	if _active_genie_label != null:
		_active_genie_label.text += tok
		if _contains_arabic(_active_genie_label.text):
			_active_genie_label.text_direction = Control.TEXT_DIRECTION_AUTO
		_scroll_to_bottom()


func _on_gen_completed(_full_text: String) -> void:
	status_label.text = "Genie AI Ready"
	status_label.add_theme_color_override("font_color", Constants.COLOR_TURQUOISE_BRIGHT)
	if genie_sprite != null:
		genie_sprite.play("idle")
	_active_genie_label = null
	_refresh_controls()
	_scroll_to_bottom()


func _on_gen_failed(reason: String) -> void:
	status_label.text = "Generation Error: " + reason
	status_label.add_theme_color_override("font_color", Constants.COLOR_CRIMSON)
	if _active_genie_label != null:
		_active_genie_label.text = "[AI Error: %s]\nUse 'Offline FAQ' or 'Retry'." % reason
	if genie_sprite != null:
		genie_sprite.play("idle")
	btn_retry.visible = true
	_active_genie_label = null
	_refresh_controls()


func _on_gen_cancelled() -> void:
	status_label.text = "Generation stopped."
	if genie_sprite != null:
		genie_sprite.play("idle")
	_active_genie_label = null
	_refresh_controls()


func _refresh_controls() -> void:
	var busy := AIService.is_loading() or AIService.is_generating()
	btn_send.disabled = busy
	btn_stop.visible = AIService.is_generating()
	btn_clear.disabled = busy
	var resolved := AIService.resolve_model_path()
	if AIService.is_model_loaded():
		model_info_label.text = "Model Loaded: " + AIService.get_loaded_model_path().get_file()
	elif not resolved.is_empty():
		model_info_label.text = "Model Found: " + resolved.get_file()
	else:
		model_info_label.text = "No GGUF model found in models/. Offline FAQ available."
		status_label.text = "Model missing — see models/README.md to download GGUF."
		status_label.add_theme_color_override("font_color", Constants.COLOR_GOLD_BRIGHT)


func _add_bubble(sender: String, msg: String, is_user: bool) -> Label:
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("#1B2D54") if is_user else Color("#181336")
	sb.border_color = Constants.COLOR_TURQUOISE if is_user else Constants.COLOR_GOLD
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(10)
	sb.set_content_margin_all(10)
	panel.add_theme_stylebox_override("panel", sb)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	panel.add_child(vbox)

	var header := Label.new()
	header.text = sender
	header.add_theme_color_override("font_color", Constants.COLOR_TURQUOISE_BRIGHT if is_user else Constants.COLOR_GOLD_BRIGHT)
	header.add_theme_font_size_override("font_size", 13)
	vbox.add_child(header)

	var body := Label.new()
	body.text = msg
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.text_direction = Control.TEXT_DIRECTION_AUTO
	body.add_theme_color_override("font_color", Constants.COLOR_WHITE)
	body.add_theme_font_size_override("font_size", 16)
	vbox.add_child(body)

	chat_list.add_child(panel)
	call_deferred("_scroll_to_bottom")
	return body


func _scroll_to_bottom() -> void:
	if chat_scroll != null:
		var bar := chat_scroll.get_v_scroll_bar()
		if bar != null:
			chat_scroll.scroll_vertical = int(bar.max_value)


func _contains_arabic(s: String) -> bool:
	for i in range(s.length()):
		var cp := s.unicode_at(i)
		if cp >= 0x0600 and cp <= 0x06FF:
			return true
	return false
