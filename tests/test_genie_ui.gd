extends SceneTree
## Headless test of the Genie Assistant screen (scenes/ai/GenieAssistant.tscn).
## Drives the real scene and AIService; the local model is disabled so it runs fast.
## The stale-answer case uses the backend at GENIE_TEST_BACKEND_URL (run a mock backend there),
## and the (slower) unreachable-backend path otherwise; both must never render the old answer.
## It never uses the default 127.0.0.1:8000, which may be a real Gemini backend with quota.
##
## Run: Godot_console --headless --path . --script res://tests/test_genie_ui.gd

const Bindings := preload("res://tests/input_binding_fixture.gd")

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
	ai = root.get_node("AIService")
	ai.provider_mode = "local" # set directly: never overwrite saved settings
	ai.local_model_enabled = false
	var test_url := OS.get_environment("GENIE_TEST_BACKEND_URL")
	ai.backend_url = test_url if not test_url.is_empty() else "http://127.0.0.1:8799"
	ai.rate_limiter.reset()
	ai.cache.clear()
	# Exact key names below assume the shipped defaults; the player's saved rebinding is set
	# aside in memory only and restored before quitting (user://settings.cfg is never written).
	var live_bindings := Bindings.snapshot()
	Bindings.apply_project_defaults()

	ui = load("res://scenes/ai/GenieAssistant.tscn").instantiate()
	root.add_child(ui)
	await process_frame

	var select: OptionButton = ui.get_node("%ProviderSelect")
	_check(select.item_count == 3 and select.selected == 0, "Provider selector shows Local/Online/Auto with Local selected")
	_check(ui.get_node("%BackendStatusLabel").text.contains("Local"), "Backend label explains Local mode")
	_check(_bubbles().size() == 1, "Welcome bubble shown")

	# 1) Verified-data answer with a source label
	_send("What are Player 1's controls?")
	await _idle()
	var last := _last_bubble()
	_check(last["body"].contains("Jump: W") and last["footer"].contains("Verified Game Guide"), "Controls answer rendered with 'Verified Game Guide' source")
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
	_check(last["footer"].contains("Offline FAQ"), "No provider -> answer labeled Offline FAQ (non-AI)")
	_check(ui.get_node("%BtnRetry").visible, "Retry offered after falling back to FAQ")

	# 4) Client cooldown shows a friendly note instead of hanging
	_send("Tell me about Jasmine.")
	await _idle()
	last = _last_bubble()
	_check(last["body"].contains("breather") and last["footer"] == "Not sent", "Rate-limited question shows a cooldown note")
	_check(not ui.get_node("%BtnSend").disabled, "Send re-enabled after a rejection")

	# 5) Stale answer after Clear is never rendered
	ai.rate_limiter.reset()
	ai.cache.clear()
	ai.provider_mode = "online"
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
	_check(last["footer"] == "Stopped by player", "Stop cancels an online request and labels the bubble (footer=%s)" % last["footer"])
	_check(not ui.get_node("%BtnStop").visible, "Stop hidden when idle")

	# 7) Offline FAQ button always works and is labeled non-AI
	ui._on_faq_pressed()
	last = _last_bubble()
	_check(last["footer"].contains("Offline FAQ"), "FAQ button answer labeled Offline FAQ")

	ai.provider_mode = "local"
	ui.queue_free()
	await process_frame
	Bindings.restore(live_bindings)
	print("GENIE_UI passed=%d failed=%d" % [_passed, _failed])
	print("GENIE_UI_RESULT=", "PASS" if _failed == 0 else "FAIL")
	quit(0 if _failed == 0 else 1)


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
