class_name AIResponseSchema
extends RefCounted
## Structured Genie response contract for the local pipeline.
##
## {
##   "reply": String (1..1200 chars, player-facing text),
##   "language": "en" | "ar",
##   "intent": one of GeniePrompt.INTENTS,
##   "suggested_questions": Array[String] (0..3 items, each 1..120 chars),
##   "source": one of SOURCES  (always assigned by trusted client code, never by a model)
## }
## Optional "meta" (Dictionary) carries diagnostics such as request_id, latency_ms, provider.

const SOURCES: Array[String] = ["local", "cache", "faq", "knowledge"]
const LANGUAGES: Array[String] = ["en", "ar"]
const MAX_REPLY_CHARS := 1200
const MAX_SUGGESTIONS := 3
const MAX_SUGGESTION_CHARS := 120

const SOURCE_LABELS := {
	"local": "Local AI",
	"cache": "Cache",
	"faq": "Offline FAQ — non-AI",
	"knowledge": "Verified Game Guide",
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


static func source_label(source: String) -> String:
	return str(SOURCE_LABELS.get(source, source))


## Footer text for a response: "Local AI", "Cache — Local AI", "Verified Game Guide" or
## "Offline FAQ — non-AI". Decided from the trusted `source`, never from model text.
static func describe_source(source: String, meta: Dictionary) -> String:
	if source == "cache":
		return "Cache — " + source_label(str(meta.get("cached_from", "local")))
	return source_label(source)
