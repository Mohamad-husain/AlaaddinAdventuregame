class_name VoiceService
extends RefCounted
## Optional text-to-speech for Genie replies (voice bonus). Uses the operating system's
## voices through DisplayServer, so it needs no extra downloads and never blocks the game.
## Off by default; if TTS or a matching voice is missing, it silently does nothing.
## Requires the project setting audio/general/text_to_speech=true.

var enabled := false


static func is_supported() -> bool:
	if not ProjectSettings.get_setting("audio/general/text_to_speech", false):
		return false
	if DisplayServer.get_name() == "headless":
		return false
	return not DisplayServer.tts_get_voices().is_empty()


## Picks an installed voice for "en" or "ar"; "" when none is installed.
static func voice_for(language: String) -> String:
	if not is_supported():
		return ""
	var voices := DisplayServer.tts_get_voices_for_language(language)
	return voices[0] if not voices.is_empty() else ""


static func has_voice(language: String) -> bool:
	return not voice_for(language).is_empty()


## Speaks `text`, interrupting any previous reply. Returns false when nothing was spoken.
func speak(text: String, language: String) -> bool:
	if not enabled or text.strip_edges().is_empty():
		return false
	var voice := voice_for(language)
	if voice.is_empty():
		return false
	DisplayServer.tts_speak(text, voice, 50, 1.0, 1.0, 0, true)
	return true


func stop() -> void:
	if is_supported() and DisplayServer.tts_is_speaking():
		DisplayServer.tts_stop()
