class_name ArenaSelectionManager
extends RefCounted
## Manages arena browsing and selection before match start.

var arenas: Array[ArenaData] = []
var selected_index: int = 0


func initialize(arena_list: Array[ArenaData], current_id: String = "") -> void:
	arenas = arena_list
	selected_index = 0
	for i in range(arenas.size()):
		if arenas[i].id == current_id:
			selected_index = i
			break


func select_index(idx: int) -> void:
	if arenas.is_empty():
		return
	selected_index = clampi(idx, 0, arenas.size() - 1)


func move_selection(delta_idx: int) -> void:
	if arenas.is_empty():
		return
	selected_index = posmod(selected_index + delta_idx, arenas.size())


func get_selected_arena() -> ArenaData:
	if arenas.is_empty():
		return null
	return arenas[selected_index]
