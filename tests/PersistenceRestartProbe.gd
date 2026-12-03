extends Node
## Two-process probe used to verify user:// settings and player data survive an application restart.

const SETTINGS_PROBE_PATH := "user://phase2_restart_probe.cfg"
const PLAYER_PROBE_PATH := "user://phase2_restart_probe.json"


func _ready() -> void:
	SettingsManager.settings_path = SETTINGS_PROBE_PATH
	GameManager.player_data_path = PLAYER_PROBE_PATH
	var args := OS.get_cmdline_user_args()
	if "--write" in args:
		_write_probe_values()
		get_tree().quit(0)
		return
	if "--read" in args:
		var passed := _verify_probe_values()
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SETTINGS_PROBE_PATH))
		DirAccess.remove_absolute(ProjectSettings.globalize_path(PLAYER_PROBE_PATH))
		print("PERSISTENCE_RESTART_PROBE=", "PASS" if passed else "FAIL")
		get_tree().quit(0 if passed else 1)
		return
	push_error("Pass --write or --read to the persistence restart probe.")
	get_tree().quit(2)


func _write_probe_values() -> void:
	SettingsManager.master_volume = 0.47
	SettingsManager.music_volume = 0.38
	SettingsManager.sfx_volume = 0.61
	SettingsManager.fullscreen = true
	SettingsManager.resolution = Vector2i(1600, 900)
	SettingsManager.screen_shake = false
	SettingsManager.custom_bindings["p1_jump"] = KEY_I
	SettingsManager.save_settings()
	GameManager.player_data = {
		"completed_matches": 4,
		"match_wins": 3,
		"match_losses": 1,
		"last_opponent_id": "jasmine",
		"last_arena_id": "desert",
	}
	GameManager.save_player_data()
	print("PERSISTENCE_RESTART_WRITE=PASS")


func _verify_probe_values() -> bool:
	SettingsManager.load_settings()
	SettingsManager._ensure_input_map_actions()
	GameManager.load_player_data()
	var jump_keys := InputMap.action_get_events("p1_jump")
	var jump_rebound := not jump_keys.is_empty() and jump_keys[0] is InputEventKey and (jump_keys[0] as InputEventKey).keycode == KEY_I
	return (
		is_equal_approx(SettingsManager.master_volume, 0.47)
		and is_equal_approx(SettingsManager.music_volume, 0.38)
		and is_equal_approx(SettingsManager.sfx_volume, 0.61)
		and SettingsManager.fullscreen
		and SettingsManager.resolution == Vector2i(1600, 900)
		and not SettingsManager.screen_shake
		and int(SettingsManager.custom_bindings.get("p1_jump", 0)) == KEY_I
		and jump_rebound
		and int(GameManager.player_data.get("completed_matches", 0)) == 4
		and int(GameManager.player_data.get("match_wins", 0)) == 3
		and int(GameManager.player_data.get("match_losses", 0)) == 1
		and GameManager.player_data.get("last_opponent_id") == "jasmine"
		and GameManager.player_data.get("last_arena_id") == "desert"
	)
