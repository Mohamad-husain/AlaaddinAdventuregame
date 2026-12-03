extends Node
## Centralized AudioManager routing Music and SFX through default_bus_layout.tres buses.

var _bgm_player: AudioStreamPlayer
var _sfx_players: Array[AudioStreamPlayer] = []
var _streams: Dictionary = {}
var _current_bgm_key: String = ""

const SFX_POOL_SIZE := 10
const SOUND_PATHS := {
	"bgm_menu": "res://assets/audio/music/bgm_menu.wav",
	"bgm_marketplace": "res://assets/audio/music/bgm_marketplace.wav",
	"bgm_palace": "res://assets/audio/music/bgm_palace.wav",
	"bgm_cave": "res://assets/audio/music/bgm_cave.wav",
	"bgm_desert": "res://assets/audio/music/bgm_desert.wav",
	"hover": "res://assets/audio/sfx/sfx_hover.wav",
	"click": "res://assets/audio/sfx/sfx_click.wav",
	"jump": "res://assets/audio/sfx/sfx_jump.wav",
	"land": "res://assets/audio/sfx/sfx_land.wav",
	"dash": "res://assets/audio/sfx/sfx_dash.wav",
	"light_attack": "res://assets/audio/sfx/sfx_light_attack.wav",
	"heavy_attack": "res://assets/audio/sfx/sfx_heavy_attack.wav",
	"hit": "res://assets/audio/sfx/sfx_hit.wav",
	"block": "res://assets/audio/sfx/sfx_block.wav",
	"special_wind": "res://assets/audio/sfx/sfx_special_wind.wav",
	"special_shadow": "res://assets/audio/sfx/sfx_special_shadow.wav",
	"special_cosmic": "res://assets/audio/sfx/sfx_special_cosmic.wav",
	"special_royal": "res://assets/audio/sfx/sfx_special_royal.wav",
	"countdown": "res://assets/audio/sfx/sfx_countdown.wav",
	"fight": "res://assets/audio/sfx/sfx_fight.wav",
	"round_win": "res://assets/audio/sfx/sfx_round_win.wav",
	"match_win": "res://assets/audio/sfx/sfx_match_win.wav",
	"draw": "res://assets/audio/sfx/sfx_draw.wav",
}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_load_streams()

	_bgm_player = AudioStreamPlayer.new()
	_bgm_player.bus = &"Music"
	_bgm_player.finished.connect(_on_bgm_finished)
	add_child(_bgm_player)

	for i in range(SFX_POOL_SIZE):
		var p := AudioStreamPlayer.new()
		p.bus = &"SFX"
		add_child(p)
		_sfx_players.append(p)


func _load_streams() -> void:
	for key in SOUND_PATHS:
		var path: String = SOUND_PATHS[key]
		if ResourceLoader.exists(path):
			_streams[key] = load(path)


func _on_bgm_finished() -> void:
	if _bgm_player.stream != null and DisplayServer.get_name() != "headless":
		_bgm_player.play()


func play_bgm(key: String = "bgm_menu") -> void:
	if DisplayServer.get_name() == "headless":
		return
	var stream = _streams.get(key)
	if stream == null:
		stream = _streams.get("bgm_menu")
	if stream == null:
		return
	if _current_bgm_key == key and _bgm_player.playing:
		return
	_current_bgm_key = key
	_bgm_player.stream = stream
	_bgm_player.play()


func stop_bgm() -> void:
	_current_bgm_key = ""
	if _bgm_player and _bgm_player.playing:
		_bgm_player.stop()


func play_sfx(key: String, pitch_jitter: float = 0.04) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var stream = _streams.get(key)
	if stream == null:
		return
	for p in _sfx_players:
		if not p.playing:
			p.stream = stream
			p.pitch_scale = randf_range(1.0 - pitch_jitter, 1.0 + pitch_jitter) if pitch_jitter > 0.0 else 1.0
			p.play()
			return
	_sfx_players[0].stream = stream
	_sfx_players[0].pitch_scale = 1.0
	_sfx_players[0].play()


func play_hover() -> void:
	play_sfx("hover", 0.02)


func play_click() -> void:
	play_sfx("click", 0.02)


