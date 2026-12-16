extends Node
## Two-player LAN session. The host owns combat and sends snapshots to the guest.

signal connected
signal connection_failed(message: String)
signal disconnected
signal input_received(snapshot: Dictionary)
signal state_received(snapshot: Dictionary)
signal announcement_received(message: String)
signal lobby_updated

const PORT := 7777
const ROOM_FILE := "user://local_room.json"
var active := false
var hosting := false
var join_code := ""
var guest_id := 0
var host_character := "aladdin"
var guest_character := "jafar"
var host_ready := false
var guest_ready := false


func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(func(): connected.emit())
	multiplayer.connection_failed.connect(func():
		close()
		connection_failed.emit("Could not connect. Keep the first game window open and check the code.")
	)
	multiplayer.server_disconnected.connect(func():
		close()
		disconnected.emit()
	)


func create_room() -> String:
	close()
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(PORT, 1)
	if err != OK:
		connection_failed.emit("Could not host on port %d: %s" % [PORT, error_string(err)])
		return ""
	multiplayer.multiplayer_peer = peer
	active = true
	hosting = true
	join_code = "%06d" % randi_range(100000, 999999)
	var file := FileAccess.open(ROOM_FILE, FileAccess.WRITE)
	if file == null:
		close()
		connection_failed.emit("Could not save the room code.")
		return ""
	file.store_string(JSON.stringify({"code": join_code, "port": PORT}))
	file.close()
	host_character = "aladdin"
	guest_character = "jafar"
	host_ready = false
	guest_ready = false
	return join_code


func join_room(code: String) -> bool:
	var entered := code.strip_edges()
	if entered.length() != 6 or not entered.is_valid_int():
		connection_failed.emit("Enter the six-digit code shown in the first window.")
		return false
	if not FileAccess.file_exists(ROOM_FILE):
		connection_failed.emit("No room is open on this computer.")
		return false
	var file := FileAccess.open(ROOM_FILE, FileAccess.READ)
	var room: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if not room is Dictionary or str(room.get("code", "")) != entered:
		connection_failed.emit("Room code not found. Check the first window.")
		return false
	close()
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client("127.0.0.1", PORT)
	if err != OK:
		connection_failed.emit("Could not join: %s" % error_string(err))
		return false
	multiplayer.multiplayer_peer = peer
	active = true
	hosting = false
	join_code = entered
	return true


func close() -> void:
	if hosting and FileAccess.file_exists(ROOM_FILE):
		var file := FileAccess.open(ROOM_FILE, FileAccess.READ)
		var room: Variant = JSON.parse_string(file.get_as_text())
		file.close()
		if room is Dictionary and str(room.get("code", "")) == join_code:
			DirAccess.remove_absolute(ProjectSettings.globalize_path(ROOM_FILE))
	if multiplayer.multiplayer_peer != null:
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = null
	active = false
	hosting = false
	join_code = ""
	guest_id = 0
	host_ready = false
	guest_ready = false


func has_guest() -> bool:
	return active and hosting and guest_id != 0


func _on_peer_connected(id: int) -> void:
	if hosting:
		guest_id = id
		connected.emit()
		lobby_updated.emit()


func _on_peer_disconnected(_id: int) -> void:
	close()
	disconnected.emit()


func choose_character(character_id: String) -> void:
	if not active or GameManager.get_character(character_id) == null:
		return
	if hosting:
		host_character = character_id
		host_ready = false
		_broadcast_lobby()
	else:
		guest_character = character_id
		guest_ready = false
		request_guest_choice.rpc_id(1, character_id, false)
	lobby_updated.emit()


func set_ready(value: bool) -> void:
	if not active:
		return
	if hosting:
		host_ready = value
		_broadcast_lobby()
	else:
		guest_ready = value
		request_guest_choice.rpc_id(1, guest_character, value)
	lobby_updated.emit()


@rpc("any_peer", "call_remote", "reliable")
func request_guest_choice(character_id: String, ready: bool) -> void:
	if not hosting or multiplayer.get_remote_sender_id() != guest_id or not character_id in ["aladdin", "jafar", "genie", "jasmine"]:
		return
	guest_character = character_id
	guest_ready = ready
	_broadcast_lobby()


func _broadcast_lobby() -> void:
	lobby_updated.emit()
	if has_guest():
		update_guest_lobby.rpc_id(guest_id, host_character, guest_character, host_ready, guest_ready)


@rpc("authority", "call_remote", "reliable")
func update_guest_lobby(p1_id: String, p2_id: String, ready1: bool, ready2: bool) -> void:
	if hosting or not active:
		return
	host_character = p1_id
	guest_character = p2_id
	host_ready = ready1
	guest_ready = ready2
	lobby_updated.emit()


func both_ready() -> bool:
	return has_guest() and host_ready and guest_ready


func return_to_lobby() -> void:
	if not has_guest():
		return
	host_ready = false
	guest_ready = false
	guest_return_to_lobby.rpc_id(guest_id)
	SceneManager.go_to(Constants.ScreenId.NETWORK_LOBBY)


@rpc("authority", "call_remote", "reliable")
func guest_return_to_lobby() -> void:
	if hosting or not active:
		return
	host_ready = false
	guest_ready = false
	SceneManager.go_to(Constants.ScreenId.NETWORK_LOBBY)


func begin_match(p1_id: String, p2_id: String, arena_id: String) -> void:
	if not has_guest():
		return
	guest_begin_match.rpc_id(guest_id, p1_id, p2_id, arena_id)


@rpc("authority", "call_remote", "reliable")
func guest_begin_match(p1_id: String, p2_id: String, arena_id: String) -> void:
	if hosting or not active:
		return
	GameManager.player_mode = GameManager.PLAYER_MODE_NETWORK
	GameManager.set_selected_characters(p1_id, p2_id)
	GameManager.set_selected_arena(arena_id)
	SceneManager.go_to(Constants.ScreenId.VS_LOADING)


@rpc("any_peer", "call_remote", "unreliable_ordered")
func send_input(snapshot: Dictionary) -> void:
	if hosting and multiplayer.get_remote_sender_id() == guest_id:
		input_received.emit(snapshot)


@rpc("authority", "call_remote", "unreliable_ordered")
func send_state(snapshot: Dictionary) -> void:
	if active and not hosting:
		state_received.emit(snapshot)


@rpc("authority", "call_remote", "reliable")
func send_match_result(summary: Dictionary) -> void:
	if active and not hosting:
		GameManager.set_match_summary(summary)
		SceneManager.go_to(Constants.ScreenId.MATCH_RESULT)


@rpc("authority", "call_remote", "reliable")
func send_announcement(message: String) -> void:
	if active and not hosting:
		announcement_received.emit(message)
