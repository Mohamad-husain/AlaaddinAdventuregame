extends Control
## Arcade fighting HUD with animated health & energy bars, portraits, round orbs, combo counters, and announcements.

const LAMP_FULL: Texture2D = preload("res://assets/ui/lives/lamp.png")
const LAMP_EMPTY: Texture2D = preload("res://assets/ui/lives/lamp_empty.png")

signal settings_requested
signal pause_requested

@onready var p1_portrait: TextureRect = %P1Portrait
@onready var p1_name: Label = %P1Name
@onready var p1_health_bar: ProgressBar = %P1HealthBar
@onready var p1_health_trail: ProgressBar = %P1HealthTrail
@onready var p1_life_icons: Array[TextureRect] = [%P1Life1, %P1Life2, %P1Life3]
@onready var p1_energy_bar: ProgressBar = %P1EnergyBar
@onready var p1_special_status: Label = %P1SpecialStatus
@onready var p1_combo_label: Label = %P1ComboLabel

@onready var p2_portrait: TextureRect = %P2Portrait
@onready var p2_name: Label = %P2Name
@onready var p2_health_bar: ProgressBar = %P2HealthBar
@onready var p2_health_trail: ProgressBar = %P2HealthTrail
@onready var p2_life_icons: Array[TextureRect] = [%P2Life1, %P2Life2, %P2Life3]
@onready var p2_energy_bar: ProgressBar = %P2EnergyBar
@onready var p2_special_status: Label = %P2SpecialStatus
@onready var p2_combo_label: Label = %P2ComboLabel

@onready var timer_label: Label = %TimerLabel
@onready var round_label: Label = %RoundLabel
@onready var settings_button: Button = %SettingsButton
@onready var pause_button: Button = %PauseButton
@onready var announcement_panel: PanelContainer = %AnnouncementPanel
@onready var announcement_label: Label = %AnnouncementLabel
@onready var announcement_eyebrow: Label = %AnnouncementEyebrow
@onready var announcement_detail: Label = %AnnouncementDetail

var _p1_cost: float = 35.0
var _p2_cost: float = 35.0
var _p1_cd: float = 0.0
var _p2_cd: float = 0.0
var _p1_energy: float = Constants.STARTING_ENERGY
var _p2_energy: float = Constants.STARTING_ENERGY
var _announcement_tween: Tween
var _announcement_panel_style: StyleBox
var _last_timer_second: int = -1


func _ready() -> void:
	_announcement_panel_style = announcement_panel.get_theme_stylebox("panel")
	settings_button.pressed.connect(func():
		AudioManager.play_click()
		settings_requested.emit()
	)
	pause_button.pressed.connect(func():
		AudioManager.play_click()
		pause_requested.emit()
	)


func setup_fighters(p1_data: CharacterData, p2_data: CharacterData) -> void:
	if p1_data != null:
		p1_name.text = p1_data.display_name.to_upper()
		if ResourceLoader.exists(p1_data.portrait_path):
			p1_portrait.texture = load(p1_data.portrait_path)
			if CharacterVisuals.is_illustrated(p1_data.sprite_sheet_path):
				p1_portrait.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
			else:
				p1_portrait.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		_p1_cost = p1_data.special_energy_cost
		p1_health_bar.max_value = p1_data.max_health
		p1_health_trail.max_value = p1_data.max_health
		p1_energy_bar.max_value = p1_data.max_energy
	if p2_data != null:
		p2_name.text = p2_data.display_name.to_upper()
		if ResourceLoader.exists(p2_data.portrait_path):
			p2_portrait.texture = load(p2_data.portrait_path)
			if CharacterVisuals.is_illustrated(p2_data.sprite_sheet_path):
				p2_portrait.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
			else:
				p2_portrait.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		_p2_cost = p2_data.special_energy_cost
		p2_health_bar.max_value = p2_data.max_health
		p2_health_trail.max_value = p2_data.max_health
		p2_energy_bar.max_value = p2_data.max_energy

	p1_combo_label.visible = false
	p2_combo_label.visible = false
	announcement_panel.visible = false
	_refresh_special_feedback(1)
	_refresh_special_feedback(2)


func update_health(pid: int, hp: float, max_hp: float) -> void:
	var bar := p1_health_bar if pid == 1 else p2_health_bar
	var trail := p1_health_trail if pid == 1 else p2_health_trail
	bar.max_value = max_hp
	trail.max_value = max_hp
	if DisplayServer.get_name() == "headless":
		bar.value = hp
		trail.value = hp
		return
	var tw := create_tween()
	tw.tween_property(bar, "value", hp, 0.12).set_trans(Tween.TRANS_QUAD)
	var tw2 := create_tween()
	tw2.tween_interval(0.18)
	tw2.tween_property(trail, "value", hp, 0.35).set_trans(Tween.TRANS_SINE)


func update_energy(pid: int, en: float, max_en: float) -> void:
	var bar := p1_energy_bar if pid == 1 else p2_energy_bar
	bar.max_value = max_en
	bar.value = en
	if pid == 1:
		_p1_energy = en
	else:
		_p2_energy = en
	_refresh_special_feedback(pid)


func update_special_cooldown(pid: int, remaining: float, _total: float) -> void:
	if pid == 1:
		_p1_cd = remaining
	else:
		_p2_cd = remaining
	_refresh_special_feedback(pid)


func _refresh_special_feedback(pid: int) -> void:
	var lbl := p1_special_status if pid == 1 else p2_special_status
	var en := _p1_energy if pid == 1 else _p2_energy
	var cost := _p1_cost if pid == 1 else _p2_cost
	var cd := _p1_cd if pid == 1 else _p2_cd
	var key_hint := "[R]" if pid == 1 else "[0/U]"

	if cd > 0.05:
		lbl.text = "SPECIAL %s: COOLDOWN (%.1fs)" % [key_hint, cd]
		lbl.add_theme_color_override("font_color", Constants.COLOR_CRIMSON)
	elif en < cost:
		lbl.text = "SPECIAL %s: NEED %d ENERGY" % [key_hint, int(cost)]
		lbl.add_theme_color_override("font_color", Color("#98A4C4"))
	else:
		lbl.text = "SPECIAL %s: READY!" % key_hint
		lbl.add_theme_color_override("font_color", Constants.COLOR_TURQUOISE_BRIGHT)


func update_combo(pid: int, combo: int) -> void:
	var lbl := p1_combo_label if pid == 1 else p2_combo_label
	if combo >= 2:
		lbl.visible = true
		lbl.text = "%d HIT COMBO!" % combo
		if DisplayServer.get_name() != "headless":
			lbl.scale = Vector2(1.25, 1.25)
			var tw := create_tween()
			tw.tween_property(lbl, "scale", Vector2.ONE, 0.16)
	else:
		lbl.visible = false


func update_wins(p1_wins: int, p2_wins: int) -> void:
	# Each loss removes one lamp: P1 loses one when P2 wins, and vice versa.
	_update_life_icons(p1_life_icons, clampi(3 - p2_wins, 0, 3))
	_update_life_icons(p2_life_icons, clampi(3 - p1_wins, 0, 3))


func _update_life_icons(icons: Array[TextureRect], remaining_lives: int) -> void:
	for i in range(icons.size()):
		var icon := icons[i]
		var next_texture := LAMP_FULL if i < remaining_lives else LAMP_EMPTY
		if icon.texture == next_texture:
			continue
		if DisplayServer.get_name() == "headless":
			icon.texture = next_texture
			continue
		icon.pivot_offset = icon.custom_minimum_size * 0.5
		var tween := create_tween()
		tween.tween_property(icon, "scale", Vector2(0.82, 0.82), 0.09).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
		tween.tween_callback(func(): icon.texture = next_texture)
		tween.tween_property(icon, "scale", Vector2.ONE, 0.13).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


func update_round_number(round_num: int) -> void:
	if round_num > Constants.TOTAL_MATCH_ROUNDS:
		round_label.text = "TIEBREAKER %d" % round_num
	else:
		round_label.text = "ROUND %d/%d" % [round_num, Constants.TOTAL_MATCH_ROUNDS]


func update_timer(seconds_left: float) -> void:
	var sec := ceili(maxf(0.0, seconds_left))
	timer_label.text = "%02d" % sec
	if sec != _last_timer_second:
		_last_timer_second = sec
		if DisplayServer.get_name() != "headless":
			timer_label.pivot_offset = timer_label.size * 0.5
			timer_label.scale = Vector2(1.06, 1.06)
			var tick := create_tween()
			tick.tween_property(timer_label, "scale", Vector2.ONE, 0.14).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	if sec <= 10:
		timer_label.add_theme_color_override("font_color", Constants.COLOR_CRIMSON)
	else:
		timer_label.add_theme_color_override("font_color", Constants.COLOR_GOLD_BRIGHT)


func show_announcement(text: String) -> void:
	if text.is_empty():
		announcement_panel.visible = false
		return
	announcement_panel.add_theme_stylebox_override("panel", _announcement_panel_style)
	announcement_eyebrow.visible = true
	announcement_detail.visible = true
	announcement_eyebrow.text = "GET READY" if text.is_valid_int() else "MATCH UPDATE"
	announcement_detail.text = ""
	if text == "FIGHT!":
		announcement_eyebrow.text = "LET THE BATTLE BEGIN"
		announcement_eyebrow.visible = false
		announcement_detail.visible = false
		announcement_panel.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	elif text == "MATCH COMPLETE!":
		announcement_eyebrow.text = "VICTORY"
		announcement_label.text = "MATCH COMPLETE"
		_animate_announcement()
		return
	announcement_label.text = text
	_animate_announcement()


func show_match_winner(character_name: String) -> void:
	announcement_panel.add_theme_stylebox_override("panel", _announcement_panel_style)
	announcement_eyebrow.visible = true
	announcement_detail.visible = true
	announcement_eyebrow.text = "CHAMPION"
	announcement_label.text = character_name.to_upper()
	announcement_detail.text = "MATCH VICTORY"
	_animate_announcement()


func show_round_result(winner_id: int, reason: String) -> void:
	announcement_panel.add_theme_stylebox_override("panel", _announcement_panel_style)
	announcement_eyebrow.visible = true
	announcement_detail.visible = true
	announcement_eyebrow.text = "ROUND RESULT"
	announcement_label.text = "ROUND DRAW" if winner_id == 0 else "PLAYER %d WINS" % winner_id
	var reason_text := "KNOCKOUT" if reason.to_upper() in ["KO", "KNOCKOUT"] else reason.replace("_", " ").to_upper()
	announcement_detail.text = reason_text
	_animate_announcement()


func _animate_announcement() -> void:
	announcement_panel.visible = true
	if DisplayServer.get_name() != "headless":
		if _announcement_tween != null and _announcement_tween.is_running():
			_announcement_tween.kill()
		announcement_panel.modulate = Color(1, 1, 1, 0)
		var is_fight_call := not announcement_eyebrow.visible and announcement_label.text == "FIGHT!"
		announcement_panel.scale = Vector2.ONE if is_fight_call else Vector2(0.76, 0.76)
		announcement_panel.pivot_offset = announcement_panel.size * 0.5
		_announcement_tween = create_tween().set_parallel(true)
		if not is_fight_call:
			_announcement_tween.tween_property(announcement_panel, "scale", Vector2.ONE, 0.42).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		_announcement_tween.tween_property(announcement_panel, "modulate", Color.WHITE, 0.24)
