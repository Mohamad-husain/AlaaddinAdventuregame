extends RefCounted
## Test-only helper: isolates tests from the player's saved key bindings.
##
## SettingsManager applies the bindings saved in user://settings.cfg to the InputMap at startup.
## Tests that expect exact key names switch the InputMap (in memory only) to the shipped
## defaults from project.godot, then restore the player's live bindings afterwards.
## Nothing here calls SettingsManager or writes user://settings.cfg.

const PLAYER_PREFIXES: Array[String] = ["p1_", "p2_"]
const EXTRA_ACTIONS: Array[String] = ["pause_game", "toggle_fullscreen", "ui_confirm"]
const SETTINGS_FILE := "user://settings.cfg"


static func _is_covered(action: StringName) -> bool:
	var a := String(action)
	for p in PLAYER_PREFIXES:
		if a.begins_with(p):
			return true
	return EXTRA_ACTIONS.has(a)


## action -> Array[InputEvent] (deep copies) of the current live InputMap.
static func snapshot() -> Dictionary:
	var snap := {}
	for action in InputMap.get_actions():
		if _is_covered(action):
			var evs: Array = []
			for ev in InputMap.action_get_events(action):
				evs.append(ev.duplicate(true))
			snap[String(action)] = evs
	return snap


static func restore(snap: Dictionary) -> void:
	for action in snap:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		InputMap.action_erase_events(action)
		for ev in snap[action]:
			InputMap.action_add_event(action, (ev as InputEvent).duplicate(true))


## Replaces covered actions with the defaults shipped in project.godot. Returns how many were set.
static func apply_project_defaults() -> int:
	var n := 0
	for action in InputMap.get_actions():
		if not _is_covered(action):
			continue
		var key := "input/" + String(action)
		if not ProjectSettings.has_setting(key):
			continue
		var setting: Variant = ProjectSettings.get_setting(key)
		if not (setting is Dictionary) or not setting.has("events"):
			continue
		InputMap.action_erase_events(action)
		for ev in setting["events"]:
			if ev is InputEvent:
				InputMap.action_add_event(action, (ev as InputEvent).duplicate(true))
		n += 1
	return n


## Rebinds an action to one key the same way SettingsManager does for a saved custom binding.
static func bind_single_key(action: String, keycode: Key) -> void:
	InputMap.action_erase_events(action)
	var ev := InputEventKey.new()
	ev.keycode = keycode
	InputMap.action_add_event(action, ev)


## Comparable text form of a snapshot (used to prove the live bindings were restored exactly).
static func describe(snap: Dictionary) -> String:
	var keys := snap.keys()
	keys.sort()
	var parts: Array[String] = []
	for action in keys:
		var evs: Array[String] = []
		for ev in snap[action]:
			evs.append((ev as InputEvent).as_text() + "@" + str(ev.get("location")))
		parts.append("%s=[%s]" % [action, ", ".join(evs)])
	return "; ".join(parts)


## MD5 of the player's saved settings file ("" if it does not exist).
static func settings_file_md5() -> String:
	return FileAccess.get_md5(SETTINGS_FILE) if FileAccess.file_exists(SETTINGS_FILE) else ""
