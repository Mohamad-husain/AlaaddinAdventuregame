extends RefCounted
## Stand-in for a NobodyWhoChat in fast tests: streams fixed tokens with a delay so the
## local pipeline (streaming, Stop, timeout, stale answers, cache labels) can be tested
## without loading the real GGUF model. Real inference is covered by test_ai_prompt.gd.

var tree: SceneTree
var tokens: Array = []
var token_delay := 0.05
var stopped := false
var asked: Array = []
var history: Array = []


func _init(p_tree: SceneTree, p_tokens: Array = [], p_delay: float = 0.05) -> void:
	tree = p_tree
	tokens = p_tokens
	token_delay = p_delay


func set_chat_history(h: Variant) -> void:
	history = h


func ask(message: Variant) -> Variant:
	asked.append(message)
	stopped = false
	return FakeStream.new(self)


func stop_generation() -> void:
	stopped = true


func reset_history() -> void:
	history = []


class FakeStream:
	extends RefCounted
	var chat
	var i := 0

	func _init(c) -> void:
		chat = c

	func next_token() -> Variant:
		if chat.stopped or i >= chat.tokens.size():
			return null
		await chat.tree.create_timer(chat.token_delay).timeout
		if chat.stopped:
			return null
		i += 1
		return chat.tokens[i - 1]
