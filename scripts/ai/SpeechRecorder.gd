class_name SpeechRecorder
extends Node
## Push-to-talk microphone capture for the Genie (speech-to-text bonus).
##
## The microphone is opened only between start() and stop()/cancel(), which the player
## triggers explicitly; nothing is recorded otherwise. It uses Godot 4.7's direct input API
## (AudioServer.set_input_device_active / get_input_frames), so the microphone is never
## routed to a bus or played back. Audio is kept in memory only and returned as a 16 kHz
## mono 16-bit WAV for the local backend's /stt endpoint.
##
## Requires the project setting audio/driver/enable_input=true.

signal level_changed(peak: float) ## 0..1, for the recording indicator
signal auto_stopped(reason: String) ## "max_duration"

const TARGET_RATE := 16000
const MAX_SECONDS := 15.0
const MIN_SECONDS := 0.4
## Some laptop microphones deliver very quiet signals (peaks around 0.002), so "silent"
## means essentially digital silence; quiet speech is normalized instead of rejected.
const SILENCE_PEAK := 0.0005
const NORMALIZE_TARGET := 0.8
const MAX_GAIN := 200.0

var _frames := PackedVector2Array()
var _recording := false
var _started_ms := 0
var _peak := 0.0
var _src_rate := 48000.0


static func input_enabled() -> bool:
	return bool(ProjectSettings.get_setting("audio/driver/enable_input", false))


## "" when recording can start, otherwise an error code for the UI.
static func availability_error() -> String:
	if not input_enabled():
		return "input_disabled"
	if DisplayServer.get_name() == "headless" or AudioServer.get_driver_name() == "Dummy":
		return "no_audio_driver"
	if AudioServer.get_input_device_list().is_empty():
		return "no_microphone"
	return ""


func is_recording() -> bool:
	return _recording


func elapsed_sec() -> float:
	return 0.0 if not _recording else (Time.get_ticks_msec() - _started_ms) / 1000.0


func peak() -> float:
	return _peak


## Opens the microphone. Returns "" on success or an error code.
func start() -> String:
	if _recording:
		return "already_recording"
	var err := availability_error()
	if not err.is_empty():
		return err
	if AudioServer.set_input_device_active(true) != OK:
		return "microphone_error"
	_frames = PackedVector2Array()
	_peak = 0.0
	_src_rate = AudioServer.get_input_mix_rate()
	_discard_pending()
	_recording = true
	_started_ms = Time.get_ticks_msec()
	return ""


## Stops and returns {ok, wav, seconds, peak, error}. error: too_short | silent | no_input.
func stop() -> Dictionary:
	if not _recording:
		return {"ok": false, "error": "not_recording", "wav": PackedByteArray(), "seconds": 0.0, "peak": 0.0}
	_drain()
	_close_mic()
	var seconds := _frames.size() / _src_rate
	var out := {"ok": false, "error": "", "wav": PackedByteArray(), "seconds": seconds, "peak": _peak}
	if _frames.is_empty():
		out["error"] = "no_input"
	elif seconds < MIN_SECONDS:
		out["error"] = "too_short"
	elif _peak < SILENCE_PEAK:
		out["error"] = "silent"
	else:
		out["ok"] = true
		var mono := resample_mono(_frames, _src_rate, TARGET_RATE)
		out["wav"] = encode_wav(normalize(mono, _peak), TARGET_RATE)
	_frames = PackedVector2Array() # do not keep audio around
	return out


## Stops recording and discards the audio.
func cancel() -> void:
	if _recording:
		_close_mic()
	_frames = PackedVector2Array()


func _process(_delta: float) -> void:
	if not _recording:
		return
	_drain()
	level_changed.emit(_peak)
	if elapsed_sec() >= MAX_SECONDS:
		auto_stopped.emit("max_duration")


func _exit_tree() -> void:
	cancel()


func _drain() -> void:
	var n := AudioServer.get_input_frames_available()
	if n <= 0:
		return
	var buf := AudioServer.get_input_frames(n)
	var room := int(MAX_SECONDS * _src_rate) - _frames.size()
	if room <= 0:
		return
	if buf.size() > room:
		buf = buf.slice(0, room)
	for f in buf:
		_peak = maxf(_peak, maxf(absf(f.x), absf(f.y)))
	_frames.append_array(buf)


func _discard_pending() -> void:
	var n := AudioServer.get_input_frames_available()
	if n > 0:
		AudioServer.get_input_frames(n)


func _close_mic() -> void:
	_recording = false
	_discard_pending()
	AudioServer.set_input_device_active(false)


# ---------------------------------------------------------------------------
# Pure helpers (unit-tested)
# ---------------------------------------------------------------------------

## Stereo frames -> mono floats at `dst_rate` (linear interpolation).
static func resample_mono(frames: PackedVector2Array, src_rate: float, dst_rate: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	if frames.is_empty() or src_rate <= 0.0:
		return out
	var count := int(floor(frames.size() * dst_rate / src_rate))
	out.resize(count)
	var step := src_rate / dst_rate
	var last := frames.size() - 1
	for i in count:
		var pos := i * step
		var i0 := mini(int(pos), last)
		var i1 := mini(i0 + 1, last)
		var t := pos - i0
		var a := (frames[i0].x + frames[i0].y) * 0.5
		var b := (frames[i1].x + frames[i1].y) * 0.5
		out[i] = lerpf(a, b, t)
	return out


## Scales quiet recordings up so the loudest sample reaches NORMALIZE_TARGET (gain capped).
static func normalize(samples: PackedFloat32Array, peak_value: float) -> PackedFloat32Array:
	if peak_value <= 0.0 or peak_value >= NORMALIZE_TARGET:
		return samples
	var gain := minf(NORMALIZE_TARGET / peak_value, MAX_GAIN)
	var out := samples.duplicate()
	for i in out.size():
		out[i] = clampf(out[i] * gain, -1.0, 1.0)
	return out


## Mono float samples (-1..1) -> 16-bit PCM WAV bytes.
static func encode_wav(samples: PackedFloat32Array, rate: int) -> PackedByteArray:
	var data_size := samples.size() * 2
	var b := PackedByteArray()
	b.resize(44 + data_size)
	b.encode_u32(0, 0x46464952) # "RIFF"
	b.encode_u32(4, 36 + data_size)
	b.encode_u32(8, 0x45564157) # "WAVE"
	b.encode_u32(12, 0x20746d66) # "fmt "
	b.encode_u32(16, 16)
	b.encode_u16(20, 1) # PCM
	b.encode_u16(22, 1) # mono
	b.encode_u32(24, rate)
	b.encode_u32(28, rate * 2)
	b.encode_u16(32, 2)
	b.encode_u16(34, 16)
	b.encode_u32(36, 0x61746164) # "data"
	b.encode_u32(40, data_size)
	for i in samples.size():
		b.encode_s16(44 + i * 2, int(round(clampf(samples[i], -1.0, 1.0) * 32767.0)))
	return b
