class_name DialogueEffects
extends RefCounted
## Things a node or choice can do. "effects" is a list; each entry has ONE action key:
##
##   { "set_flag": "name" }                       ("value": false to clear)
##   { "clear_flag": "name" }
##   { "set_fact": "name", "value": anything }
##   { "add_counter": "name", "amount": 1 }       (amount defaults to 1, may be negative)
##   { "set_counter": "name", "value": 0 }
##   { "event": "name", "args": { ... } }         raised on DialogueEvents for game code
##   { "notice": "text" }                         shown through presenter.present_notice()

const ACTIONS : Array[String] = ["set_flag", "clear_flag", "set_fact", "add_counter", "set_counter", "event", "notice"]
const MODIFIER_KEYS : Array[String] = ["value", "amount", "args", "comment"]

static func apply_all(effects : Variant, session : DialogueSession) -> void:
	if effects == null:
		return
	if effects is Dictionary:
		effects = [effects]
	if not effects is Array:
		push_error("DialogueEffects: 'effects' must be a list.")
		return
	for effect in effects:
		if effect is Dictionary:
			apply(effect, session)
		else:
			push_error("DialogueEffects: each effect must be an object.")

static func apply(effect : Dictionary, session : DialogueSession) -> void:
	var state := session.state
	for action in ACTIONS:
		if not effect.has(action):
			continue
		var target := str(effect[action])
		match action:
			"set_flag":
				state.set_flag(target, bool(effect.get("value", true)))
			"clear_flag":
				state.set_flag(target, false)
			"set_fact":
				state.set_fact(target, effect.get("value"))
			"add_counter":
				state.add_counter(target, int(effect.get("amount", 1)))
			"set_counter":
				state.set_counter(target, int(effect.get("value", 0)))
			"event":
				var args : Variant = effect.get("args", {})
				DialogueEvents.get_shared().raised.emit(StringName(target), args if args is Dictionary else {})
			"notice":
				session.notice.emit(session.process_text(target))
		return
	push_error("DialogueEffects: effect has no known action (%s)." % ", ".join(PackedStringArray(ACTIONS)))

static func validate(effects : Variant) -> Array[String]:
	var problems : Array[String] = []
	if effects == null:
		return problems
	if effects is Dictionary:
		effects = [effects]
	if not effects is Array:
		problems.append("'effects' must be a list of objects")
		return problems
	for index in effects.size():
		var effect : Variant = effects[index]
		var label := "effect %d" % (index + 1)
		if not effect is Dictionary:
			problems.append("%s must be an object" % label)
			continue
		var actions_found : Array[String] = []
		for key in effect:
			var key_name := str(key)
			if ACTIONS.has(key_name):
				actions_found.append(key_name)
			elif not MODIFIER_KEYS.has(key_name):
				problems.append("%s: unknown key '%s'" % [label, key_name])
		if actions_found.size() != 1:
			problems.append("%s needs exactly one action (%s), found %d" % [label, ", ".join(PackedStringArray(ACTIONS)), actions_found.size()])
			continue
		var action := actions_found[0]
		if str(effect[action]).is_empty():
			problems.append("%s: '%s' needs a non-empty name or text" % [label, action])
		if action == "event" and effect.has("args") and not effect["args"] is Dictionary:
			problems.append("%s: 'args' must be an object" % label)
	return problems
