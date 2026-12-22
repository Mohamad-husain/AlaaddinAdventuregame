extends SceneTree
## Headless test of the Genie Assistant screen (scenes/ai/GenieAssistant.tscn).
## Drives the real scene and AIService. The real model is not loaded: stale-answer and Stop
## cases use a slow fake NobodyWho chat; the local-AI setup panel is driven through the
## LocalModelManager states (checking, downloading, verifying, failed, paused, ready).
##
## Run: Godot_console --headless --path . --script res://tests/test_genie_ui.gd

const Bindings := preload("res://tests/input_binding_fixture.gd")
const FakeChat := preload("res://tests/fixtures/fake_local_chat.gd")

var ai: Node
var ui: Control
var _passed := 0
var _failed := 0


func _init() -> void:
	create_timer(90.0).timeout.connect(func():
		print("WATCHDOG: UI test exceeded 90 s")
		quit(2)
	)
	await process_frame
	_saved_state = root.get_node("LocalModelManager").state
	ai = root.get_node("AIService")
	mgr = root.get_node("LocalModelManager")
	ai.local_model_enabled = false # set directly: never overwrite saved settings
	ai.auto_initialize = false
	ai.voice_service_url = "http://127.0.0.1:%d" % _closed_port() # no voice service in this test
	mgr._set_state("missing")
	ai.rate_limiter.reset()
	ai.cache.clear()
	# Exact key names below assume the shipped defaults; the player's saved rebinding is set
	# aside in memory only and restored before quitting (user://settings.cfg is never written).
	var live_bindings := Bindings.snapshot()
	Bindings.apply_project_defaults()

	ui = load("res://scenes/ai/GenieAssistant.tscn").instantiate()
	root.add_child(ui)
	await process_frame

	_check(ui.get_node_or_null("%ProviderSelect") == null and ui.get_node_or_null("%BackendStatusLabel") == null, "No Local/Online/Auto selector and no cloud backend label")
	_check(_bubbles().size() == 1, "Welcome bubble shown")
	await _test_setup_panel()
	ai.local_model_enabled = false

	# 1) Verified-data answer with a source label
	_send("What are Player 1's controls?")
	await _idle()
	var last := _last_bubble()
	_check(last["body"].contains("Jump: W") and last["footer"] == "Source: Verified Game Guide", "Controls answer rendered with 'Verified Game Guide' source")
	_check(_suggestion_texts().size() > 0, "Suggestion chips refreshed from the response")

	# 2) Arabic answer is right-to-left and right-aligned
	ai.rate_limiter.reset()
	_send("ما هي أزرار اللاعب 1؟")
	await _idle()
	var body: Label = _bubble_nodes(_bubbles().back())["body"]
	_check(body.text_direction == Control.TEXT_DIRECTION_RTL and body.horizontal_alignment == HORIZONTAL_ALIGNMENT_RIGHT, "Arabic reply uses RTL and right alignment")

	# 3) Provider-bound question with no AI available -> Offline FAQ, clearly labeled
	ai.rate_limiter.reset()
	_send("Tell me about Jafar.")
	await _idle()
	last = _last_bubble()
	_check(last["footer"] == "Source: Offline FAQ — non-AI", "No local model -> answer labeled 'Offline FAQ — non-AI' (%s)" % last["footer"])
	_check(ui.get_node("%BtnRetry").visible, "Retry offered after falling back to FAQ")

	# 4) Client cooldown shows a friendly note instead of hanging
	_send("Tell me about Jasmine.")
	await _idle()
	last = _last_bubble()
	_check(last["body"].contains("breather") and last["footer"] == "Not sent", "Rate-limited question shows a cooldown note")
	_check(not ui.get_node("%BtnSend").disabled, "Send re-enabled after a rejection")

	# 5) Stale answer after Clear is never rendered (slow fake local model)
	ai.rate_limiter.reset()
	ai.cache.clear()
	var fake := _install_fake_local()
	_send("Tell me about the Royal Palace arena.")
	_check(ui.get_node("%BtnStop").visible and ui.get_node("%BtnSend").disabled, "Stop shown and Send disabled while answering")
	await ui._on_clear_pressed()
	await _idle()
	await create_timer(0.3).timeout
	var texts := _bubbles().map(func(p): return _bubble_nodes(p)["body"].text)
	_check(texts.size() == 1 and texts[0].contains("cleared"), "Clear during a request drops the in-flight answer (no stale bubble)")

	# 6) Stop cancels an in-flight request and labels the bubble
	ai.rate_limiter.reset()
	ai.cache.clear()
	_send("Tell me about the Cave of Wonders arena.")
	ui._on_stop_pressed()
	await _idle()
	last = _last_bubble()
	_check(last["footer"] == "Stopped by player", "Stop cancels a local generation and labels the bubble (footer=%s)" % last["footer"])
	_check(not ui.get_node("%BtnStop").visible, "Stop hidden when idle")

	# 6b) A completed local answer is labelled Local AI, its repeat Cache — Local AI
	ai.rate_limiter.reset()
	ai.cache.clear()
	fake.tokens = ["Jafar ", "fights ", "with ", "the ", "Shadow ", "Orb. "]
	fake.token_delay = 0.01
	_send("Tell me about Jafar.")
	await _idle()
	_check(_last_bubble()["footer"] == "Source: Local AI", "Local model answer labelled 'Local AI' (%s)" % _last_bubble()["footer"])
	ai.rate_limiter.reset()
	_send("Tell me about Jafar.")
	await _idle()
	_check(_last_bubble()["footer"] == "Source: Cache — Local AI", "Repeat labelled 'Cache — Local AI' (%s)" % _last_bubble()["footer"])
	_remove_fake_local()

	# 6b) Instant (verified) answers scroll into view once the chat has been laid out
	for q in ["What are the match rules?", "كيف أفوز بالمباراة؟", "What are Player 2's controls?"]:
		ai.rate_limiter.reset()
		_send(q)
		await _idle()
	await process_frame
	await process_frame
	var scroll: ScrollContainer = ui.get_node("%ChatScroll")
	var bar := scroll.get_v_scroll_bar()
	_check(bar.max_value > bar.page and scroll.scroll_vertical >= int(bar.max_value - bar.page) - 2, "Newest instant answer is scrolled into view (%d of %d)" % [scroll.scroll_vertical, int(bar.max_value - bar.page)])

	# 7) Offline FAQ button always works and is labeled non-AI
	ui._on_faq_pressed()
	last = _last_bubble()
	_check(last["footer"].contains("Offline FAQ"), "FAQ button answer labeled Offline FAQ")

	# 8) Layout still fits the 1280x720 base viewport with the new setup widgets visible
	mgr._set_state("failed", {"error": "network_unreachable", "partial_bytes": 400000000, "total": 1117320736})
	await process_frame
	await process_frame
	# Headless viewports are not 1280x720, so check the screen's minimum size instead.
	ui.get_node("%ModelProgress").visible = true
	ui.get_node("%ModelProgressLabel").visible = true
	ui.get_node("%BtnModelAction").visible = true
	ui.get_node("%BtnRetry").visible = true
	await process_frame
	var need: Vector2 = ui.get_node("Margin").get_combined_minimum_size()
	_check(need.y <= 720.0 and need.x <= 1280.0, "Genie screen with every setup widget visible needs %dx%d (fits 1280x720)" % [need.x, need.y])

	mgr._set_state(_saved_state)
	ui.queue_free()
	await process_frame
	Bindings.restore(live_bindings)
	print("GENIE_UI passed=%d failed=%d" % [_passed, _failed])
	print("GENIE_UI_RESULT=", "PASS" if _failed == 0 else "FAIL")
	quit(0 if _failed == 0 else 1)


var mgr: Node
var _saved_state := "unchecked"


## Drives the LocalModelManager through each setup state and checks the side panel.
func _test_setup_panel() -> void:
	var label: Label = ui.get_node("%LocalAiStatusLabel")
	var bar: ProgressBar = ui.get_node("%ModelProgress")
	var detail: Label = ui.get_node("%ModelProgressLabel")
	var action: Button = ui.get_node("%BtnModelAction")
	ai.local_model_enabled = true
	var cases := [
		["checking", {}, "Checking local model", false, false],
		["downloading", {"downloaded": 300000000, "total": 1117320736, "speed_bps": 5e6, "eta_sec": 160}, "Downloading local model", true, true],
		["verifying", {"verified_bytes": 500000000, "total": 1117320736}, "Verifying model", true, false],
		["failed", {"error": "network_unreachable", "retry_in_sec": 5.0, "retry_attempt": 1}, "Download failed", false, true],
		["paused", {"partial_bytes": 300000000}, "paused or cancelled", true, true],
		["missing", {}, "not installed", false, true],
	]
	for c in cases:
		mgr._set_state(c[0], c[1])
		await process_frame
		_check(label.text.contains(c[2]), "Setup panel '%s': %s" % [c[0], label.text])
		_check(bar.visible == c[3], "Progress bar %s for %s" % ["shown" if c[3] else "hidden", c[0]])
		_check(action.visible == c[4], "Action button %s for %s (%s)" % ["shown" if c[4] else "hidden", c[0], action.text])
	mgr._set_state("downloading", {"downloaded": 300000000, "total": 1117320736, "speed_bps": 5e6, "eta_sec": 160})
	await process_frame
	_check(detail.text.contains("300.0 MB / 1.12 GB") and detail.text.contains("5.0 MB/s") and detail.text.contains("3 min left"), "Download detail shows size, speed and time left (%s)" % detail.text)
	_check(action.text == "CANCEL DOWNLOAD", "Cancel offered while downloading")
	_check(absf(bar.value - 300000000.0 / 1117320736.0) < 0.002, "Progress bar shows the downloaded fraction (%.3f)" % bar.value)
	# The player can still chat while the model downloads: FAQ answers, clearly labelled.
	ai.rate_limiter.reset()
	ai.cache.clear()
	_send("Tell me about the Desert arena.")
	await _idle()
	_check(_last_bubble()["footer"] == "Source: Offline FAQ — non-AI", "Chat works during the download via the Offline FAQ")
	_check(ui.get_node("%StatusLabel").text.contains("still downloading"), "Status explains the FAQ is used because the model is downloading")
	mgr._set_state("paused", {"partial_bytes": 300000000})
	await process_frame
	_check(action.text == "RESUME DOWNLOAD", "Resume offered after a cancel")
	mgr._set_state("failed", {"error": "checksum_mismatch"})
	await process_frame
	_check(action.text == "RETRY DOWNLOAD" and label.text.contains("Retry available"), "Retry offered after a failure")
	mgr._set_state("ready", {"path": "C:/x/qwen.gguf"})
	await process_frame
	_check(label.text.contains("installed") and not action.visible and not bar.visible, "Model ready but not loaded -> 'installed', no download controls")
	ai._is_loading = true
	ui._update_local_ai_ui()
	_check(label.text.contains("Initializing local AI"), "Initializing state shown while the model loads")
	ai._is_loading = false
	var voice: Label = ui.get_node("%VoiceStatusLabel")
	ui._update_voice_label({"state": "offline"})
	_check(voice.text.contains("not running") and voice.text.contains("Typing works"), "Voice label explains a missing voice service")
	ui._update_voice_label({"state": "downloading", "downloaded_bytes": 243106186, "total_bytes": 486212372})
	_check(voice.text.contains("50%"), "Voice label shows Whisper download progress")
	ui._update_voice_label({"state": "ready", "model": "small"})
	_check(voice.text.contains("ready") and voice.text.contains("small"), "Voice label shows ready")
	mgr._set_state("missing")
	await process_frame


func _install_fake_local() -> RefCounted:
	var fake := FakeChat.new(self, ["The ", "Royal ", "Palace ", "arena ", "is ", "grand. "], 0.25)
	mgr.state = "ready"
	mgr._model_path = "C:/fake/fake-model.gguf"
	ai.local_model_enabled = true
	ai._model = fake
	ai._chat = fake
	ai._loaded_path = "C:/fake/fake-model.gguf"
	return fake


func _remove_fake_local() -> void:
	ai.release_model()
	mgr._model_path = ""
	mgr._set_state("missing")
	ai.local_model_enabled = false


func _closed_port() -> int:
	var t := TCPServer.new()
	t.listen(0, "127.0.0.1")
	var p := t.get_local_port()
	t.stop()
	return p


func _send(text: String) -> void:
	ui.get_node("%PromptInput").text = text
	ui._on_send_pressed()


func _idle() -> void:
	var deadline := Time.get_ticks_msec() + 20000
	while (ui._is_busy() or ai.is_busy()) and Time.get_ticks_msec() < deadline:
		await process_frame
	await process_frame


func _bubbles() -> Array:
	return ui.get_node("%ChatList").get_children().filter(func(c): return not c.is_queued_for_deletion())


func _bubble_nodes(panel: Node) -> Dictionary:
	var v := panel.get_child(0)
	return {"header": v.get_child(0), "body": v.get_child(1), "footer": v.get_child(2)}


func _last_bubble() -> Dictionary:
	var n := _bubble_nodes(_bubbles().back())
	return {"body": n["body"].text, "footer": n["footer"].text}


func _suggestion_texts() -> Array:
	return ui.get_node("%SuggestionsRow").get_children().filter(func(c): return not c.is_queued_for_deletion()).map(func(b): return b.text)


func _check(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
		print("  PASS ", label)
	else:
		_failed += 1
		print("  FAIL ", label)
