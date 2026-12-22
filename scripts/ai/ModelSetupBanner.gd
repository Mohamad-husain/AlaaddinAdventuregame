class_name ModelSetupBanner
extends CanvasLayer
## Small, non-blocking corner card that shows the Genie's local-AI setup on the menus:
## checking / verifying / downloading (progress, size, speed, time left) / failed / paused.
## It never takes keyboard focus, ignores the mouse outside its own buttons, and stays hidden
## during matches and on the Genie screen (which shows the same status in its side panel).
## It also shows the automatic voice setup (VoiceRuntime) while the voice model downloads or
## when it failed, with a RETRY VOICE button.

const SHOW_STATES := ["verifying", "downloading", "failed", "paused"]
const VOICE_SHOW_PHASES := ["downloading", "error"]
const HIDDEN_SCREENS := ["GAMEPLAY", "GENIE_AI", "SPLASH"]

var _mgr: Node
var _panel: PanelContainer
var _title: Label
var _line: Label
var _detail: Label
var _bar: ProgressBar
var _btn_action: Button
var _btn_hide: Button
var _voice_line: Label
var _btn_voice_retry: Button
var _voice: Node
var _dismissed_state := ""
var _ready_flash_until := 0
var _was_setting_up := false


func _ready() -> void:
	layer = 90
	process_mode = Node.PROCESS_MODE_ALWAYS
	_mgr = get_parent()
	_build()
	_mgr.status_changed.connect(_on_status)
	_on_status(_mgr.get_status())
	_connect_voice.call_deferred()


func _connect_voice() -> void:
	_voice = get_node_or_null("/root/VoiceRuntime")
	if _voice != null:
		_voice.status_changed.connect(func(_s): _on_status(_mgr.get_status()))
		_on_status(_mgr.get_status())


func _process(_delta: float) -> void:
	if _ready_flash_until > 0 and Time.get_ticks_msec() > _ready_flash_until:
		_ready_flash_until = 0
		_update_visibility(_mgr.get_status())


func _build() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	if ResourceLoader.exists("res://resources/themes/agrabah_theme.tres"):
		root.theme = load("res://resources/themes/agrabah_theme.tres")

	_panel = PanelContainer.new()
	_panel.anchor_left = 1.0
	_panel.anchor_right = 1.0
	_panel.anchor_top = 1.0
	_panel.anchor_bottom = 1.0
	_panel.offset_left = -372
	_panel.offset_right = -16
	_panel.offset_top = -150
	_panel.offset_bottom = -16
	_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_panel.mouse_filter = Control.MOUSE_FILTER_PASS
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.094, 0.075, 0.21, 0.94)
	sb.border_color = Constants.COLOR_GOLD
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(10)
	sb.set_content_margin_all(10)
	_panel.add_theme_stylebox_override("panel", sb)
	root.add_child(_panel)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	_panel.add_child(v)

	_title = Label.new()
	_title.text = "GENIE LOCAL AI SETUP"
	_title.add_theme_color_override("font_color", Constants.COLOR_GOLD_BRIGHT)
	_title.add_theme_font_size_override("font_size", 13)
	v.add_child(_title)

	_line = Label.new()
	_line.add_theme_color_override("font_color", Constants.COLOR_WHITE)
	_line.add_theme_font_size_override("font_size", 13)
	_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_line)

	_bar = ProgressBar.new()
	_bar.custom_minimum_size = Vector2(0, 10)
	_bar.max_value = 1.0
	_bar.step = 0.001
	_bar.show_percentage = false
	_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(_bar)

	_detail = Label.new()
	_detail.add_theme_color_override("font_color", Color(0.75, 0.82, 0.95, 1))
	_detail.add_theme_font_size_override("font_size", 11)
	_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_detail)

	_voice_line = Label.new()
	_voice_line.add_theme_color_override("font_color", Constants.COLOR_TURQUOISE_BRIGHT)
	_voice_line.add_theme_font_size_override("font_size", 12)
	_voice_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_voice_line.visible = false
	v.add_child(_voice_line)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	row.alignment = BoxContainer.ALIGNMENT_END
	v.add_child(row)
	_btn_voice_retry = _make_button("RETRY VOICE")
	_btn_voice_retry.tooltip_text = "Retry voice setup"
	_btn_voice_retry.custom_minimum_size = Vector2(110, 28)
	_btn_voice_retry.visible = false
	_btn_voice_retry.pressed.connect(func():
		if _voice != null:
			_voice.retry()
	)
	row.add_child(_btn_voice_retry)
	_btn_action = _make_button("CANCEL")
	_btn_action.pressed.connect(_on_action)
	row.add_child(_btn_action)
	_btn_hide = _make_button("HIDE")
	_btn_hide.tooltip_text = "Hide this card. The setup continues; the Genie screen shows its progress."
	_btn_hide.pressed.connect(func():
		_dismissed_state = str(_mgr.get_status().get("state", ""))
		_panel.visible = false
	)
	row.add_child(_btn_hide)
	_panel.visible = false


func _make_button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE # never steal menu/keyboard focus
	b.custom_minimum_size = Vector2(84, 28)
	b.add_theme_font_size_override("font_size", 12)
	return b


func _on_action() -> void:
	var st := str(_mgr.get_status().get("state", ""))
	if st == "downloading":
		_mgr.cancel_download()
	elif st in ["failed", "paused", "missing"]:
		_mgr.start_download(true)


func _on_status(s: Dictionary) -> void:
	var st := str(s.get("state", ""))
	if st in SHOW_STATES or st == "checking":
		_was_setting_up = _was_setting_up or st in ["downloading", "failed", "paused"]
	if st != _dismissed_state and _dismissed_state != "" and not (st in ["downloading", "verifying"] and _dismissed_state in ["downloading", "verifying"]):
		_dismissed_state = "" # a new kind of event: show the card again
	if st == "ready" and _was_setting_up:
		_was_setting_up = false
		_ready_flash_until = Time.get_ticks_msec() + 5000
	var text := describe(s)
	_line.text = text["line"]
	_detail.text = text["detail"]
	_bar.value = float(text["fraction"])
	_bar.visible = float(text["fraction"]) >= 0.0 and st in ["downloading", "verifying", "paused", "failed"]
	_btn_action.visible = st in ["downloading", "failed", "paused"]
	_btn_action.text = "CANCEL" if st == "downloading" else ("RESUME" if st == "paused" else "RETRY")
	var vp := _voice_phase()
	_voice_line.visible = vp in VOICE_SHOW_PHASES
	if _voice_line.visible:
		_voice_line.text = str(_voice.get_status()["message"])
	_btn_voice_retry.visible = vp == "error"
	_update_visibility(s)


func _voice_phase() -> String:
	if _voice == null or str(_voice.get("mode")) != "managed":
		return ""
	return str(_voice.get("phase"))


func _update_visibility(s: Dictionary) -> void:
	var st := str(s.get("state", ""))
	var screen := ""
	var sm := get_node_or_null("/root/SceneManager")
	if sm != null:
		screen = str(Constants.ScreenId.keys()[int(sm.get("current_screen"))])
	var want := (st in SHOW_STATES or (st == "ready" and _ready_flash_until > 0) or _voice_phase() in VOICE_SHOW_PHASES)
	_panel.visible = want and _dismissed_state == "" and not HIDDEN_SCREENS.has(screen)


## Shared wording for the banner and the Genie screen: {line, detail, fraction (-1 = none)}.
static func describe(s: Dictionary) -> Dictionary:
	var st := str(s.get("state", ""))
	var total := float(s.get("total", 0))
	var done := float(s.get("downloaded", 0))
	match st:
		"unchecked", "checking":
			return {"line": "Checking the local AI model...", "detail": "", "fraction": -1.0}
		"verifying":
			var vb := float(s.get("verified_bytes", 0))
			return {"line": "Verifying the local AI model (SHA-256)...", "detail": "%s / %s checked" % [format_bytes(vb), format_bytes(total)] if total > 0 else "", "fraction": vb / total if total > 0 else -1.0}
		"downloading":
			var parts: Array[String] = []
			parts.append("%s / %s" % [format_bytes(done), format_bytes(total)] if total > 0 else format_bytes(done))
			var speed := float(s.get("speed_bps", 0.0))
			if speed > 0.0:
				parts.append(format_bytes(speed) + "/s")
			var eta := format_eta(float(s.get("eta_sec", -1.0)))
			if not eta.is_empty():
				parts.append(eta)
			var pct := int(100.0 * done / total) if total > 0 else 0
			var line := "Downloading the local AI model... %d%%" % pct
			if int(s.get("resumed_from", 0)) > 0 and not bool(s.get("restarted", false)):
				line = "Resuming the local AI model download... %d%%" % pct
			return {"line": line, "detail": " · ".join(parts) + "\nYou can keep playing. The Offline FAQ answers meanwhile.", "fraction": done / total if total > 0 else -1.0}
		"ready":
			return {"line": "Local AI ready.", "detail": str(s.get("filename", "")), "fraction": 1.0}
		"paused":
			var partial := float(s.get("partial_bytes", 0))
			var d := "%s of %s kept; it resumes from there." % [format_bytes(partial), format_bytes(total)] if partial > 0 else "Nothing downloaded yet."
			return {"line": "Download paused. Offline guide available.", "detail": d, "fraction": partial / total if total > 0 else -1.0}
		"missing":
			if s.has("waiting_for"):
				return {"line": "The Genie's AI model downloads next, after the voice model.", "detail": "About %s download, once. Offline guide available." % format_bytes(total), "fraction": -1.0}
			return {"line": "Local AI model not installed. Offline guide available.", "detail": "About %s download, once." % format_bytes(total), "fraction": -1.0}
		"failed":
			var code := str(s.get("error", ""))
			var msg := str(ERROR_TEXT.get(code, "Download failed (%s)." % code.replace("_", " ")))
			if s.has("retry_in_sec"):
				msg += " Retrying in %d s (attempt %d of 3)..." % [int(s["retry_in_sec"]), int(s.get("retry_attempt", 1))]
			else:
				msg += " Retry available."
			var partial := float(s.get("partial_bytes", 0))
			var d := "Offline guide available."
			if partial > 0:
				d = "%s kept for resume. Offline guide available." % format_bytes(partial)
			return {"line": "Download failed — " + msg, "detail": d, "fraction": partial / total if total > 0 and partial > 0 else -1.0}
	return {"line": "", "detail": "", "fraction": -1.0}


const ERROR_TEXT := {
	"network_unreachable": "no internet connection or the server is unreachable.",
	"connect_timeout": "the server did not answer in time.",
	"stall_timeout": "the download stalled.",
	"connection_lost": "the connection dropped.",
	"server_error": "the download server had an error.",
	"tls_error": "a secure (HTTPS) connection could not be made.",
	"insufficient_space": "not enough free disk space (about 1.2 GB needed).",
	"checksum_mismatch": "the file failed its integrity check and was discarded.",
	"size_mismatch": "the server sent a file of the wrong size.",
	"target_not_writable": "the model folder is not writable.",
	"download_in_progress_elsewhere": "another copy of the game is already downloading it.",
	"http_404": "the model file was not found on the server.",
	"http_403": "the server refused the download.",
	"insecure_url": "only HTTPS downloads are allowed.",
	"promote_failed": "the finished file could not be moved into place.",
}


## Human-readable byte count, e.g. "312.4 MB" / "1.12 GB" (decimal units).
static func format_bytes(n: float) -> String:
	if n >= 1e9:
		return "%.2f GB" % (n / 1e9)
	if n >= 1e6:
		return "%.1f MB" % (n / 1e6)
	if n >= 1e3:
		return "%.0f KB" % (n / 1e3)
	return "%d B" % int(n)


static func format_eta(sec: float) -> String:
	if sec < 0.0:
		return ""
	if sec < 60.0:
		return "%d s left" % maxi(1, int(sec))
	if sec < 3600.0:
		return "%d min left" % int(ceil(sec / 60.0))
	return "%.1f h left" % (sec / 3600.0)
