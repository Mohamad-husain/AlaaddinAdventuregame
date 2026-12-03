extends Control
## Genie AI Assistant screen.
##
## Talks only to the AIService autoload, which picks the provider (Local NobodyWho model,
## optional Online backend, or the Offline FAQ) and returns a validated response with a
## trusted `source`. Every UI update is keyed by request id, so an answer that arrives after
## Stop / Clear / Back is never shown.

@onready var genie_sprite: AnimatedSprite2D = %GenieSprite
@onready var status_label: Label = %StatusLabel
@onready var model_info_label: Label = %ModelInfoLabel
@onready var provider_select: OptionButton = %ProviderSelect
@onready var backend_status_label: Label = %BackendStatusLabel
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
@onready var tts_toggle: CheckButton = %TtsToggle
@onready var btn_mic: Button = %BtnMic
@onready var mic_lang: OptionButton = %MicLang
@onready var mic_level: ProgressBar = %MicLevel

var _voice := VoiceService.new()

# Speech-to-text: "idle" -> "recording" (player pressed MIC) -> "transcribing" -> "idle"
const MIC_LANGS := ["auto", "en", "ar"]
const MIC_ERRORS := {
	"input_disabled": "Microphone input is disabled in this build.",
	"no_audio_driver": "No audio device is available for the microphone.",
	"no_microphone": "No microphone found. Plug one in and try again.",
	"microphone_error": "Could not open the microphone. Check Windows Settings → Privacy → Microphone.",
	"no_input": "No sound came from the microphone. Check that it is not muted or blocked.",
	"too_short": "That was too short — hold on a little longer while speaking.",
	"silent": "I heard only silence. Check the microphone and speak closer.",
	"no_speech": "I couldn't make out any words. Please try again.",
	"stt_unavailable": "Voice input needs the backend's optional voice package (see docs/AI_SETUP.md).",
	"stt_backend_unavailable": "Voice input needs the local Genie backend running (see docs/AI_SETUP.md).",
	"stt_timeout": "Speech recognition took too long. Please try again.",
	"stt_busy": "Speech recognition is busy — try again in a moment.",
	"audio_too_long": "That recording was too long (15 s max).",
	"audio_too_short": "That was too short — please speak a full question.",
	"invalid_audio": "The recording could not be used. Please try again.",
	"stt_failed": "Speech recognition failed. Please try again.",
}
var _recorder: SpeechRecorder
var _mic_state := "idle"

const PROVIDER_MODES := ["local", "online", "auto"]
const PROVIDER_ITEMS := ["Local AI (offline)", "Online AI (backend)", "Auto (Online → Local → FAQ)"]
const START_SUGGESTIONS := [
	"What are Player 1's controls?",
	"What is Aladdin's special ability?",
	"How do I win a match?",
	"ما هي القدرة الخاصة لعلاء الدين؟",
]
const WELCOME := "Greetings, traveler! I am the Genie of the Lamp. Ask me in English or Arabic about controls, characters, arenas or match rules!\nمرحبًا أيها المسافر! اسألني بالعربية أو بالإنجليزية عن الأزرار أو الشخصيات أو الساحات أو قواعد المباراة."

var _pending_rid := -1 ## request id whose answer the pending bubble is waiting for
var _awaiting_start := false ## set between calling ask() and request_started
var _pending_bubble: Dictionary = {} ## {panel, header, body, footer}
var _pending_partial := ""
var _last_prompt := ""
var _dots_time := 0.0


func _ready() -> void:
	AudioManager.play_bgm("bgm_menu")
	_setup_genie_sprite()
	_setup_provider_select()
	_set_suggestions(START_SUGGESTIONS)
	prompt_input.max_length = GeniePrompt.MAX_INPUT_CHARS

	btn_send.pressed.connect(_on_send_pressed)
	prompt_input.text_submitted.connect(func(_t): _on_send_pressed())
	btn_stop.pressed.connect(_on_stop_pressed)
	btn_clear.pressed.connect(_on_clear_pressed)
	btn_retry.pressed.connect(_on_retry_pressed)
	btn_faq.pressed.connect(_on_faq_pressed)
	btn_back.pressed.connect(_on_back_pressed)
	_setup_voice()
	_setup_mic()
	_connect_ai_signals()

	_add_bubble("Genie", WELCOME, false)
	_update_backend_label(AIService.get_backend_status())
	_refresh_controls()

	# Load the local model when entering this screen (never during matches).
	if AIService.local_model_enabled and AIService.is_model_available() and not AIService.is_model_loaded():
		AIService.load_model()
	if AIService.provider_mode != "local":
		AIService.check_backend_health()
	call_deferred("_focus_input")


func _exit_tree() -> void:
	_pending_rid = -1
	_voice.stop()
	_cancel_mic()
	if AIService.is_busy():
		AIService.cancel_generation()


func _process(delta: float) -> void:
	if _mic_state == "recording":
		_update_mic_ui() # live timer and level meter
	# Simple "thinking" indicator until the first streamed text arrives.
	if _pending_rid == -1 and not _awaiting_start:
		return
	if _pending_bubble.is_empty() or not _pending_partial.is_empty():
		return
	_dots_time += delta
	var n := int(_dots_time * 3.0) % 3 + 1
	(_pending_bubble["body"] as Label).text = ".".repeat(n)


func _focus_input() -> void:
	if prompt_input != null and prompt_input.is_inside_tree():
		prompt_input.grab_focus()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause_game"):
		get_viewport().set_input_as_handled()
		if _mic_state != "idle":
			_cancel_mic() # Esc first cancels voice input; a second Esc leaves the screen
			_set_status("Voice input cancelled.", Constants.COLOR_GOLD_BRIGHT)
			return
		_on_back_pressed()


func _connect_ai_signals() -> void:
	var pairs := [
		[AIService.model_loading_started, _on_model_loading],
		[AIService.model_loaded, _on_model_loaded],
		[AIService.model_load_failed, _on_model_failed],
		[AIService.request_started, _on_request_started],
		[AIService.request_progress, _on_request_progress],
		[AIService.request_completed, _on_request_completed],
		[AIService.request_cancelled, _on_request_cancelled],
		[AIService.request_rejected, _on_request_rejected],
		[AIService.provider_fallback, _on_provider_fallback],
		[AIService.backend_status_changed, _update_backend_label],
	]
	for p in pairs:
		var sig: Signal = p[0]
		if not sig.is_connected(p[1]):
			sig.connect(p[1])


# ---------------------------------------------------------------------------
# Setup
# ---------------------------------------------------------------------------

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


func _setup_voice() -> void:
	if not VoiceService.is_supported():
		tts_toggle.disabled = true
		tts_toggle.tooltip_text = "Text-to-speech is not available on this system."
		return
	var langs: Array[String] = []
	for l in ["en", "ar"]:
		if VoiceService.has_voice(l):
			langs.append(l.to_upper())
	tts_toggle.tooltip_text = "Read Genie replies aloud. Installed voices: " + (", ".join(langs) if not langs.is_empty() else "none")
	tts_toggle.toggled.connect(func(on: bool):
		_voice.enabled = on
		if not on:
			_voice.stop()
	)


func _setup_mic() -> void:
	_recorder = SpeechRecorder.new()
	_recorder.name = "SpeechRecorder"
	add_child(_recorder)
	_recorder.auto_stopped.connect(_on_mic_auto_stopped)
	mic_lang.clear()
	for label in ["Auto", "EN", "AR"]:
		mic_lang.add_item(label)
	mic_lang.select(0)
	btn_mic.pressed.connect(_on_mic_pressed)
	var err := SpeechRecorder.availability_error()
	if not err.is_empty():
		btn_mic.disabled = true
		btn_mic.tooltip_text = str(MIC_ERRORS.get(err, err))
	_update_mic_ui()


## MIC button: start recording, then finish (and transcribe), or cancel a transcription.
func _on_mic_pressed() -> void:
	AudioManager.play_click()
	match _mic_state:
		"idle":
			_start_mic()
		"recording":
			_finish_mic()
		"transcribing":
			_cancel_mic()
			_set_status("Voice input cancelled.", Constants.COLOR_GOLD_BRIGHT)


func _start_mic() -> void:
	_voice.stop() # never record the Genie's own voice
	var err := _recorder.start()
	if not err.is_empty():
		_set_status(str(MIC_ERRORS.get(err, "Microphone error: " + err)), Constants.COLOR_CRIMSON)
		return
	_mic_state = "recording"
	_update_mic_ui()


func _finish_mic() -> void:
	if _mic_state != "recording":
		return
	var rec := _recorder.stop()
	if not bool(rec["ok"]):
		_mic_state = "idle"
		_update_mic_ui()
		_set_status(str(MIC_ERRORS.get(rec["error"], "Microphone error.")), Constants.COLOR_GOLD_BRIGHT)
		return
	_mic_state = "transcribing"
	_update_mic_ui()
	var result: Dictionary = await AIService.transcribe_speech(rec["wav"], MIC_LANGS[mic_lang.selected])
	if not is_inside_tree() or _mic_state != "transcribing":
		return # cancelled, cleared or left the screen meanwhile
	_mic_state = "idle"
	_update_mic_ui()
	if not bool(result["ok"]):
		if result["error"] != "cancelled":
			_set_status(str(MIC_ERRORS.get(result["error"], "Speech recognition failed.")), Constants.COLOR_GOLD_BRIGHT)
		return
	_insert_transcript(str(result["text"]))


## Puts recognized words in the input box for the player to review; never sends them.
func _insert_transcript(text: String) -> void:
	var current := prompt_input.text.strip_edges()
	var combined := text if current.is_empty() else current + " " + text
	prompt_input.text = combined.left(GeniePrompt.MAX_INPUT_CHARS)
	prompt_input.caret_column = prompt_input.text.length()
	prompt_input.grab_focus()
	_set_status("Check the words, edit if needed, then press SEND.", Constants.COLOR_TURQUOISE_BRIGHT)


func _cancel_mic() -> void:
	if _recorder != null:
		_recorder.cancel()
	if _mic_state == "transcribing":
		AIService.cancel_transcription()
	_mic_state = "idle"
	if is_inside_tree():
		_update_mic_ui()


func _on_mic_auto_stopped(reason: String) -> void:
	if reason == "max_duration" and _mic_state == "recording":
		_finish_mic()


func _update_mic_ui() -> void:
	if btn_mic == null:
		return
	mic_level.visible = _mic_state == "recording"
	mic_lang.disabled = _mic_state != "idle"
	match _mic_state:
		"recording":
			btn_mic.text = "● %.1fs" % _recorder.elapsed_sec()
			mic_level.value = clampf(_recorder.peak() * 25.0, 0.0, 1.0) # quiet mics peak near 0.01-0.04
			_set_status("Listening... press the MIC button to finish (max %d s), Esc to cancel." % int(SpeechRecorder.MAX_SECONDS), Constants.COLOR_PURPLE_BRIGHT)
		"transcribing":
			btn_mic.text = "CANCEL"
			_set_status("Turning your speech into text (on this PC)...", Constants.COLOR_PURPLE_BRIGHT)
		_:
			btn_mic.text = "MIC"


func _setup_provider_select() -> void:
	provider_select.clear()
	for i in PROVIDER_ITEMS.size():
		provider_select.add_item(PROVIDER_ITEMS[i], i)
	provider_select.select(maxi(0, PROVIDER_MODES.find(AIService.provider_mode)))
	provider_select.item_selected.connect(_on_provider_selected)


func _on_provider_selected(index: int) -> void:
	AudioManager.play_click()
	var mode: String = PROVIDER_MODES[index]
	AIService.set_provider_mode(mode)
	if mode == "local":
		_update_backend_label(AIService.get_backend_status())
	else:
		backend_status_label.text = "Backend: checking..."
		AIService.check_backend_health()
	_set_status("Provider: " + PROVIDER_ITEMS[index], Constants.COLOR_TURQUOISE_BRIGHT)


func _set_suggestions(questions: Array) -> void:
	for c in suggestions_row.get_children():
		c.queue_free()
	for q in questions.slice(0, 4):
		var text := str(q)
		var b := Button.new()
		b.text = text
		b.tooltip_text = text
		b.clip_text = true
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(80, 0)
		b.text_direction = Control.TEXT_DIRECTION_AUTO
		b.add_theme_font_size_override("font_size", 13)
		b.pressed.connect(func():
			if _is_busy():
				return
			AudioManager.play_click()
			_submit_question(text)
		)
		suggestions_row.add_child(b)


# ---------------------------------------------------------------------------
# Actions
# ---------------------------------------------------------------------------

func _on_send_pressed() -> void:
	var txt := prompt_input.text.strip_edges()
	if txt.is_empty() or _is_busy():
		return
	AudioManager.play_click()
	prompt_input.clear()
	_submit_question(txt)


func _submit_question(txt: String) -> void:
	_last_prompt = txt
	btn_retry.visible = false
	_add_bubble("You", txt, true)
	_pending_bubble = _add_bubble("Genie", "...", false)
	_pending_partial = ""
	_dots_time = 0.0
	_awaiting_start = true
	_set_status("Genie is conjuring an answer...", Constants.COLOR_PURPLE_BRIGHT)
	if genie_sprite != null:
		genie_sprite.play("special")
	AIService.ask(txt) # result arrives through the request_* signals
	_awaiting_start = false
	_refresh_controls()


func _on_stop_pressed() -> void:
	AudioManager.play_click()
	_voice.stop()
	AIService.cancel_generation()


func _on_retry_pressed() -> void:
	AudioManager.play_click()
	if _last_prompt.is_empty():
		AIService.load_model()
	elif not _is_busy():
		_submit_question(_last_prompt)


func _on_faq_pressed() -> void:
	AudioManager.play_click()
	var q := prompt_input.text.strip_edges()
	if q.is_empty():
		q = _last_prompt
	if q.is_empty():
		q = "How do I play?"
	var resp := AIService.get_faq_response(q)
	var bubble := _add_bubble("Genie", "", false)
	_fill_bubble(bubble, resp)
	_set_suggestions(resp["suggested_questions"])


func _on_clear_pressed() -> void:
	AudioManager.play_click()
	_voice.stop()
	_drop_pending()
	for c in chat_list.get_children():
		c.queue_free()
	await AIService.clear_conversation()
	if not is_inside_tree():
		return
	_add_bubble("Genie", "Conversation cleared! Ask your next question.\nتم مسح المحادثة! اسألني سؤالك التالي.", false)
	_set_suggestions(START_SUGGESTIONS)
	_set_status("Genie AI Ready", Constants.COLOR_TURQUOISE_BRIGHT)
	_refresh_controls()


func _on_back_pressed() -> void:
	AudioManager.play_click()
	_drop_pending()
	if AIService.is_busy():
		AIService.cancel_generation()
	SceneManager.go_to(Constants.ScreenId.MAIN_MENU)


# ---------------------------------------------------------------------------
# AIService signals (request-scoped)
# ---------------------------------------------------------------------------

func _on_request_started(rid: int, _info: Dictionary) -> void:
	if _awaiting_start:
		_pending_rid = rid
		_refresh_controls()


func _on_request_progress(rid: int, partial: String, provider: String) -> void:
	if rid != _pending_rid or _pending_bubble.is_empty():
		return
	if provider == "online" and partial.is_empty():
		_set_status("Asking the Online AI backend...", Constants.COLOR_PURPLE_BRIGHT)
		return
	if partial.is_empty():
		return
	_pending_partial = partial
	var body: Label = _pending_bubble["body"]
	body.text = partial
	_apply_direction(body, partial)
	_scroll_to_bottom()


func _on_request_completed(rid: int, response: Dictionary) -> void:
	if rid != _pending_rid or _pending_bubble.is_empty():
		return # stale: the player stopped, cleared or left before it arrived
	_fill_bubble(_pending_bubble, response)
	_set_suggestions(response.get("suggested_questions", []))
	_voice.speak(str(response.get("reply", "")), str(response.get("language", "en")))
	var src := str(response.get("source", ""))
	if src in ["faq", "knowledge"] and response.get("meta", {}).has("replaced_reason"):
		_set_status("AI answer failed the fact check — showing verified game data.", Constants.COLOR_GOLD_BRIGHT)
	elif src == "faq":
		_set_status("No AI provider available — Offline FAQ (non-AI).", Constants.COLOR_GOLD_BRIGHT)
		btn_retry.visible = true
	else:
		_set_status("Genie AI Ready", Constants.COLOR_TURQUOISE_BRIGHT)
	_finish_pending()


func _on_request_cancelled(rid: int) -> void:
	if rid != _pending_rid:
		return
	if not _pending_bubble.is_empty():
		var body: Label = _pending_bubble["body"]
		body.text = (_pending_partial + " …") if not _pending_partial.is_empty() else "(stopped)"
		(_pending_bubble["footer"] as Label).text = "Stopped by player"
	_set_status("Answer stopped.", Constants.COLOR_GOLD_BRIGHT)
	btn_retry.visible = true
	_finish_pending()


func _on_request_rejected(reason: String, retry_after_ms: int) -> void:
	if not _awaiting_start:
		return # not caused by this screen's last ask()
	var msg := "Please wait a moment."
	match reason:
		"rate_limited":
			msg = "The Genie needs a breather — try again in %.1f s." % (retry_after_ms / 1000.0)
		"busy":
			msg = "The Genie is still answering. Press Stop first."
		"empty_input":
			msg = "Type a question first."
	if not _pending_bubble.is_empty():
		var body: Label = _pending_bubble["body"]
		body.text = msg
		(_pending_bubble["footer"] as Label).text = "Not sent"
	_set_status(msg, Constants.COLOR_GOLD_BRIGHT)
	btn_retry.visible = true
	_finish_pending()


func _on_provider_fallback(rid: int, from_provider: String, reason: String) -> void:
	if rid != _pending_rid:
		return
	var provider_name := "Online AI" if from_provider == "online" else "Local AI"
	_set_status("%s unavailable (%s) — trying the next option..." % [provider_name, reason.replace("_", " ")], Constants.COLOR_GOLD_BRIGHT)


func _update_backend_label(status: Dictionary) -> void:
	if backend_status_label == null:
		return
	if AIService.provider_mode == "local":
		backend_status_label.text = "Backend: not used in Local mode"
		backend_status_label.add_theme_color_override("font_color", Color(0.75, 0.82, 0.95, 1))
		return
	match str(status.get("state", "unknown")):
		"online":
			var prov := str(status.get("provider", ""))
			var text := "Backend: online — %s" % prov
			if prov == "mock":
				text += " (mock, not a real LLM)"
			elif AIResponseSchema.PROVIDER_NAMES.has(prov):
				text = "Backend: online — %s (%s)" % [AIResponseSchema.PROVIDER_NAMES[prov], str(status.get("model", ""))]
			backend_status_label.text = text
			backend_status_label.add_theme_color_override("font_color", Constants.COLOR_TURQUOISE_BRIGHT)
		"offline":
			var why := str(status.get("error", ""))
			if why == "provider_key_missing":
				backend_status_label.text = "Backend: running, but the %s API key is not set — using fallback" % str(AIResponseSchema.PROVIDER_NAMES.get(str(status.get("provider", "")), "provider"))
			else:
				backend_status_label.text = "Backend: offline (%s) — using fallback" % why.replace("_", " ")
			backend_status_label.add_theme_color_override("font_color", Constants.COLOR_CRIMSON)
		_:
			backend_status_label.text = "Backend: not checked yet"
			backend_status_label.add_theme_color_override("font_color", Color(0.75, 0.82, 0.95, 1))


func _on_model_loading() -> void:
	_set_status("Loading the local AI model...", Constants.COLOR_GOLD_BRIGHT)
	_refresh_controls()


func _on_model_loaded(_mpath: String) -> void:
	_set_status("Genie AI Ready", Constants.COLOR_TURQUOISE_BRIGHT)
	_refresh_controls()


func _on_model_failed(reason: String) -> void:
	_set_status("Local model error: " + reason, Constants.COLOR_CRIMSON)
	btn_retry.visible = true
	_refresh_controls()


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

func _is_busy() -> bool:
	return AIService.is_busy() or _pending_rid != -1 or _awaiting_start


func _finish_pending() -> void:
	_pending_rid = -1
	_pending_bubble = {}
	_pending_partial = ""
	if genie_sprite != null:
		genie_sprite.play("idle")
	_refresh_controls()
	_scroll_to_bottom()


func _drop_pending() -> void:
	_pending_rid = -1
	_awaiting_start = false
	_pending_bubble = {}
	_pending_partial = ""
	if genie_sprite != null:
		genie_sprite.play("idle")


func _set_status(text: String, color: Color) -> void:
	status_label.text = text
	status_label.add_theme_color_override("font_color", color)


func _refresh_controls() -> void:
	if not is_inside_tree():
		return
	var busy := _is_busy()
	btn_send.disabled = busy
	btn_stop.visible = busy
	btn_clear.disabled = false
	provider_select.disabled = busy
	var resolved := AIService.resolve_model_path()
	if AIService.is_model_loaded():
		model_info_label.text = "Local model: " + AIService.get_loaded_model_path().get_file()
	elif AIService.is_loading():
		model_info_label.text = "Local model: loading..."
	elif not resolved.is_empty():
		model_info_label.text = "Local model found: " + resolved.get_file()
	else:
		model_info_label.text = "No GGUF model in models/ — Offline FAQ still works (see docs/AI_SETUP.md)."


func _fill_bubble(bubble: Dictionary, response: Dictionary) -> void:
	var body: Label = bubble["body"]
	var reply := str(response.get("reply", ""))
	body.text = reply
	_apply_direction(body, reply)
	var source := str(response.get("source", ""))
	var meta: Dictionary = response.get("meta", {})
	var label := AIResponseSchema.describe_source(source, meta)
	if meta.has("replaced_reason"):
		label += " — replaced an unverified %s answer" % AIResponseSchema.source_label(str(meta.get("rejected_source", "AI")))
	if bool(meta.get("timed_out", false)):
		label += " — cut short (time limit)"
	(bubble["footer"] as Label).text = "Source: " + label
	(bubble["footer"] as Label).add_theme_color_override("font_color", _source_color(source))


func _source_color(source: String) -> Color:
	match source:
		"local", "online":
			return Constants.COLOR_TURQUOISE_BRIGHT
		"online_mock", "cache":
			return Color(0.75, 0.82, 0.95, 1)
		_:
			return Constants.COLOR_GOLD_BRIGHT


func _apply_direction(body: Label, text: String) -> void:
	var rtl := GeniePrompt.arabic_ratio(text) > 0.5
	body.text_direction = Control.TEXT_DIRECTION_RTL if rtl else Control.TEXT_DIRECTION_AUTO
	body.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT if rtl else HORIZONTAL_ALIGNMENT_LEFT


func _add_bubble(sender: String, msg: String, is_user: bool) -> Dictionary:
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
	body.add_theme_color_override("font_color", Constants.COLOR_WHITE)
	body.add_theme_font_size_override("font_size", 16)
	_apply_direction(body, msg)
	vbox.add_child(body)

	var footer := Label.new()
	footer.add_theme_font_size_override("font_size", 11)
	footer.add_theme_color_override("font_color", Color(0.75, 0.82, 0.95, 1))
	vbox.add_child(footer)

	chat_list.add_child(panel)
	call_deferred("_scroll_to_bottom")
	return {"panel": panel, "header": header, "body": body, "footer": footer}


func _scroll_to_bottom() -> void:
	if chat_scroll != null and chat_scroll.is_inside_tree():
		var bar := chat_scroll.get_v_scroll_bar()
		if bar != null:
			chat_scroll.scroll_vertical = int(bar.max_value)
