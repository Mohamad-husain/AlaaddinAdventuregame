extends SceneTree

func _init() -> void:
	var classes := [
		"NobodyWho",
		"NobodyWhoModel",
		"NobodyWhoChat",
		"NobodyWhoTokenStream",
		"NobodyWhoPrompt",
		"NobodyWhoSamplerConfig",
		"NobodyWhoSamplerBuilder",
		"NobodyWhoSamplerPresets",
	]
	for cls in classes:
		print("=== CLASS: ", cls, " exists=", ClassDB.class_exists(cls), " parent=", ClassDB.get_parent_class(cls), " can_instantiate=", ClassDB.can_instantiate(cls), " ===")
		if ClassDB.class_exists(cls):
			for m in ClassDB.class_get_method_list(cls, true):
				var args := []
				for a in m.args:
					args.append("%s:%s" % [a.name, type_string(a.type)])
				print("  METHOD ", m.name, "(", ", ".join(args), ") -> ", type_string(m.return.type))
			for s in ClassDB.class_get_signal_list(cls, true):
				var args := []
				for a in s.args:
					args.append("%s:%s" % [a.name, type_string(a.type)])
				print("  SIGNAL ", s.name, "(", ", ".join(args), ")")
			for p in ClassDB.class_get_property_list(cls, true):
				if not str(p.name).begins_with("_"):
					print("  PROP ", p.name, " : ", type_string(p.type))
	quit(0)
