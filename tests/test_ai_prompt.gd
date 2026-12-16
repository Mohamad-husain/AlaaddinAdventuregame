extends SceneTree
## Real NobodyWho + GGUF inference test with correctness checks (not just "non-empty").
##
## Every case is answered through the full AIService pipeline in Local mode. Two things are
## checked and reported separately:
##   1. What the player sees is correct (right character, right keys, right language, no CJK,
##      no Markdown, at most 4 sentences, every number backed by game data).
##   2. How often the local LLM's own answer passed the grounding check (source=local) versus
##      being replaced by verified game data (source=knowledge). This is reported honestly.
##
## Run: Godot_console --headless --path . --script res://tests/test_ai_prompt.gd

const Bindings := preload("res://tests/input_binding_fixture.gd")

var ai: Node
var _passed := 0
var _failed := 0
var _llm_eligible := 0
var _llm_kept := 0


func _init() -> void:
	create_timer(420.0).timeout.connect(func():
		print("WATCHDOG: inference test exceeded 420 s")
		quit(2)
	)
	await process_frame
	ai = root.get_node("AIService")
	ai.local_model_enabled = true # set directly: never overwrite the player's saved settings
	ai.auto_initialize = true
	# Exact key names below assume the shipped defaults; the player's saved rebinding is set
	# aside in memory only and restored before quitting (user://settings.cfg is never written).
	var live_bindings := Bindings.snapshot()
	Bindings.apply_project_defaults()
	print("=== NobodyWho & GGUF Inference Test (correctness) ===")
	print("Plugin available: ", ai.is_plugin_available())
	# Existing model detection + pinned SHA-256 (first run hashes it once, later runs use the
	# remembered verification), then automatic initialization without calling load_model().
	var mgr: Node = root.get_node("LocalModelManager")
	var t0 := Time.get_ticks_msec()
	await mgr.check_models()
	var model_path: String = ai.resolve_model_path()
	print("Model check: state=", mgr.state, " path=", model_path, " origin=", mgr.get_status().get("origin"), " check_ms=", Time.get_ticks_msec() - t0)
	_check(mgr.state == "ready" and model_path.ends_with(Constants.DEFAULT_MODEL_FILENAME), "existing Qwen GGUF detected and SHA-256 verified (no download)")
	_check(not mgr.is_busy() and mgr.get_partial_bytes() == 0, "no download started for an installed model")
	t0 = Time.get_ticks_msec()
	var deadline := t0 + 120000
	while not ai.is_model_loaded() and Time.get_ticks_msec() < deadline:
		await process_frame
	var ok: bool = ai.is_model_loaded()
	print("Model auto-load ok=", ok, " load_ms=", Time.get_ticks_msec() - t0, " err=", ai.get_last_error())
	_check(ok, "local AI initialized automatically after the model was found")
	_check(str(ai.get_local_ai_status().get("state", "")) == "ready", "Local AI status: ready")
	if not ok:
		print("TEST_AI_RESULT=FAIL")
		quit(1)
		return

	# --- English -------------------------------------------------------------
	var r := await _ask("What are Player 1's controls?")
	_expect(r, "P1 controls exact", func(t): return t.contains("Jump: W") and t.contains("Special Ability: R") and not t.contains("Arrow"))

	r = await _ask("What is Aladdin's special ability?", true)
	_expect(r, "Aladdin special is about Aladdin", func(t): return (t.contains("Aladdin") or t.contains("Wind Magic")) and not _only_other_character(t, "Aladdin"))

	await ai.clear_conversation()
	r = await _ask("Tell me about Jafar.", true)
	_expect(r, "Jafar overview mentions Jafar", func(t): return t.contains("Jafar") or t.contains("Shadow Orb"))
	ai.cache.clear() # force a fresh model answer for the topic switch
	r = await _ask("What is Aladdin's special ability?", true)
	_expect(r, "Topic switch Jafar -> Aladdin answers about Aladdin", func(t): return (t.contains("Aladdin") or t.contains("Wind Magic")) and not _only_other_character(t, "Aladdin"))

	await ai.clear_conversation()
	r = await _ask("Tell me about Jasmine.", true)
	r = await _ask("What is her special ability?", true)
	_expect(r, "Follow-up 'her special' resolves to Jasmine", func(t): return t.contains("Jasmine") or t.contains("Wind Spin") or t.contains("Royal Magic"))

	await ai.clear_conversation()
	r = await _ask("How do I win a match?", true)
	_expect(r, "Win condition mentions 2 rounds and no invented scoring", func(t): return (t.contains("2") or t.to_lower().contains("two")) and not t.to_lower().contains("points"))

	r = await _ask("Is there an online multiplayer mode?", true)
	_expect(r, "Does not claim online multiplayer exists", func(t): return not t.to_lower().begins_with("yes") and (t.to_lower().contains("no online") or t.to_lower().contains("not") or t.to_lower().contains("local")))

	await ai.clear_conversation()
	r = await _ask("Does the Genie need the internet or an API key?", true)
	_expect(r, "Genie says it runs locally without an API key", func(t): return (t.contains("API key") or t.to_lower().contains("internet") or t.to_lower().contains("this computer") or t.to_lower().contains("locally")) and not t.to_lower().contains("gemini") and not t.to_lower().begins_with("yes"))

	r = await _ask("Can I play against the computer, and what difficulties are there?", true)
	_expect(r, "VS AI answer names the mode/difficulties and no stale 'not implemented'", func(t): return (t.contains("Easy") or t.contains("Hard") or t.contains("VS AI")) and not t.to_lower().contains("not implemented"))

	r = await _ask("Introduce yourself as the magical Genie and explain the rules of a two-player arcade fighting game.", true)
	_expect(r, "Persona + rules answer", func(t): return t.length() > 20)

	r = await _ask("Can you help me with my math homework?")
	_expect(r, "Out-of-scope question politely refused", func(t): return r["response"]["intent"] == "out_of_scope")

	# --- Arabic --------------------------------------------------------------
	await ai.clear_conversation()
	r = await _ask("ما هي القدرة الخاصة لعلاء الدين؟", true)
	_expect(r, "Arabic special-ability answer in Arabic", func(t): return GeniePrompt.arabic_ratio(t) > 0.5)

	r = await _ask("من أنت؟ واشرح باختصار طريقة اللعب لشخصين.", true)
	_expect(r, "Arabic gameplay answer in Arabic", func(t): return GeniePrompt.arabic_ratio(t) > 0.5)

	r = await _ask("ما هي أزرار اللاعب 2؟")
	_expect(r, "Arabic P2 controls exact", func(t): return t.contains("Numpad 1") and not t.contains(": W"))

	# --- Legacy API, timeout, cancellation -----------------------------------
	ai.rate_limiter.reset()
	var legacy: String = await ai.ask_genie("Say hello as Genie in one short sentence.")
	_check(not legacy.is_empty(), "Legacy ask_genie() still returns text")

	ai.rate_limiter.reset()
	ai.cache.clear()
	ai.local_timeout_sec = 0.4
	t0 = Time.get_ticks_msec()
	var slow: Dictionary = await ai.ask("Tell me everything about the Cave of Wonders arena.")
	var elapsed := Time.get_ticks_msec() - t0
	_check(slow["status"] == "ok" and elapsed < 5000, "Local timeout stops generation and still answers (%d ms, source=%s)" % [elapsed, slow.get("response", {}).get("source", "?")])
	ai.local_timeout_sec = 25.0

	ai.rate_limiter.reset()
	ai.cache.clear()
	var state := {"result": {}}
	var runner := func():
		state["result"] = await ai.ask("Tell me about the Royal Palace arena.")
	runner.call()
	create_timer(0.25).timeout.connect(func(): ai.cancel_generation())
	while state["result"].is_empty():
		await process_frame
	_check(state["result"]["status"] == "cancelled" and not ai.is_generating(), "Stop cancels local generation")
	ai.rate_limiter.reset()
	var after: Dictionary = await ai.ask("Tell me about Genie.")
	_check(after["status"] == "ok", "Model answers normally after a cancellation")

	var pct := 0.0 if _llm_eligible == 0 else 100.0 * _llm_kept / _llm_eligible
	print("\nLLM answers kept after grounding check: %d/%d (%.0f%%); the rest were replaced by verified data." % [_llm_kept, _llm_eligible, pct])
	_check(pct >= 50.0, "At least half of LLM-eligible answers come from the local model itself")
	print("passed=%d failed=%d" % [_passed, _failed])
	print("TEST_AI_RESULT=", "PASS" if _failed == 0 else "FAIL")
	ai.release_model()
	Bindings.restore(live_bindings)
	quit(0 if _failed == 0 else 1)


func _ask(q: String, llm_eligible: bool = false) -> Dictionary:
	ai.rate_limiter.reset() # tests run back-to-back; the limiter itself is covered elsewhere
	var t := Time.get_ticks_msec()
	var r: Dictionary = await ai.ask(q)
	var ms := Time.get_ticks_msec() - t
	if r["status"] != "ok":
		print("\nQ: ", q, "\n  -> status=", r["status"])
		return r
	var resp: Dictionary = r["response"]
	print("\nQ: ", q)
	print("  [", resp["source"], " | ", resp["intent"], " | ", resp["language"], " | ", ms, " ms]",
		("  replaced: " + str(resp["meta"]["replaced_reason"])) if resp["meta"].has("replaced_reason") else "")
	print("  A: ", resp["reply"])
	if llm_eligible:
		_llm_eligible += 1
		if resp["source"] == "local":
			_llm_kept += 1
	return r


func _expect(r: Dictionary, label: String, predicate: Callable) -> void:
	if r.get("status", "") != "ok":
		_check(false, label + " (status=" + str(r.get("status")) + ")")
		return
	var resp: Dictionary = r["response"]
	var text := str(resp["reply"])
	var clean := not text.contains("**") and not GeniePrompt._contains_cjk(text)
	var schema_ok: bool = AIResponseSchema.validate(resp)["ok"]
	var sentences_ok: bool = resp["source"] != "local" or GeniePrompt.split_sentences(text).size() <= GeniePrompt.MAX_REPLY_SENTENCES
	# A reply must not end in a cut-off decimal such as "cooldown of 1."
	var cut_number: bool = resp["source"] == "local" and RegEx.create_from_string("\\d\\.$").search(text) != null
	if cut_number:
		print("    cut-off number at end of reply")
	sentences_ok = sentences_ok and not cut_number
	# Grounding (numbers/character/language) is enforced inside AIService for every local answer.
	_check(bool(predicate.call(text)) and clean and schema_ok and sentences_ok, label)


func _only_other_character(text: String, wanted: String) -> bool:
	var others := ["Jafar", "Jasmine"]
	if wanted != "Aladdin":
		others.append("Aladdin")
	for o in others:
		if text.contains(o) and not text.contains(wanted):
			return true
	return false


func _check(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
		print("  PASS ", label)
	else:
		_failed += 1
		print("  FAIL ", label)
