class_name AIResponseCache
extends RefCounted
## Bounded LRU cache with time-based expiry for context-independent Genie answers.
## Keys are SHA-256 digests of everything the answer depends on (see make_key).

var max_entries: int
var ttl_ms: int
var hits: int = 0
var misses: int = 0
## Test hook: milliseconds added to the clock so expiry can be tested without waiting.
var time_offset_ms: int = 0

var _entries: Dictionary = {} # key -> {value, stored_at}
var _order: Array[String] = [] # least-recently-used first


func _init(p_max_entries: int = 64, p_ttl_seconds: float = 600.0) -> void:
	max_entries = maxi(1, p_max_entries)
	ttl_ms = int(p_ttl_seconds * 1000.0)


static func make_key(parts: Array) -> String:
	var joined := "\u001f".join(parts.map(func(p): return str(p)))
	return joined.sha256_text()


func get_entry(key: String) -> Variant:
	if not _entries.has(key):
		misses += 1
		return null
	var e: Dictionary = _entries[key]
	if _now() - int(e["stored_at"]) > ttl_ms:
		_remove(key)
		misses += 1
		return null
	_order.erase(key)
	_order.append(key)
	hits += 1
	return (e["value"] as Dictionary).duplicate(true) if e["value"] is Dictionary else e["value"]


func put(key: String, value: Variant) -> void:
	if _entries.has(key):
		_order.erase(key)
	_entries[key] = {"value": value.duplicate(true) if value is Dictionary else value, "stored_at": _now()}
	_order.append(key)
	while _order.size() > max_entries:
		_remove(_order[0])


func clear() -> void:
	_entries.clear()
	_order.clear()


func size() -> int:
	return _entries.size()


func _remove(key: String) -> void:
	_entries.erase(key)
	_order.erase(key)


func _now() -> int:
	return Time.get_ticks_msec() + time_offset_ms
