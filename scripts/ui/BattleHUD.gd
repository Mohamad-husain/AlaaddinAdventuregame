extends Control
## Arcade fighting HUD with animated health & energy bars, portraits, round orbs, combo counters, and announcements.

@onready var p1_portrait: TextureRect = %P1Portrait
@onready var p1_name: Label = %P1Name
@onready var p1_health_bar: ProgressBar = %P1HealthBar
@onready var p1_health_trail: ProgressBar = %P1HealthTrail
@onready var p1_win_1: ColorRect = %P1Win1
@onready var p1_win_2: ColorRect = %P1Win2
@onready var p1_energy_bar: ProgressBar = %P1EnergyBar
@onready var p1_special_status: Label = %P1SpecialStatus
@onready var p1_combo_label: Label = %P1ComboLabel

@onready var p2_portrait: TextureRect = %P2Portrait
@onready var p2_name: Label = %P2Name
@onready var p2_health_bar: ProgressBar = %P2HealthBar
@onready var p2_health_trail: ProgressBar = %P2HealthTrail
@onready var p2_win_1: ColorRect = %P2Win1
@onready var p2_win_2: ColorRect = %P2Win2
@onready var p2_energy_bar: ProgressBar = %P2EnergyBar
@onready var p2_special_status: Label = %P2SpecialStatus
@onready var p2_combo_label: Label = %P2ComboLabel

@onready var timer_label: Label = %TimerLabel
@onready var round_label: Label = %RoundLabel
@onready var announcement_panel: PanelContainer = %AnnouncementPanel
@onready var announcement_label: Label = %AnnouncementLabel

var _p1_cost: float = 35.0
var _p2_cost: float = 35.0
var _p1_cd: float = 0.0
var _p2_cd: float = 0.0
var _p1_energy: float = Constants.STARTING_ENERGY
var _p2_energy: float = Constants.STARTING_ENERGY


func setup_fighters(p1_data: CharacterData, p2_data: CharacterData) -> void:
	if p1_data != null:
		p1_name.text = "P1 • " + p1_data.display_name.to_upper()
		if ResourceLoader.exists(p1_data.portrait_path):
			p1_portrait.texture = load(p1_data.portrait_path)
		_p1_cost = p1_data.special_energy_cost
		p1_health_bar.max_value = p1_data.max_health
		p1_health_trail.max_value = p1_data.max_health
		p1_energy_bar.max_value = p1_data.max_energy
	if p2_data != null:
		p2_name.text = "P2 • " + p2_data.display_name.to_upper()
		if ResourceLoader.exists(p2_data.portrait_path):
			p2_portrait.texture = load(p2_data.portrait_path)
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
	var on_col := Constants.COLOR_GOLD_BRIGHT
	var off_col := Color(0.16, 0.21, 0.35, 1.0)
	p1_win_1.color = on_col if p1_wins >= 1 else off_col
	p1_win_2.color = on_col if p1_wins >= 2 else off_col
	p2_win_1.color = on_col if p2_wins >= 1 else off_col
	p2_win_2.color = on_col if p2_wins >= 2 else off_col


func update_round_number(round_num: int) -> void:
	round_label.text = "ROUND %d" % round_num if round_num <= 3 else "TIEBREAKER"


func update_timer(seconds_left: float) -> void:
	var sec := ceili(maxf(0.0, seconds_left))
	timer_label.text = "%02d" % sec
	if sec <= 10:
		timer_label.add_theme_color_override("font_color", Constants.COLOR_CRIMSON)
	else:
		timer_label.add_theme_color_override("font_color", Constants.COLOR_GOLD_BRIGHT)


func show_announcement(text: String) -> void:
	if text.is_empty():
		announcement_panel.visible = false
		return
	announcement_label.text = text
	announcement_panel.visible = true
	if DisplayServer.get_name() != "headless":
		announcement_panel.scale = Vector2(0.85, 0.85)
		announcement_panel.pivot_offset = announcement_panel.size * 0.5
		var tw := create_tween()
		tw.tween_property(announcement_panel, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
