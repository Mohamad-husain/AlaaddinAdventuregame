class_name GameKnowledge
extends RefCounted
## Single source of verified game facts for the Genie assistant (English + Arabic).
##
## Facts are read at runtime from the authoritative project data wherever possible:
##   - Character stats/abilities: res://resources/characters/*.tres (CharacterData)
##   - Arenas:                     res://resources/arenas/*.tres (ArenaData)
##   - Match/energy constants:     autoload/Constants.gd
##   - Controls:                   the live InputMap (reflects Settings key rebinding)
## Mechanics that only exist as code are mirrored below with a comment naming the source.
## Never add facts here that are not backed by the project files.

const KNOWLEDGE_VERSION := "2026.12.16-1" # fully local Genie (no cloud, no API keys)

const CHARACTER_IDS: Array[String] = ["aladdin", "jafar", "genie", "jasmine"]
const ARENA_IDS: Array[String] = ["marketplace", "palace", "cave", "desert"]

# --- Code-derived mechanics (keep in sync with the referenced scripts) ---
const BLOCK_DAMAGE_REDUCTION_PCT := 75        # Fighter.receive_hit: final_damage *= 0.25 while blocking
const MYSTIC_SHIELD_REDUCTION_PCT := 45       # Fighter.receive_hit: final_damage *= 0.55 while shield active
const MYSTIC_SHIELD_SECONDS := 2.4            # Fighter._execute_special_payload (shadow_orb)
const WIND_SPIN_DAMAGE_FACTOR := 0.75         # Fighter._on_hitbox_area_entered (special_spin)
const ENERGY_ON_HIT_LANDED := 10              # Fighter.register_outgoing_hit
const ENERGY_ON_HIT_TAKEN := 7                # Fighter.receive_hit (unblocked)
const ENERGY_ON_BLOCK := 5                    # Fighter.receive_hit (blocked)
const COMBO_WINDOW_SECONDS := 1.6             # Fighter.COMBO_WINDOW
const FAST_PROJECTILE_IDS: Array[String] = ["aladdin", "jasmine"]  # BattleScene: speed 690 vs 610
const CAVE_LAVA_DAMAGE := 16                  # ArenaBase._build_world_geometry (cave)
const DESERT_SAND_PIT_DAMAGE := 12            # ArenaBase._build_world_geometry (desert)

const CHARACTER_NAMES_AR := {
	"aladdin": "علاء الدين",
	"jafar": "جعفر",
	"genie": "الجني",
	"jasmine": "ياسمين",
}

const ARENA_NAMES_AR := {
	"marketplace": "سوق أغرابة",
	"palace": "القصر الملكي",
	"cave": "كهف العجائب",
	"desert": "الصحراء العربية",
}

const ABILITY_NAMES_AR := {
	"Wind Magic": "سحر الرياح",
	"Sand Dash": "اندفاعة الرمال",
	"Lamp Energy Burst": "انفجار طاقة المصباح",
	"Shadow Orb": "كرة الظل",
	"Mystic Shield": "الدرع السحري",
	"Sandstorm": "العاصفة الرملية",
	"Magical Energy Wave": "موجة الطاقة السحرية",
	"Illusion": "الوهم",
	"Cosmic Burst": "الانفجار الكوني",
	"Wind Spin": "دوامة الرياح",
	"Royal Magic": "السحر الملكي",
	"Mirage Dash": "اندفاعة السراب",
}

# Ordered control rows: [action suffix, English label, Arabic label]
const CONTROL_ROWS := [
	["move_left", "Move Left", "التحرك يساراً"],
	["move_right", "Move Right", "التحرك يميناً"],
	["jump", "Jump", "القفز"],
	["crouch", "Crouch", "الانحناء"],
	["light_attack", "Light Attack", "هجوم خفيف"],
	["heavy_attack", "Heavy Attack", "هجوم قوي"],
	["block", "Block", "الصد"],
	["special", "Special Ability", "القدرة الخاصة"],
	["dash", "Dash", "الاندفاع"],
	["confirm", "Confirm (menus)", "التأكيد في القوائم"],
]

static var _char_cache: Dictionary = {}
static var _arena_cache: Dictionary = {}


# ---------------------------------------------------------------------------
# Data access
# ---------------------------------------------------------------------------

static func get_character(cid: String) -> Resource:
	if _char_cache.has(cid):
		return _char_cache[cid]
	var path := "res://resources/characters/%s.tres" % cid
	var res: Resource = load(path) if ResourceLoader.exists(path) else null
	if res != null:
		_char_cache[cid] = res
	return res


static func get_arena(aid: String) -> Resource:
	if _arena_cache.has(aid):
		return _arena_cache[aid]
	var path := "res://resources/arenas/%s.tres" % aid
	var res: Resource = load(path) if ResourceLoader.exists(path) else null
	if res != null:
		_arena_cache[aid] = res
	return res


static func character_name(cid: String, lang: String = "en") -> String:
	if lang == "ar":
		return str(CHARACTER_NAMES_AR.get(cid, cid))
	var c := get_character(cid)
	return str(c.get("display_name")) if c != null else cid.capitalize()


static func arena_name(aid: String, lang: String = "en") -> String:
	if lang == "ar":
		return str(ARENA_NAMES_AR.get(aid, aid))
	var a := get_arena(aid)
	return str(a.get("display_name")) if a != null else aid.capitalize()


static func ability_name(en_name: String, lang: String) -> String:
	if lang == "ar" and ABILITY_NAMES_AR.has(en_name):
		return "%s (%s)" % [ABILITY_NAMES_AR[en_name], en_name]
	return en_name


## Version string that changes whenever facts the cache may depend on change
## (knowledge version + current key bindings), so stale cached answers are never reused.
static func get_fingerprint() -> String:
	var parts: Array[String] = [KNOWLEDGE_VERSION]
	for p in [1, 2]:
		for row in CONTROL_ROWS:
			parts.append(get_action_keys_text("p%d_%s" % [p, row[0]], "en"))
	return str("|".join(parts).hash())


# ---------------------------------------------------------------------------
# Controls (from the live InputMap)
# ---------------------------------------------------------------------------

static func key_event_label(ev: InputEventKey) -> String:
	var kc: int = ev.keycode if ev.keycode != KEY_NONE else ev.physical_keycode
	if kc == KEY_SHIFT:
		if ev.location == KEY_LOCATION_LEFT:
			return "Left Shift"
		if ev.location == KEY_LOCATION_RIGHT:
			return "Right Shift"
		return "Shift"
	match kc:
		KEY_UP: return "Up Arrow"
		KEY_DOWN: return "Down Arrow"
		KEY_LEFT: return "Left Arrow"
		KEY_RIGHT: return "Right Arrow"
		KEY_SLASH: return "/"
		KEY_KP_ENTER: return "Numpad Enter"
		KEY_ESCAPE: return "Esc"
	var s := OS.get_keycode_string(kc)
	if s.begins_with("Kp "):
		s = "Numpad " + s.substr(3)
	return s


static func get_action_key_list(action: String) -> Array[String]:
	var out: Array[String] = []
	if not InputMap.has_action(action):
		return out
	for ev in InputMap.action_get_events(action):
		if ev is InputEventKey:
			var label := key_event_label(ev)
			if not label.is_empty() and not out.has(label):
				out.append(label)
	return out


static func get_action_keys_text(action: String, lang: String = "en") -> String:
	var keys := get_action_key_list(action)
	if keys.is_empty():
		return "غير مضبوط" if lang == "ar" else "unbound"
	return (" أو " if lang == "ar" else " or ").join(keys)


static func get_controls_text(player: int, lang: String = "en") -> String:
	var lines: Array[String] = []
	for row in CONTROL_ROWS:
		var label: String = row[2] if lang == "ar" else row[1]
		lines.append("%s: %s" % [label, get_action_keys_text("p%d_%s" % [player, row[0]], lang)])
	var sep := "، " if lang == "ar" else ", "
	return sep.join(lines)


static func get_general_controls_text(lang: String = "en") -> String:
	var pause := get_action_keys_text("pause_game", lang)
	var fs := get_action_keys_text("toggle_fullscreen", lang)
	if lang == "ar":
		return "الإيقاف المؤقت أو الرجوع: %s، ملء الشاشة: %s. يدعم اللعب أيضاً يدَي تحكم: الأولى للاعب 1 والثانية للاعب 2." % [pause, fs]
	return "Pause/Back: %s, Fullscreen: %s. Gamepads also work: controller 1 is Player 1, controller 2 is Player 2." % [pause, fs]


# ---------------------------------------------------------------------------
# Characters
# ---------------------------------------------------------------------------

static func get_special_text(cid: String, lang: String = "en") -> String:
	var c := get_character(cid)
	if c == null:
		return ""
	var names: PackedStringArray = c.get("ability_names")
	var main_ability: String = names[0] if names.size() > 0 else "Magic"
	var kind := str(c.get("special_kind"))
	var dmg := int(round(float(c.get("special_damage"))))
	var cost := int(round(float(c.get("special_energy_cost"))))
	var cd := float(c.get("special_cooldown"))
	var fast := FAST_PROJECTILE_IDS.has(cid)
	var n := character_name(cid, lang)
	if lang == "ar":
		# Written as natural Modern Standard Arabic: the model copies this wording.
		var t := "القدرة الخاصة لدى %s هي %s، وهي قذيفة تُسبب ضرراً مقداره %d وتكلّف %d من الطاقة، ويمكن استخدامها مجدداً بعد %s ثانية" % [n, ability_name(main_ability, lang), dmg, cost, _trim_num(cd)]
		t += "، وهي من القذائف السريعة." if fast else "."
		if kind == "shadow_orb":
			t += " وعند استخدامها يُفعّل %s الدرع السحري (Mystic Shield) الذي يقلل الضرر الذي يتلقاه بنسبة %d%% لمدة %s ثانية." % [n, MYSTIC_SHIELD_REDUCTION_PCT, _trim_num(MYSTIC_SHIELD_SECONDS)]
		elif kind == "royal_spin":
			t += " كما تُطلق %s دوامة رياح (Wind Spin) قريبة المدى تُسبب ضرراً مقداره %d." % [n, int(round(dmg * WIND_SPIN_DAMAGE_FACTOR))]
		return t
	var e := "%s's special fires a %s projectile that deals %d damage. It costs %d energy and has a %.2f second cooldown" % [n, main_ability, dmg, cost, cd]
	e += (", and it is one of the fast projectiles." if fast else ".")
	if kind == "shadow_orb":
		e += " It also activates Mystic Shield, cutting damage taken by %d%% for %.1f seconds." % [MYSTIC_SHIELD_REDUCTION_PCT, MYSTIC_SHIELD_SECONDS]
	elif kind == "royal_spin":
		e += " It also triggers a close-range Wind Spin that deals %d damage." % int(round(dmg * WIND_SPIN_DAMAGE_FACTOR))
	return e


static func get_special_key_text(lang: String = "en") -> String:
	var line := "زر القدرة الخاصة: اللاعب 1 %s، اللاعب 2 %s." if lang == "ar" else "Special button: Player 1 presses %s, Player 2 presses %s."
	return line % [get_action_keys_text("p1_special", lang), get_action_keys_text("p2_special", lang)]


static func get_character_text(cid: String, lang: String = "en") -> String:
	var c := get_character(cid)
	if c == null:
		return ""
	var names: PackedStringArray = c.get("ability_names")
	var ab: Array[String] = []
	for a in names:
		ab.append(ability_name(a, lang))
	var n := character_name(cid, lang)
	var light := float(c.get("light_damage"))
	var heavy := float(c.get("heavy_damage"))
	var speed := int(c.get("move_speed"))
	var floating := bool(c.get("is_floating"))
	if lang == "ar":
		var t := "%s: القدرات المدرجة في ملفه: %s. الهجوم الخفيف %s ضرر، والقوي %s ضرر، وسرعة الحركة %d." % [n, "، ".join(ab), _num(light), _num(heavy), speed]
		if floating:
			t += " يطفو أثناء الاندفاع دون أن يسقط."
		return t + " " + get_special_text(cid, lang)
	var e := "%s (%s): profile abilities are %s. Light attack %s damage, heavy attack %s damage, move speed %d." % [n, str(c.get("lore_title")), ", ".join(ab), _num(light), _num(heavy), speed]
	if floating:
		e += " This fighter floats, so the dash stays level in the air."
	return e + " " + get_special_text(cid, lang)


static func get_roster_text(lang: String = "en") -> String:
	var names: Array[String] = []
	for cid in CHARACTER_IDS:
		names.append(character_name(cid, lang))
	if lang == "ar":
		return "يوجد 4 مقاتلين: %s. لكل منهم 100 نقطة صحة وقدرة خاصة تكلف 35 طاقة." % "، ".join(names)
	return "There are 4 fighters: %s. Each has 100 health and a special ability that costs 35 energy." % ", ".join(names)


# ---------------------------------------------------------------------------
# Arenas
# ---------------------------------------------------------------------------

static func get_arena_feature_text(aid: String, lang: String = "en") -> String:
	match aid:
		"marketplace":
			return "منصات منخفضة وصندوق خشبي يمكن الوقوف عليه." if lang == "ar" else "Low platforms and a wooden crate you can stand on."
		"palace":
			return "ثلاث منصات على ارتفاعات مختلفة." if lang == "ar" else "Three platforms at different heights."
		"cave":
			return ("خمس منصات وحفرة حمم في الوسط تسبب %d ضرر وتعيد المقاتل إلى نقطة البداية." % CAVE_LAVA_DAMAGE) if lang == "ar" else ("Five platforms and a lava pit in the middle that deals %d damage and returns the fighter to their start point." % CAVE_LAVA_DAMAGE)
		"desert":
			return ("منصة متحركة، وحفرة رمال تسبب %d ضرر، ورياح دورية تدفع المقاتلين." % DESERT_SAND_PIT_DAMAGE) if lang == "ar" else ("A moving platform, a sand pit that deals %d damage, and periodic wind gusts that push fighters." % DESERT_SAND_PIT_DAMAGE)
	return ""


static func get_arena_text(aid: String, lang: String = "en") -> String:
	return "%s: %s" % [arena_name(aid, lang), get_arena_feature_text(aid, lang)]


static func get_arenas_overview_text(lang: String = "en") -> String:
	var names: Array[String] = []
	for aid in ARENA_IDS:
		names.append(arena_name(aid, lang))
	if lang == "ar":
		return "يوجد 4 ساحات: %s. تحتوي كهف العجائب على حمم، والصحراء على حفرة رمال ورياح ومنصة متحركة." % "، ".join(names)
	return "There are 4 arenas: %s. Cave of Wonders has a lava pit; Arabian Desert has a sand pit, wind gusts and a moving platform." % ", ".join(names)


# ---------------------------------------------------------------------------
# Rules, modes, settings
# ---------------------------------------------------------------------------

static func get_rules_text(lang: String = "en") -> String:
	var secs := int(Constants.ROUND_DURATION)
	var wins := Constants.ROUNDS_TO_WIN
	var hp := int(Constants.DEFAULT_HEALTH)
	if lang == "ar":
		return "يفوز بالمباراة أول لاعب يربح %d جولات. مدة الجولة %d ثانية، ويبدأ كل مقاتل بـ%d نقطة صحة. إذا انتهى الوقت يفوز صاحب الصحة الأعلى، والتعادل أو الضربة القاضية المزدوجة لا تمنح فوزاً وتضيف جولة إضافية." % [wins, secs, hp]
	return "The first player to win %d rounds wins the match. Rounds last %d seconds and each fighter starts with %d health. If time runs out, higher health wins; a draw or double KO gives no win and adds an extra round." % [wins, secs, hp]


static func get_energy_text(lang: String = "en") -> String:
	var start := int(Constants.STARTING_ENERGY)
	var mx := int(Constants.DEFAULT_ENERGY)
	var regen := Constants.ENERGY_REGEN_PER_SEC
	if lang == "ar":
		return "تبدأ كل جولة بـ%d طاقة من أصل %d، وتتجدد %s طاقة في الثانية. تكسب %d عند إصابة الخصم، و%d عند تلقي ضربة، و%d عند الصد. الصد يقلل الضرر بنسبة %d%%." % [start, mx, _num(regen), ENERGY_ON_HIT_LANDED, ENERGY_ON_HIT_TAKEN, ENERGY_ON_BLOCK, BLOCK_DAMAGE_REDUCTION_PCT]
	return "Each round starts with %d of %d energy, regenerating %s per second. You gain %d energy for landing a hit, %d when you get hit, and %d when you block. Blocking reduces damage by %d%%." % [start, mx, _num(regen), ENERGY_ON_HIT_LANDED, ENERGY_ON_HIT_TAKEN, ENERGY_ON_BLOCK, BLOCK_DAMAGE_REDUCTION_PCT]


static func get_combat_tips_text(lang: String = "en") -> String:
	if lang == "ar":
		return "يمكن استخدام الهجوم الخفيف أثناء القفز، أما الهجوم القوي فعلى الأرض فقط. الضربات المتتالية خلال %.1f ثانية تكوّن سلسلة (كومبو)، والقذائف المتقابلة تلغي بعضها." % COMBO_WINDOW_SECONDS
	return "Light attacks work in the air; heavy attacks only on the ground. Hits landed within %.1f seconds of each other build a combo, and opposing projectiles cancel each other out." % COMBO_WINDOW_SECONDS


static func get_modes_text(lang: String = "en") -> String:
	if lang == "ar":
		return "يوجد وضعان على نفس الجهاز: وضع اللاعب ضد الذكاء الاصطناعي، حيث يقاتل اللاعب 1 خصماً يتحكم به الكمبيوتر، ووضع اللعب المحلي للاعبين اثنين. لبدء القتال ضد الذكاء الاصطناعي اختر Play ثم PLAYER VS AI، ثم مستوى الصعوبة: سهل أو متوسط أو صعب، ثم اختر الخصم والساحة. لا يوجد لعب عبر الإنترنت في هذه النسخة."
	return "There are two modes, both on one computer: Player VS AI, where Player 1 fights a computer-controlled rival, and Local Multiplayer, a 2-player duel. To start Player VS AI, choose Play, then PLAYER VS AI, pick Easy, Medium or Hard, then choose your rival and arena. There is no online multiplayer in this build."


## The three VS AI difficulty levels (mirrors BotDifficulty.DESCRIPTIONS).
static func get_difficulty_text(lang: String = "en") -> String:
	if lang == "ar":
		return "المستوى السهل بطيء الاستجابة ونادراً ما يصد ويخطئ كثيراً في تقدير المسافة. المستوى المتوسط متوازن ويصد ويعاقب الأخطاء أحياناً. المستوى الصعب سريع الاستجابة ويعاقب الأخطاء ويستخدم القدرات الخاصة بذكاء. كل المستويات تستخدم نفس قدرات المقاتلين، والذي يتغير هو قرارات الخصم فقط."
	return "Easy reacts slowly, rarely blocks and often misjudges distance. Medium has balanced reactions and sometimes blocks and punishes. Hard reacts fast, punishes mistakes and uses specials well. Every difficulty uses the same fighter stats; only the opponent's decisions change."


## Explains that the combat opponent is not the Genie's language model.
static func get_combat_ai_text(lang: String = "en") -> String:
	if lang == "ar":
		return "الخصم الآلي ذكاء قتالي مدمج في اللعبة يعمل دون إنترنت، وهو آلة حالات تختار حركتها بتقييم الخيارات. إنه منفصل عني أنا الجني المساعد ولا يستخدم نموذجاً لغوياً، ويتحكم بالمقاتل بنفس الأزرار المتاحة للاعب."
	return "The computer opponent is an offline combat AI built into the game: a state machine that scores its options. It is separate from me, the Genie assistant, does not use a language model, and controls its fighter with the same inputs a player has."


## How the Genie itself works: a local language model on this PC, no cloud and no API key.
static func get_genie_ai_text(lang: String = "en") -> String:
	if lang == "ar":
		return "أنا الجني المساعد وأعمل بالكامل على هذا الكمبيوتر بنموذج لغوي محلي، فلا أحتاج إلى إنترنت أو حساب أو مفتاح API بعد تثبيت النموذج، وأسئلتك لا تغادر هذا الجهاز. أنا منفصل عن الخصم الآلي في القتال."
	return "I, the Genie assistant, run entirely on this computer with a local language model, so I need no internet connection, account or API key once the model is installed, and your questions never leave this PC. I am separate from the combat opponent AI."


static func get_settings_text(lang: String = "en") -> String:
	if lang == "ar":
		return "من الإعدادات يمكنك تغيير مستوى الصوت العام والموسيقى والمؤثرات، وملء الشاشة، والدقة، واهتزاز الشاشة، وإعادة تعيين مفاتيح التحكم لكلا اللاعبين. شاشة طريقة اللعب موجودة داخل نافذة الإعدادات في القائمة الرئيسية."
	return "Settings let you change master, music and SFX volume, fullscreen, resolution, screen shake, and rebind both players' keys. The How to Play screen is inside the Settings dialog on the main menu."


static func get_overview_text(lang: String = "en") -> String:
	if lang == "ar":
		return "علاء الدين: معركة أغرابة لعبة قتال ثنائية الأبعاد واحد ضد واحد فيها 4 مقاتلين و4 ساحات، تلعبها ضد خصم يتحكم به الكمبيوتر أو ضد صديق على نفس الجهاز. " + get_rules_text(lang)
	return "Aladdin: Battle of Agrabah is a 2D 1 VS 1 fighting game with 4 fighters and 4 arenas, played against a computer opponent or a friend on the same computer. " + get_rules_text(lang)


# ---------------------------------------------------------------------------
# Prompt support
# ---------------------------------------------------------------------------

## Returns only the facts relevant to an intent/entities, as short bullet strings.
static func get_facts(intent: String, entities: Dictionary, lang: String = "en") -> Array[String]:
	var facts: Array[String] = []
	var chars: Array = entities.get("characters", [])
	var arenas: Array = entities.get("arenas", [])
	var player := int(entities.get("player", 0))
	match intent:
		"game_controls":
			if player == 0 or player == 1:
				facts.append(("اللاعب 1: " if lang == "ar" else "Player 1 keys: ") + get_controls_text(1, lang))
			if player == 0 or player == 2:
				facts.append(("اللاعب 2: " if lang == "ar" else "Player 2 keys: ") + get_controls_text(2, lang))
			facts.append(get_general_controls_text(lang))
		"special_ability":
			var ids: Array = chars if not chars.is_empty() else CHARACTER_IDS
			for cid in ids:
				facts.append(get_special_text(cid, lang))
			facts.append(get_special_key_text(lang))
		"character_info":
			if chars.is_empty():
				facts.append(get_roster_text(lang))
				for cid in CHARACTER_IDS:
					facts.append(get_special_text(cid, lang))
			else:
				for cid in chars:
					facts.append(get_character_text(cid, lang))
		"arena_info":
			if arenas.is_empty():
				facts.append(get_arenas_overview_text(lang))
				for aid in ARENA_IDS:
					facts.append(get_arena_text(aid, lang))
			else:
				for aid in arenas:
					facts.append(get_arena_text(aid, lang))
		"match_rules":
			# Only add sub-topic facts the player asked about; extra facts distract a small model.
			var topics: Array = entities.get("topics", [])
			facts.append(get_rules_text(lang))
			if topics.has("energy") or topics.has("combat"):
				facts.append(get_energy_text(lang))
			if topics.has("combat"):
				facts.append(get_combat_tips_text(lang))
		"game_modes":
			facts.append(get_modes_text(lang))
			facts.append(get_difficulty_text(lang))
			facts.append(get_combat_ai_text(lang))
			facts.append(get_genie_ai_text(lang))
		"settings":
			facts.append(get_settings_text(lang))
		"greeting":
			facts.append(get_genie_ai_text(lang))
			facts.append(get_overview_text(lang))
		_:
			facts.append(get_overview_text(lang))
			facts.append(get_modes_text(lang))
	return facts


## Deterministic, verified answer for an intent (used for exact facts and the Offline FAQ).
static func get_verified_answer(intent: String, entities: Dictionary, lang: String = "en") -> String:
	var chars: Array = entities.get("characters", [])
	var arenas: Array = entities.get("arenas", [])
	var player := int(entities.get("player", 0))
	match intent:
		"game_controls":
			var parts: Array[String] = []
			if player == 0 or player == 1:
				parts.append(("اللاعب 1: " if lang == "ar" else "Player 1: ") + get_controls_text(1, lang) + ".")
			if player == 0 or player == 2:
				parts.append(("اللاعب 2: " if lang == "ar" else "Player 2: ") + get_controls_text(2, lang) + ".")
			parts.append(get_general_controls_text(lang))
			return "\n".join(parts)
		"special_ability":
			var out: Array[String] = []
			for cid in (chars if not chars.is_empty() else CHARACTER_IDS):
				out.append(get_special_text(cid, lang))
			out.append(get_special_key_text(lang))
			return "\n".join(out)
		"character_info":
			if chars.is_empty():
				return get_roster_text(lang)
			var lines: Array[String] = []
			for cid in chars:
				lines.append(get_character_text(cid, lang))
			return "\n".join(lines)
		"arena_info":
			if arenas.is_empty():
				return get_arenas_overview_text(lang)
			var al: Array[String] = []
			for aid in arenas:
				al.append(get_arena_text(aid, lang))
			return "\n".join(al)
		"match_rules":
			var topics: Array = entities.get("topics", [])
			var rule_parts: Array[String] = [get_rules_text(lang)]
			if topics.has("energy") or topics.has("combat"):
				rule_parts.append(get_energy_text(lang))
			if topics.has("combat"):
				rule_parts.append(get_combat_tips_text(lang))
			return " ".join(rule_parts)
		"game_modes":
			return get_modes_text(lang) + " " + get_difficulty_text(lang) + " " + get_combat_ai_text(lang) + " " + get_genie_ai_text(lang)
		"settings":
			return get_settings_text(lang)
		"greeting":
			if lang == "ar":
				return "أهلاً بك أيها المسافر! أنا جني المصباح، وأعمل محلياً على هذا الكمبيوتر دون إنترنت أو مفتاح API. اسألني عن التحكم أو المقاتلين أو الساحات أو قواعد المباراة."
			return "Greetings, traveler! I am the Genie of the Lamp, and I run locally on this computer with no internet or API key. Ask me about controls, fighters, arenas, or match rules."
		"out_of_scope":
			if lang == "ar":
				return "سحري مخصص لعالم علاء الدين: معركة أغرابة فقط! اسألني عن التحكم أو المقاتلين أو الساحات أو القواعد."
			return "My magic only covers Aladdin: Battle of Agrabah! Ask me about controls, fighters, arenas, or match rules."
	return get_overview_text(lang)


static func get_suggestions(intent: String, lang: String = "en") -> Array[String]:
	var en := {
		"game_controls": ["What does Aladdin's special do?", "How do I win a match?"],
		"special_ability": ["How do I gain energy?", "What are Player 2's controls?"],
		"character_info": ["What is Jafar's special ability?", "Which arenas have hazards?"],
		"arena_info": ["What are the match rules?", "Tell me about Jasmine"],
		"match_rules": ["How does blocking work?", "What are Player 1's controls?"],
		"game_modes": ["What are the AI difficulty levels?", "What are Player 1's controls?"],
		"settings": ["What are Player 2's controls?", "What are the match rules?"],
	}
	var ar := {
		"game_controls": ["ما هي القدرة الخاصة لعلاء الدين؟", "كيف أفوز بالمباراة؟"],
		"special_ability": ["كيف أحصل على الطاقة؟", "ما هي أزرار اللاعب 2؟"],
		"character_info": ["ما هي قدرة جعفر الخاصة؟", "ما هي الساحات الخطرة؟"],
		"arena_info": ["ما هي قواعد المباراة؟", "حدثني عن ياسمين"],
		"match_rules": ["كيف يعمل الصد؟", "ما هي أزرار اللاعب 1؟"],
		"game_modes": ["ما هي مستويات صعوبة الذكاء الاصطناعي؟", "ما هي أزرار اللاعب 1؟"],
		"settings": ["ما هي أزرار اللاعب 2؟", "ما هي قواعد المباراة؟"],
	}
	var table: Dictionary = ar if lang == "ar" else en
	var default_list: Array = table["match_rules"] if intent == "match_rules" else ["What are the match rules?", "Who are the fighters?"] if lang != "ar" else ["ما هي قواعد المباراة؟", "من هم المقاتلون؟"]
	var picked: Array = table.get(intent, default_list)
	var out: Array[String] = []
	for s in picked:
		out.append(str(s))
	return out


## 2.10 -> "2.1", 1.75 -> "1.75", 2.0 -> "2" (keeps every significant digit, drops padding zeros).
static func _trim_num(v: float) -> String:
	var t := "%.2f" % v
	while t.contains(".") and (t.ends_with("0") or t.ends_with(".")):
		t = t.substr(0, t.length() - 1)
	return t


static func _num(v: float) -> String:
	if is_equal_approx(v, roundf(v)):
		return str(int(roundf(v)))
	return "%.1f" % v
