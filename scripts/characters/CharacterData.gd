class_name CharacterData
extends Resource
## Resource-based configuration for playable fighters in Aladdin: Battle of Agrabah.

@export var id: String = "aladdin"
@export var display_name: String = "Aladdin"
@export_multiline var description: String = ""
@export var lore_title: String = "Agile Arabian Adventurer"

@export var sprite_sheet_path: String = ""
@export var portrait_path: String = ""
@export var theme_color: Color = Color("#7B2CBF")
@export var accent_color: Color = Color("#F2B63D")
@export var p2_alt_tint: Color = Color("#FFE08A")

# Movement & Physics
@export var move_speed: float = 340.0
@export var back_walk_multiplier: float = 0.82
@export var jump_velocity: float = -760.0
@export var dash_speed: float = 700.0
@export var dash_duration: float = 0.20
@export var dash_cooldown: float = 0.65
@export var is_floating: bool = false

# Combat Stats
@export var max_health: float = 100.0
@export var max_energy: float = 100.0
@export var light_damage: float = 8.0
@export var heavy_damage: float = 16.0
@export var special_damage: float = 24.0
@export var special_energy_cost: float = 35.0
@export var special_cooldown: float = 2.0

# Magical Ability Metadata
@export var ability_names: PackedStringArray = PackedStringArray()
@export var special_kind: String = "wind_burst" # wind_burst, shadow_orb, cosmic_wave, royal_spin
@export var special_sfx_key: String = "special_wind"
@export var projectile_frame: int = 0
