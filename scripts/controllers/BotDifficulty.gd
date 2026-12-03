class_name BotDifficulty
extends RefCounted
## Central tuning table for the offline combat AI (Player VS AI mode).
## Every behaviour difference between Easy, Medium and Hard lives here; BotController reads
## these numbers and nothing else. The bot never gets stat bonuses: it controls its fighter
## through the same input snapshot a human uses, so damage, speed, energy and cooldowns are
## identical on every difficulty.

const EASY := "easy"
const MEDIUM := "medium"
const HARD := "hard"
const DEFAULT := MEDIUM
const ORDER: Array[String] = [EASY, MEDIUM, HARD]

const DISPLAY_NAMES := {EASY: "Easy", MEDIUM: "Medium", HARD: "Hard"}

const DESCRIPTIONS := {
	EASY: "Slow reactions, rarely blocks, often misjudges distance",
	MEDIUM: "Balanced reactions, blocks and punishes sometimes",
	HARD: "Fast reactions, punishes mistakes, uses specials well",
}

## Field meanings:
## reaction_time      seconds between something happening and the bot perceiving it
## decision_interval  seconds between utility re-evaluations (plus up to 30% jitter)
## min_state_time     a chosen behaviour is kept at least this long (anti-oscillation)
## aggression         weight of approach/attack utilities (0..1)
## block_chance       chance to block an attack it perceives starting in range
## max_block_time     longest continuous block before it must let go (no permanent turtling)
## punish_chance      chance to attack an opponent it sees recovering in range
## projectile_evade   chance to jump/dash/block an incoming projectile it has seen
## special_use        chance to use the special when it is ready and useful
## heavy_ratio        share of close attacks that are heavy instead of light
## mistake_chance     chance a decision is replaced by a plausible but worse one
## spacing_error      +/- pixels of error when judging the preferred distance
## preferred_range    distance (px) it tries to keep in neutral
## attack_gap         minimum seconds between its own attack presses (no button spam)
## hazard_avoidance   chance to notice a lava / sand-pit hazard ahead and avoid it
## dash_use           chance to use a dash when approaching from far or escaping
## jump_use           chance to jump in / over when the utilities allow it
const PROFILES := {
	EASY: {
		"reaction_time": 0.45,
		"decision_interval": 0.34,
		"min_state_time": 0.40,
		"aggression": 0.40,
		"block_chance": 0.18,
		"max_block_time": 0.55,
		"punish_chance": 0.15,
		"projectile_evade": 0.15,
		"special_use": 0.20,
		"heavy_ratio": 0.15,
		"mistake_chance": 0.30,
		"spacing_error": 45.0,
		"preferred_range": 150.0,
		"attack_gap": 0.85,
		"hazard_avoidance": 0.55,
		"dash_use": 0.10,
		"jump_use": 0.10,
	},
	MEDIUM: {
		"reaction_time": 0.26,
		"decision_interval": 0.20,
		"min_state_time": 0.28,
		"aggression": 0.60,
		"block_chance": 0.45,
		"max_block_time": 0.80,
		"punish_chance": 0.50,
		"projectile_evade": 0.50,
		"special_use": 0.50,
		"heavy_ratio": 0.35,
		"mistake_chance": 0.12,
		"spacing_error": 20.0,
		"preferred_range": 120.0,
		"attack_gap": 0.50,
		"hazard_avoidance": 0.85,
		"dash_use": 0.30,
		"jump_use": 0.18,
	},
	HARD: {
		"reaction_time": 0.13,
		"decision_interval": 0.11,
		"min_state_time": 0.18,
		"aggression": 0.78,
		"block_chance": 0.78,
		"max_block_time": 1.00,
		"punish_chance": 0.90,
		"projectile_evade": 0.85,
		"special_use": 0.85,
		"heavy_ratio": 0.50,
		"mistake_chance": 0.03,
		"spacing_error": 6.0,
		"preferred_range": 100.0,
		"attack_gap": 0.30,
		"hazard_avoidance": 1.00,
		"dash_use": 0.50,
		"jump_use": 0.22,
	},
}


static func normalize(difficulty_id: String) -> String:
	var id := difficulty_id.strip_edges().to_lower()
	return id if PROFILES.has(id) else DEFAULT


static func get_profile(difficulty_id: String) -> Dictionary:
	return (PROFILES[normalize(difficulty_id)] as Dictionary).duplicate()


static func display_name(difficulty_id: String) -> String:
	return DISPLAY_NAMES[normalize(difficulty_id)]
