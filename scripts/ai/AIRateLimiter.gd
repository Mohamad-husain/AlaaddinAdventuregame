class_name AIRateLimiter
extends RefCounted
## Client-side request limiter: a minimum cooldown between requests plus a sliding-window cap.
## The backend enforces its own independent limit; this one keeps the game from spamming it
## (and keeps local GPU inference from being queued back-to-back).

var min_interval_ms: int
var max_requests: int
var window_ms: int
## Test hook: milliseconds added to the clock.
var time_offset_ms: int = 0

var _timestamps: Array[int] = []


func _init(p_min_interval_sec: float = 1.5, p_max_requests: int = 8, p_window_sec: float = 60.0) -> void:
	min_interval_ms = int(p_min_interval_sec * 1000.0)
	max_requests = maxi(1, p_max_requests)
	window_ms = int(p_window_sec * 1000.0)


## Returns {allowed: bool, retry_after_ms: int, reason: String}. Does not record anything.
func check() -> Dictionary:
	var now := _now()
	_prune(now)
	if not _timestamps.is_empty():
		var since_last := now - _timestamps[_timestamps.size() - 1]
		if since_last < min_interval_ms:
			return {"allowed": false, "retry_after_ms": min_interval_ms - since_last, "reason": "cooldown"}
	if _timestamps.size() >= max_requests:
		return {"allowed": false, "retry_after_ms": window_ms - (now - _timestamps[0]), "reason": "window_limit"}
	return {"allowed": true, "retry_after_ms": 0, "reason": ""}


func record() -> void:
	_timestamps.append(_now())


func reset() -> void:
	_timestamps.clear()


func _prune(now: int) -> void:
	while not _timestamps.is_empty() and now - _timestamps[0] >= window_ms:
		_timestamps.pop_front()


func _now() -> int:
	return Time.get_ticks_msec() + time_offset_ms
