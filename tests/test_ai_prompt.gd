extends SceneTree
## Tests real NobodyWho GDExtension model loading and English + Arabic prompt inference.

func _init() -> void:
	await process_frame
	var ai := root.get_node("AIService")
	print("=== NobodyWho & GGUF Inference Test ===")
	print("Plugin available: ", ai.is_plugin_available())
	var model_path: String = ai.resolve_model_path()
	print("Resolved model path: ", model_path, " exists=", FileAccess.file_exists(model_path))

	var t0 := Time.get_ticks_msec()
	var ok: bool = await ai.load_model()
	var load_ms := Time.get_ticks_msec() - t0
	print("Model load ok=", ok, " load_ms=", load_ms, " err=", ai.get_last_error())
	if not ok:
		quit(1)
		return

	var p1 := "Introduce yourself as the magical Genie and explain the rules of a two-player arcade fighting game."
	var t1 := Time.get_ticks_msec()
	var r1: String = await ai.ask_genie(p1)
	var gen1_ms := Time.get_ticks_msec() - t1
	print("\n--- ENGLISH PROMPT (", gen1_ms, " ms) ---")
	print(r1)

	var p2 := "من أنت؟ واشرح باختصار طريقة اللعب لشخصين."
	var t2 := Time.get_ticks_msec()
	var r2: String = await ai.ask_genie(p2)
	var gen2_ms := Time.get_ticks_msec() - t2
	print("\n--- ARABIC PROMPT (", gen2_ms, " ms) ---")
	print(r2)

	var pass_ok := (not r1.is_empty()) and (not r2.is_empty())
	print("\nTEST_AI_RESULT=", "PASS" if pass_ok else "FAIL")
	ai.release_model()
	quit(0 if pass_ok else 1)
