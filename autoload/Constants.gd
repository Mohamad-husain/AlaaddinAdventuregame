extends Node
## Shared game constants, balance defaults, palette colors, enumerations, and resolution presets.

const GAME_TITLE: String = "Aladdin: Battle of Agrabah"
const GAME_VERSION: String = "1.0.0"

# Gameplay Balance & Match Defaults
const DEFAULT_HEALTH: float = 100.0
const DEFAULT_ENERGY: float = 100.0
const STARTING_ENERGY: float = 40.0
const ENERGY_REGEN_PER_SEC: float = 5.5
const ROUND_DURATION: float = 60.0
const REQUIRED_ROUND_WINS: int = 2
const MAX_ROUNDS: int = 3

# Shared Grid & Arena Physics Configuration
const TILE_SIZE: int = 32
const DEFAULT_RESOLUTION := Vector2i(1280, 720)
const TARGET_FPS: int = 60
const GRAVITY: float = 1950.0
const ARENA_GROUND_Y: float = 576.0 # Tile row 18 * 32px
const ARENA_LEFT_BOUND: float = 64.0
const ARENA_RIGHT_BOUND: float = 1216.0
const PLAYER_PUSH_SPACING: float = 54.0

# Persistence
const SETTINGS_PATH: String = "user://settings.cfg"
const DEFAULT_MODEL_FILENAME: String = "qwen2.5-1.5b-instruct-q4_k_m.gguf"

# Resolution options for Settings
const RESOLUTION_OPTIONS: Array[Vector2i] = [
	Vector2i(1280, 720),
	Vector2i(1600, 900),
	Vector2i(1920, 1080),
	Vector2i(960, 540),
]

# Color Palette (Arabian Fantasy: Dark Navy, Gold, Purple, Turquoise)
const COLOR_NAVY_DARK := Color("#0B1021")
const COLOR_NAVY := Color("#16203C")
const COLOR_NAVY_MID := Color("#24335C")
const COLOR_GOLD := Color("#F2B63D")
const COLOR_GOLD_BRIGHT := Color("#FFF099")
const COLOR_PURPLE := Color("#7B2CBF")
const COLOR_PURPLE_BRIGHT := Color("#C77DFF")
const COLOR_TURQUOISE := Color("#25B5A6")
const COLOR_TURQUOISE_BRIGHT := Color("#72F7EA")
const COLOR_CRIMSON := Color("#D9434E")
const COLOR_WHITE := Color("#FFFDF5")
const COLOR_SAND_LIGHT := Color("#F4D89B")

enum MatchState {
	LOADING,
	COUNTDOWN,
	PLAYING,
	PAUSED,
	ROUND_END,
	MATCH_END,
}

enum FighterState {
	IDLE,
	MOVING,
	JUMPING,
	FALLING,
	CROUCHING,
	DASHING,
	ATTACKING,
	BLOCKING,
	SPECIAL,
	RECOVERING,
	DEFEATED,
	VICTORY,
}

enum ScreenId {
	SPLASH,
	MAIN_MENU,
	CHAR_SELECT,
	ARENA_SELECT,
	VS_LOADING,
	GAMEPLAY,
	MATCH_RESULT,
	GENIE_AI,
	HOW_TO_PLAY,
	SETTINGS,
	CREDITS,
}


static func match_state_name(state: MatchState) -> String:
	match state:
		MatchState.LOADING:
			return "LOADING"
		MatchState.COUNTDOWN:
			return "COUNTDOWN"
		MatchState.PLAYING:
			return "PLAYING"
		MatchState.PAUSED:
			return "PAUSED"
		MatchState.ROUND_END:
			return "ROUND_END"
		MatchState.MATCH_END:
			return "MATCH_END"
	return "UNKNOWN"


static func fighter_state_name(state: FighterState) -> String:
	match state:
		FighterState.IDLE:
			return "IDLE"
		FighterState.MOVING:
			return "MOVING"
		FighterState.JUMPING:
			return "JUMPING"
		FighterState.FALLING:
			return "FALLING"
		FighterState.CROUCHING:
			return "CROUCHING"
		FighterState.DASHING:
			return "DASHING"
		FighterState.ATTACKING:
			return "ATTACKING"
		FighterState.BLOCKING:
			return "BLOCKING"
		FighterState.SPECIAL:
			return "SPECIAL"
		FighterState.RECOVERING:
			return "RECOVERING"
		FighterState.DEFEATED:
			return "DEFEATED"
		FighterState.VICTORY:
			return "VICTORY"
	return "UNKNOWN"
