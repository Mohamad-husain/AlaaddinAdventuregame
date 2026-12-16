extends Node
## Run two Godot instances with -- --net-host and -- --net-guest.

var host := false
var got_input := false
var got_state := false
var peer_ready := false
var battle_node: Node


func _ready() -> void:
	host = "--net-host" in OS.get_cmdline_user_args()
	NetworkManager.connection_failed.connect(func(message: String): _fail(message))
	NetworkManager.input_received.connect(func(_snapshot: Dictionary): got_input = true)
	NetworkManager.state_received.connect(func(_snapshot: Dictionary): got_state = true)
	NetworkManager.connected.connect(func():
		peer_ready = true
		print("NETWORK_CONNECTED role=", "host" if host else "guest")
		NetworkManager.choose_character("genie" if host else "jasmine")
		NetworkManager.set_ready(true)
		_start_battle.call_deferred()
	)
	if host:
		if NetworkManager.create_room().is_empty():
			_fail("Host failed")
			return
	else:
		var room: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(NetworkManager.ROOM_FILE))
		if not NetworkManager.join_room(str(room.get("code", ""))):
			_fail("Guest failed")
			return
	print("NETWORK_STARTED role=", "host" if host else "guest")
	_run()


func _run() -> void:
	for i in range(200):
		await get_tree().create_timer(0.05).timeout
		var moved: bool = battle_node != null and battle_node.get("p2_fighter") != null and battle_node.get("p2_fighter").global_position.x > 955.0
		var ready := NetworkManager.host_ready and NetworkManager.guest_ready and NetworkManager.host_character == "genie" and NetworkManager.guest_character == "jasmine"
		if moved and ready and ((host and got_input) or (not host and got_state)):
			await get_tree().create_timer(0.5).timeout
			print("NETWORK_SMOKE_PASS role=", "host" if host else "guest")
			await get_tree().create_timer(2.0 if host else 0.5).timeout
			get_tree().quit(0)
			return
	_fail("Timed out waiting for peer data")


func _start_battle() -> void:
	GameManager.player_mode = GameManager.PLAYER_MODE_NETWORK
	GameManager.set_selected_characters("aladdin", "jafar")
	GameManager.set_selected_arena("marketplace")
	var battle: Node = load("res://scenes/gameplay/BattleScene.tscn").instantiate()
	battle.set("auto_navigate_on_match_end", false)
	add_child(battle)
	battle_node = battle
	if not host:
		Input.action_press("p1_move_right")
	var on_disconnect := Callable(battle, "_on_network_disconnected")
	if NetworkManager.disconnected.is_connected(on_disconnect):
		NetworkManager.disconnected.disconnect(on_disconnect)


func _fail(message: String) -> void:
	push_error("NETWORK_SMOKE_FAIL: " + message)
	NetworkManager.close()
	get_tree().quit(1)
