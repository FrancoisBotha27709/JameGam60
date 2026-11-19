class_name DialogueConditions
extends RefCounted

const COMPARATORS : Array[String] = ["eq", "neq", "gt", "gte", "lt", "lte"]

static func evaluate(condition : Variant, state : DialogueState, discussion_id : String = "") -> bool:
	match typeof(condition):
		TYPE_NIL:
			return true
		TYPE_BOOL:
			return condition
		TYPE_STRING:
			if (condition as String).strip_edges().is_empty():
				return true
		TYPE_ARRAY:
			for entry in condition:
				if not evaluate(entry, state, discussion_id):
					return false
			return true
		TYPE_DICTIONARY:
			return _evaluate_dictionary(condition, state, discussion_id)
	push_error("DialogueConditions: unsupported condition type '%s'." % type_string(typeof(condition)))
	return false

static func validate(condition : Variant) -> Array[String]:
	var problems : Array[String] = []
	_validate_into(condition, problems)
	return problems

static func _evaluate_dictionary(condition : Dictionary, state : DialogueState, discussion_id : String) -> bool:
	for key in condition:
		var key_name := str(key)
		if COMPARATORS.has(key_name):
			continue
		var passed := false
		match key_name:
			"all":
				passed = evaluate(condition[key], state, discussion_id)
			"any":
				passed = _any(condition[key], state, discussion_id)
			"not":
				passed = not evaluate(condition[key], state, discussion_id)
			"flag":
				passed = state.has_flag(str(condition[key]))
			"fact":
				passed = _compare(state.get_fact(str(condition[key]), null), condition, true)
			"counter":
				passed = _compare(state.get_counter(str(condition[key])), condition, false)
			"visited":
				passed = state.has_visited(discussion_id, str(condition[key]))
			"completed":
				passed = state.is_discussion_completed(str(condition[key]))
			"comment":
				passed = true
			_:
				push_error("DialogueConditions: unknown condition key '%s'." % key_name)
				return false
		if not passed:
			return false
	return true

static func _any(conditions : Variant, state : DialogueState, discussion_id : String) -> bool:
	if not conditions is Array:
		return evaluate(conditions, state, discussion_id)
	for entry in conditions:
		if evaluate(entry, state, discussion_id):
			return true
	return false

static func _compare(value : Variant, condition : Dictionary, is_fact : bool) -> bool:
	var has_comparator := false
	for comparator in COMPARATORS:
		if not condition.has(comparator):
			continue
		has_comparator = true
		if not _passes(value, comparator, condition[comparator]):
			return false
	if has_comparator:
		return true
	return bool(value) if is_fact else int(value) > 0

static func _passes(value : Variant, comparator : String, expected : Variant) -> bool:
	match comparator:
		"eq":
			return value == expected
		"neq":
			return value != expected
	if not (_is_number(value) and _is_number(expected)):
		return false
	var left := float(value)
	var right := float(expected)
	match comparator:
		"gt":
			return left > right
		"gte":
			return left >= right
		"lt":
			return left < right
		"lte":
			return left <= right
	return false

static func _is_number(value : Variant) -> bool:
	return typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT

static func _validate_into(condition : Variant, problems : Array[String]) -> void:
	match typeof(condition):
		TYPE_NIL, TYPE_BOOL:
			return
		TYPE_STRING:
			if (condition as String).strip_edges().is_empty():
				return
			problems.append("condition must be an object, a list or true/false, not String")
			return
		TYPE_ARRAY:
			for entry in condition:
				_validate_into(entry, problems)
			return
		TYPE_DICTIONARY:
			pass
		_:
			problems.append("condition must be an object, a list or true/false, not %s" % type_string(typeof(condition)))
			return
	var has_fact := false
	var has_counter := false
	var has_comparator := false
	for key in condition:
		var key_name := str(key)
		var value : Variant = condition[key]
		if COMPARATORS.has(key_name):
			has_comparator = true
			continue
		match key_name:
			"all", "any":
				if value is Array:
					_validate_into(value, problems)
				else:
					problems.append("'%s' needs a list of conditions" % key_name)
			"not":
				_validate_into(value, problems)
			"flag", "visited", "completed":
				if not (value is String and not (value as String).is_empty()):
					problems.append("'%s' needs a non-empty name" % key_name)
			"fact", "counter":
				if not (value is String and not (value as String).is_empty()):
					problems.append("'%s' needs a non-empty name" % key_name)
				has_fact = has_fact or key_name == "fact"
				has_counter = has_counter or key_name == "counter"
			"comment":
				pass
			_:
				problems.append("unknown condition key '%s'" % key_name)
	if has_comparator and not (has_fact or has_counter):
		problems.append("comparison (eq/neq/gt/gte/lt/lte) needs a 'fact' or 'counter' beside it")
	if has_fact and has_counter:
		problems.append("'fact' and 'counter' share comparison keys; split them with an 'all' list")