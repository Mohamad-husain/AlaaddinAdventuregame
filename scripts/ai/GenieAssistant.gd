extends Control
## Genie AI Assistant screen.
##
## Talks only to the AIService autoload, which answers with the local NobodyWho model on this
## PC, or with the Offline FAQ / verified game guide when the model is not ready, and returns a
## validated response with a trusted `source`. The left panel shows the local model's setup
## (checking, downloading with progress, verifying, initializing, ready, failed) and the voice
## service. Every UI update is keyed by request id, so an answer that arrives after
## Stop / Clear / Back is never shown.

@onready var genie_sprite: AnimatedSprite2D = %GenieSprite
@onready var status_label: Label = %StatusLabel
@onready var model_info_label: Label = %ModelInfoLabel
@onready var local_ai_label: Label = %LocalAiStatusLabel
@onready var model_progress: ProgressBar = %ModelProgress
@onready var model_progress_label: Label = %ModelProgressLabel
@onready var btn_model_action: Button = %BtnModelAction
@onready var voice_status_label: Label = %VoiceStatusLabel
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
## Source checkouts start the voice service with Run_Game.bat. Exported releases start their
## bundled voice runtime by themselves (VoiceRuntime), so hints there never mention a launcher.
static func _launcher_text(text: String) -> String:
	if not OS.has_feature("template"):
		return text
	return text.replace("start the game with Run_Game.bat; see docs/AI_SETUP.md", "it is prepared automatically; see README.txt") \
		.replace("Start the game with Run_Game.bat (see docs/AI_SETUP.md).", "It starts by itself; if voice setup failed, press RETRY VOICE SETUP.") \
		.replace("(start with Run_Game.bat)", "(it starts by itself)") \
		.replace("(Run_Game.bat sets it up)", "(re-extract the game ZIP)") \
		.replace("docs/AI_SETUP.md", "README.txt")


## Where the player allows microphone access on this operating system.
static func _mic_settings_hint() -> String:
	if OS.get_name() == "macOS":
		return "System Settings → Privacy & Security → Microphone"
	return "Windows Settings → Privacy & security → Microphone (allow desktop apps)"


const MIC_ERRORS := {
	"input_disabled": "Microphone input is disabled in this build.",
	"no_audio_driver": "No audio device is available for the microphone.",
	"no_microphone": "No microphone found. Plug one in and try again.",
	"microphone_error": "Microphone permission required. Allow this game in {mic_settings}, then try again.",
	"mic_blocked": "Microphone permission required: no sound reached the game. Allow it in {mic_settings} and check that the microphone is not muted.",
	"no_input": "No sound came from the microphone. Check that it is not muted or blocked ({mic_settings}).",
	"voice_not_ready": "Voice recognition is not ready yet.",
	"too_short": "That was too short — hold on a little longer while speaking.",
	"silent": "I heard only silence. Check the microphone and speak closer.",
	"no_speech": "I couldn't make out any words. Please try again.",
	"stt_unavailable": "Voice input needs the local voice service's speech package (start the game with Run_Game.bat; see docs/AI_SETUP.md).",
	"stt_backend_unavailable": "The local voice service is not running. Start the game with Run_Game.bat (see docs/AI_SETUP.md).",
	"stt_model_downloading": "The speech model is still being prepared on this PC — try again in a moment.",
	"stt_model_missing": "The speech model is not installed and could not be downloaded (internet needed once).",
	"stt_timeout": "Speech recognition took too long. Please try again.",
	"stt_busy": "Speech recognition is busy — try again in a moment.",
	"audio_too_long": "That recording was too long (15 s max).",
	"audio_too_short": "That was too short — please speak a full question.",
	"invalid_audio": "The recording could not be used. Please try again.",
	"stt_failed": "Speech recognition failed. Please try again.",
}
var _recorder: SpeechRecorder
var _mic_state := "idle"
var _btn_voice_retry: Button = null

const VOICE_POLL_SEC := 3.0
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
var _voice_poll_left := 0.0
var _voice_poll_running := false


func _ready() -> void:
	AudioManager.play_bgm("bgm_menu")
	# Scroll once the chat has been laid out. Scrolling right after adding a bubble uses the old
	# height, so instant answers (verified guide, cache) used to stay below the visible area.
	chat_scroll.get_v_scroll_bar().changed.connect(_scroll_to_bottom)
	_setup_genie_sprite()
	_set_suggestions(START_SUGGESTIONS)
	prompt_input.max_length = GeniePrompt.MAX_INPUT_CHARS

	btn_send.pressed.connect(_on_send_pressed)
	prompt_input.text_submitted.connect(func(_t): _on_send_pressed())
	btn_stop.pressed.connect(_on_stop_pressed)
	btn_clear.pressed.connect(_on_clear_pressed)
	btn_retry.pressed.connect(_on_retry_pressed)
	btn_faq.pressed.connect(_on_faq_pressed)
	btn_back.pressed.connect(_on_back_pressed)
	btn_model_action.pressed.connect(_on_model_action_pressed)
	_setup_voice()
	_setup_mic()
	_connect_ai_signals()

	_add_bubble("Genie", WELCOME, false)
	_refresh_controls()
	_update_local_ai_ui()
	_setup_voice_retry()
	VoiceRuntime.status_changed.connect(_on_voice_runtime_status)
	_update_voice_label(AIService.get_voice_status())

	# Load the local model when entering this screen (never during matches).
	if AIService.local_model_enabled and AIService.is_model_available() and not AIService.is_model_loaded():
		AIService.load_model()
	elif LocalModelManager.state == "unchecked":
		LocalModelManager.check_models()
	if VoiceRuntime.mode == "off":
		_poll_voice() # otherwise VoiceRuntime polls the service and reports changes
	call_deferred("_focus_input")


func _exit_tree() -> void:
	_pending_rid = -1
	_voice.stop()
	_cancel_mic()
	if AIService.is_busy():
		AIService.cancel_generation()


func _process(delta: float) -> void:
	_voice_poll_left -= delta
	if VoiceRuntime.mode == "off" and _voice_poll_left <= 0.0 and not _voice_poll_running:
		_poll_voice()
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
		[AIService.voice_status_changed, _update_voice_label],
		[LocalModelManager.status_changed, _on_model_setup_status],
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
		btn_mic.tooltip_text = _launcher_text(str(MIC_ERRORS.get(err, err)))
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


static func _mic_message(code: String) -> String:
	var text := str(MIC_ERRORS.get(code, "Microphone error: " + code)).replace("{mic_settings}", _mic_settings_hint())
	return _launcher_text(text)


func _start_mic() -> void:
	if not _voice_runtime_ready():
		_set_status(str(VoiceRuntime.get_status()["message"]), Constants.COLOR_GOLD_BRIGHT)
		return
	_voice.stop() # never record the Genie's own voice
	# The microphone opens only now, because the player pressed MIC. The operating system may
	# ask for permission at this moment (macOS); the game never bypasses that prompt.
	var err := _recorder.start()
	if not err.is_empty():
		_set_status(_mic_message(err), Constants.COLOR_CRIMSON)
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
		var code := str(rec["error"])
		if code in ["silent", "no_input"] and float(rec.get("peak", 1.0)) == 0.0 and float(rec.get("seconds", 0.0)) >= SpeechRecorder.MIN_SECONDS:
			code = "mic_blocked" # exact digital silence: access denied or the device is muted
		_set_status(_mic_message(code), Constants.COLOR_GOLD_BRIGHT)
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
			_set_status(_mic_message(str(result["error"])), Constants.COLOR_GOLD_BRIGHT)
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
	_refresh_mic_availability()


## MIC is usable once the voice service and its Whisper model are ready (exported builds), and
## a microphone/audio device exists. Pressing it is the only thing that ever opens the mic.
func _refresh_mic_availability() -> void:
	if btn_mic == null or _mic_state != "idle":
		return
	var err := SpeechRecorder.availability_error()
	if not err.is_empty():
		btn_mic.disabled = true
		btn_mic.tooltip_text = _mic_message(err)
	elif not _voice_runtime_ready():
		btn_mic.disabled = true
		btn_mic.tooltip_text = str(VoiceRuntime.get_status()["message"])
	else:
		btn_mic.disabled = false
		btn_mic.tooltip_text = "Press to speak to the Genie, press again to finish (max %d s). Esc cancels." % int(SpeechRecorder.MAX_SECONDS)


func _voice_runtime_ready() -> bool:
	return VoiceRuntime.mode != "managed" or VoiceRuntime.is_ready()


func _setup_voice_retry() -> void:
	_btn_voice_retry = Button.new()
	_btn_voice_retry.name = "BtnVoiceRetry"
	_btn_voice_retry.text = "RETRY VOICE SETUP"
	_btn_voice_retry.custom_minimum_size = Vector2(0, 30)
	_btn_voice_retry.add_theme_font_size_override("font_size", 12)
	_btn_voice_retry.visible = false
	_btn_voice_retry.pressed.connect(func():
		AudioManager.play_click()
		VoiceRuntime.retry()
	)
	voice_status_label.add_sibling(_btn_voice_retry)


func _on_voice_runtime_status(_status: Dictionary) -> void:
	if not is_inside_tree():
		return
	_update_voice_label(AIService.get_voice_status())
	_refresh_mic_availability()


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
		if AIService.is_model_available():
			AIService.load_model()
		else:
			LocalModelManager.start_download(true)
	elif not _is_busy():
		_submit_question(_last_prompt)


## Download / Cancel / Resume / Retry for the local model, depending on its state.
func _on_model_action_pressed() -> void:
	AudioManager.play_click()
	match str(LocalModelManager.state):
		"downloading":
			LocalModelManager.cancel_download()
		"missing", "paused", "failed":
			LocalModelManager.start_download(true)
	_update_local_ai_ui()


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


func _on_request_progress(rid: int, partial: String, _provider: String) -> void:
	if rid != _pending_rid or _pending_bubble.is_empty():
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
		_set_status(_faq_reason_text(), Constants.COLOR_GOLD_BRIGHT)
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


func _on_provider_fallback(rid: int, _from_provider: String, reason: String) -> void:
	if rid != _pending_rid:
		return
	_set_status("Local AI unavailable (%s) — using the Offline FAQ..." % reason.replace("_", " "), Constants.COLOR_GOLD_BRIGHT)


## Why the answer came from the Offline FAQ, in the player's terms.
func _faq_reason_text() -> String:
	match str(AIService.get_local_ai_status().get("state", "")):
		"downloading":
			return "Local AI is still downloading — answered from the Offline FAQ (non-AI)."
		"verifying", "checking", "unchecked":
			return "Local AI is being checked — answered from the Offline FAQ (non-AI)."
		"initializing":
			return "Local AI is starting — answered from the Offline FAQ (non-AI)."
		"plugin_missing":
			return _launcher_text("Local AI engine (NobodyWho) not installed — Offline FAQ (non-AI). Run Run_Game.bat.")
		"missing", "paused", "failed":
			return "Local AI model not installed — Offline FAQ (non-AI)."
	return "Local AI could not answer — Offline FAQ (non-AI)."


func _on_model_setup_status(_status: Dictionary) -> void:
	_update_local_ai_ui()


## Left panel: local model state, download progress and the matching action button.
func _update_local_ai_ui() -> void:
	if local_ai_label == null or not is_inside_tree():
		return
	var s := AIService.get_local_ai_status()
	var st := str(s.get("state", ""))
	var text := ""
	var color := Color(0.75, 0.82, 0.95, 1)
	var progress := ModelSetupBanner.describe(s)
	var fraction := float(progress["fraction"])
	var show_progress := st in ["downloading", "verifying"] or (st in ["paused", "failed"] and fraction > 0.0)
	match st:
		"ready":
			text = "Local AI ready — no internet or API key needed."
			color = Constants.COLOR_TURQUOISE_BRIGHT
		"installed":
			text = "Local AI installed — initializes on first question."
			if s.has("load_error"):
				text = "Local AI failed to initialize — Offline guide available."
				color = Constants.COLOR_CRIMSON
		"initializing":
			text = "Initializing local AI..."
			color = Constants.COLOR_GOLD_BRIGHT
		"unchecked", "checking":
			text = "Checking local model..."
		"verifying":
			text = "Verifying model..."
			color = Constants.COLOR_GOLD_BRIGHT
		"downloading":
			text = str(progress["line"]).replace("Downloading the local AI model...", "Downloading local model...")
			color = Constants.COLOR_GOLD_BRIGHT
		"paused":
			text = "Download paused or cancelled — offline guide available."
			color = Constants.COLOR_GOLD_BRIGHT
		"failed":
			text = str(progress["line"]).replace("Download failed — ", "Download failed — ")
			color = Constants.COLOR_CRIMSON
		"missing":
			text = "Local model not installed — offline guide available."
			color = Constants.COLOR_GOLD_BRIGHT
		"plugin_missing":
			text = _launcher_text("Local AI engine (NobodyWho) missing — offline guide available. Run Run_Game.bat.")
			color = Constants.COLOR_CRIMSON
		"disabled":
			text = "Local AI disabled — offline guide available."
		_:
			text = "Offline guide available."
	local_ai_label.text = text
	local_ai_label.add_theme_color_override("font_color", color)
	model_progress.visible = show_progress and fraction >= 0.0
	model_progress.value = maxf(fraction, 0.0)
	model_progress_label.visible = show_progress and not str(progress["detail"]).is_empty()
	model_progress_label.text = str(progress["detail"]).replace("\nYou can keep playing. The Offline FAQ answers meanwhile.", "")
	btn_model_action.visible = st in ["downloading", "paused", "failed", "missing"]
	match st:
		"downloading":
			btn_model_action.text = "CANCEL DOWNLOAD"
		"paused":
			btn_model_action.text = "RESUME DOWNLOAD" if int(s.get("partial_bytes", 0)) > 0 else "DOWNLOAD (%s)" % ModelSetupBanner.format_bytes(float(s.get("total", 0)))
		"failed":
			btn_model_action.text = "RETRY DOWNLOAD"
		"missing":
			btn_model_action.text = "DOWNLOAD (%s)" % ModelSetupBanner.format_bytes(float(s.get("total", 0)))
	_refresh_model_info()


func _poll_voice() -> void:
	_voice_poll_left = VOICE_POLL_SEC
	if _voice_poll_running:
		return
	_voice_poll_running = true
	await AIService.check_voice_service()
	_voice_poll_running = false
	# Poll faster while the speech model is being prepared, slower once settled.
	var st := str(AIService.get_voice_status().get("state", ""))
	_voice_poll_left = VOICE_POLL_SEC if st in ["downloading", "loading", "missing", "offline"] else 15.0


func _update_voice_label(status: Dictionary) -> void:
	if voice_status_label == null or not is_inside_tree():
		return
	if VoiceRuntime.mode == "managed":
		# Exported builds: the automatic voice setup reports one player-facing status.
		var vs: Dictionary = VoiceRuntime.get_status()
		voice_status_label.text = str(vs["message"])
		var vcolor := Color(0.75, 0.82, 0.95, 1)
		match str(vs["phase"]):
			"ready":
				vcolor = Constants.COLOR_TURQUOISE_BRIGHT
			"downloading", "waiting":
				vcolor = Constants.COLOR_GOLD_BRIGHT
			"error":
				vcolor = Constants.COLOR_CRIMSON
		voice_status_label.add_theme_color_override("font_color", vcolor)
		if _btn_voice_retry != null:
			_btn_voice_retry.visible = bool(vs["can_retry"])
		return
	var st := str(status.get("state", "unknown"))
	var text := ""
	var color := Color(0.75, 0.82, 0.95, 1)
	match st:
		"ready", "installed":
			text = "Voice input: ready (Whisper %s, on this PC)" % str(status.get("model", ""))
			color = Constants.COLOR_TURQUOISE_BRIGHT
		"loading":
			text = "Voice input: loading speech model..."
		"downloading":
			var done := float(status.get("downloaded_bytes", 0))
			var total := float(status.get("total_bytes", 0))
			text = "Voice input: downloading speech model... %s" % (("%d%%" % int(100.0 * done / total)) if total > 0 else ModelSetupBanner.format_bytes(done))
			color = Constants.COLOR_GOLD_BRIGHT
		"missing":
			text = "Voice input: speech model not installed yet."
			color = Constants.COLOR_GOLD_BRIGHT
		"error":
			text = "Voice input: speech model unavailable (%s)." % str(status.get("error", "error")).replace("_", " ")
			color = Constants.COLOR_CRIMSON
		"unavailable":
			text = _launcher_text("Voice input: speech package not installed (Run_Game.bat sets it up).")
		"offline":
			text = _launcher_text("Voice input: local voice service not running (start with Run_Game.bat). Typing works.")
		_:
			text = "Voice input: checking..."
	voice_status_label.text = text
	voice_status_label.add_theme_color_override("font_color", color)


func _on_model_loading() -> void:
	_set_status("Initializing local AI...", Constants.COLOR_GOLD_BRIGHT)
	_refresh_controls()
	_update_local_ai_ui()


func _on_model_loaded(_mpath: String) -> void:
	_set_status("Genie AI Ready", Constants.COLOR_TURQUOISE_BRIGHT)
	_refresh_controls()
	_update_local_ai_ui()


func _on_model_failed(reason: String) -> void:
	# A model that is simply not installed yet is not an error: the setup panel explains it.
	if AIService.is_model_available():
		_set_status("Local model error: " + reason, Constants.COLOR_CRIMSON)
		btn_retry.visible = true
	_refresh_controls()
	_update_local_ai_ui()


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
	_refresh_model_info()


func _refresh_model_info() -> void:
	if model_info_label == null:
		return
	var resolved := AIService.resolve_model_path()
	if AIService.is_model_loaded():
		model_info_label.text = "Model: " + AIService.get_loaded_model_path().get_file()
	elif AIService.is_loading():
		model_info_label.text = "Model: initializing..."
	elif not resolved.is_empty():
		model_info_label.text = "Model: " + resolved.get_file()
	else:
		model_info_label.text = "Model: %s · %s" % [str(LocalModelManager.spec["filename"]).get_basename(), ModelSetupBanner.format_bytes(float(LocalModelManager.spec["size"]))]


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
		"local":
			return Constants.COLOR_TURQUOISE_BRIGHT
		"cache":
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
