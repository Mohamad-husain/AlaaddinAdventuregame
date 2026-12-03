class_name AIResponseSchema
extends RefCounted
## Structured Genie response contract shared by the local pipeline and the HTTP backend.
##
## {
##   "reply": String (1..1200 chars, player-facing text),
##   "language": "en" | "ar",
##   "intent": one of GeniePrompt.INTENTS,
##   "suggested_questions": Array[String] (0..3 items, each 1..120 chars),
##   "source": one of SOURCES  (always assigned by trusted client code, never by a model)
## }
## Optional "meta" (Dictionary) carries diagnostics such as request_id, latency_ms, provider.

const SOURCES: Array[String] = ["local", "online", "online_mock", "cache", "faq", "knowledge"]
const LANGUAGES: Array[String] = ["en", "ar"]
const MAX_REPLY_CHARS := 1200
const MAX_SUGGESTIONS := 3
const MAX_SUGGESTION_CHARS := 120

const SOURCE_LABELS := {
	"local": "Local AI",
	"online": "Online AI",
	"online_mock": "Online AI (Mock Provider - not a real LLM)",
	"cache": "Cache",
	"faq": "Offline FAQ (non-AI)",
	"knowledge": "Verified Game Guide (non-AI)",
}


static func make(reply: String, language: String, intent: String, source: String, suggestions: Array = [], meta: Dictionary = {}) -> Dictionary:
	var s: Array[String] = []
	for q in suggestions:
		if s.size() >= MAX_SUGGESTIONS:
			break
		s.append(str(q).substr(0, MAX_SUGGESTION_CHARS))
	return {
		"reply": reply,
		"language": language,
		"intent": intent,
		"suggested_questions": s,
		"source": source,
		"meta": meta,
	}


## Returns {ok: bool, errors: Array[String]}.
static func validate(resp: Variant) -> Dictionary:
	var errors: Array[String] = []
	if not (resp is Dictionary):
		return {"ok": false, "errors": ["response is not an object"]}
	var d: Dictionary = resp
	for field in ["reply", "language", "intent", "suggested_questions", "source"]:
		if not d.has(field):
			errors.append("missing field: " + field)
	if not errors.is_empty():
		return {"ok": false, "errors": errors}
	if typeof(d["reply"]) != TYPE_STRING:
		errors.append("reply must be a string")
	elif str(d["reply"]).strip_edges().is_empty():
		errors.append("reply must not be empty")
	elif str(d["reply"]).length() > MAX_REPLY_CHARS:
		errors.append("reply too long")
	if typeof(d["language"]) != TYPE_STRING or not LANGUAGES.has(str(d["language"])):
		errors.append("language must be one of " + str(LANGUAGES))
	if typeof(d["intent"]) != TYPE_STRING or not GeniePrompt.INTENTS.has(str(d["intent"])):
		errors.append("intent is not an allowed value")
	if typeof(d["source"]) != TYPE_STRING or not SOURCES.has(str(d["source"])):
		errors.append("source is not an allowed value")
	var sq: Variant = d["suggested_questions"]
	if not (sq is Array):
		errors.append("suggested_questions must be an array")
	else:
		if (sq as Array).size() > MAX_SUGGESTIONS:
			errors.append("too many suggested_questions")
		for q in sq:
			if typeof(q) != TYPE_STRING or str(q).strip_edges().is_empty() or str(q).length() > MAX_SUGGESTION_CHARS:
				errors.append("invalid suggested question")
				break
	if d.has("meta") and not (d["meta"] is Dictionary):
		errors.append("meta must be an object")
	return {"ok": errors.is_empty(), "errors": errors}


## Parses and validates a backend /chat body. The source is decided here from the
## backend's `provider` field (our server code), never from text the model produced.
## Returns {ok, response, error}.
static func from_backend_json(body_text: String, fallback_intent: String) -> Dictionary:
	var json := JSON.new()
	if json.parse(body_text) != OK:
		return {"ok": false, "error": "malformed_json"}
	var data: Variant = json.data
	if not (data is Dictionary):
		return {"ok": false, "error": "malformed_json"}
	var d: Dictionary = data
	var provider := str(d.get("provider", ""))
	var source := "online_mock" if provider == "mock" else "online"
	var intent := str(d.get("intent", fallback_intent))
	if not GeniePrompt.INTENTS.has(intent):
		intent = fallback_intent
	var suggestions: Array = d.get("suggested_questions", []) if d.get("suggested_questions", []) is Array else []
	var clean_suggestions: Array = []
	for q in suggestions:
		if typeof(q) == TYPE_STRING and not str(q).strip_edges().is_empty():
			clean_suggestions.append(str(q).strip_edges())
	var resp := make(
		str(d.get("reply", "")) if typeof(d.get("reply")) == TYPE_STRING else "",
		str(d.get("language", "")),
		intent,
		source,
		clean_suggestions,
		{"provider": provider, "model": str(d.get("model", ""))}
	)
	var v := validate(resp)
	if not v["ok"]:
		return {"ok": false, "error": "schema_invalid: " + ", ".join(v["errors"])}
	return {"ok": true, "response": resp}


static func source_label(source: String) -> String:
	return str(SOURCE_LABELS.get(source, source))


## Names the real model behind an "online" answer from the backend's provider/model fields
## (set by our server code, not by the model): e.g. "Online AI — Google Gemini (gemini-3.5-flash-lite)".
## Mock, local, cache, FAQ and verified answers keep their own labels.
const PROVIDER_NAMES := {"gemini": "Google Gemini", "anthropic": "Claude"}

static func describe_source(source: String, meta: Dictionary) -> String:
	var effective := str(meta.get("cached_from", source)) if source == "cache" else source
	var label := source_label(effective)
	if effective == "online":
		var provider := str(meta.get("provider", ""))
		if not provider.is_empty():
			label += " — " + str(PROVIDER_NAMES.get(provider, provider))
			var model := str(meta.get("model", ""))
			if not model.is_empty():
				label += " (" + model + ")"
	if source == "cache":
		label = "Cache — " + label
	return label
