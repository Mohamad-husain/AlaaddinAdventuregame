class_name CharacterSelectionManager
extends RefCounted
## Manages independent P1 and P2 character selection and confirmation state.

var catalog: Array[CharacterData] = []
var p1_index: int = 0
var p2_index: int = 1
var p1_confirmed: bool = false
var p2_confirmed: bool = false


func initialize(characters: Array[CharacterData]) -> void:
	catalog = characters
	p1_index = 0
	p2_index = mini(1, maxi(0, catalog.size() - 1))
	p1_confirmed = false
	p2_confirmed = false


func move_selection(player_id: int, delta_idx: int) -> void:
	if catalog.is_empty():
		return
	if player_id == 1 and not p1_confirmed:
		p1_index = posmod(p1_index + delta_idx, catalog.size())
	elif player_id == 2 and not p2_confirmed:
		p2_index = posmod(p2_index + delta_idx, catalog.size())


func set_selection(player_id: int, idx: int) -> void:
	if catalog.is_empty():
		return
	var clamped := clampi(idx, 0, catalog.size() - 1)
	if player_id == 1 and not p1_confirmed:
		p1_index = clamped
	elif player_id == 2 and not p2_confirmed:
		p2_index = clamped


func toggle_confirm(player_id: int) -> bool:
	if player_id == 1:
		p1_confirmed = not p1_confirmed
		return p1_confirmed
	else:
		p2_confirmed = not p2_confirmed
		return p2_confirmed


func set_confirmed(player_id: int, confirmed: bool) -> void:
	if player_id == 1:
		p1_confirmed = confirmed
	else:
		p2_confirmed = confirmed


func can_continue() -> bool:
	return p1_confirmed and p2_confirmed and not catalog.is_empty()


func get_character(player_id: int) -> CharacterData:
	if catalog.is_empty():
		return null
	return catalog[p1_index if player_id == 1 else p2_index]
