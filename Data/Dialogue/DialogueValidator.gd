class_name DialogueValidator
extends RefCounted
## Static checks for conversation files, so typos show up at startup instead of as a blank
## screen mid-playtest. Each issue is a string starting with "ERROR" or "WARN".
##
##   DialogueValidator.report("depot_briefing")   # push_error / push_warning, returns error count
##   DialogueValidator.validate_all()             # every conversation in the search folders
##
## Checks: JSON syntax, missing start/targets, unknown characters and moods, unreachable
## nodes, automatic-node loops, malformed conditions/effects, unknown keys (typos),
## and unbalanced BBCode.

const TOP_LEVEL_KEYS : Array[String] = ["id", "title", "start", "nodes", "comment"]
const COMMON_NODE_KEYS : Array[String] = ["type", "effects", "record", "comment"]
const LINE_KEYS : Array[String] = ["character", "text", "mood", "voice", "choices", "next"]
const BRANCH_KEYS : Array[String] = ["cases", "default", "next"]
const ACTION_KEYS : Array[String] = ["next"]
const CHOICE_KEYS : Array[String] = ["text", "say", "next", "if", "once", "effects", "record", "notice", "echo", "comment"]
const CASE_KEYS : Array[String] = ["if", "next", "comment"]
const PAIRED_BBCODE_TAGS : Array[String] = [
	"b", "i", "u", "s", "code", "color", "font_size", "font", "center", "left", "right", "fill",
	"url", "img", "indent", "outline_color", "outline_size", "bgcolor", "fgcolor", "wave",
	"tornado", "shake", "fade", "rainbow", "pulse", "table", "cell", "p", "ul", "ol", "hint",
]

static var _bbcode_regex : RegEx

#region Entry points
## Validate one conversation (id or path) plus the character file. Returns the issue list.
static func validate(conversation : String, characters_path : String = "") -> Array[String]:
	var issues : Array[String] = []
	var fetched := DialogueLibrary.fetch(conversation)
	if not str(fetched["error"]).is_empty():
		issues.append(_issue("ERROR", conversation, "", str(fetched["error"])))
		return issues
	var characters := DialogueLibrary.load_characters(characters_path)
	issues.append_array(validate_data(fetched["data"], characters, conversation))
	return issues

## Validate already-parsed data. `label` names the conversation in messages.
static func validate_data(data : Dictionary, characters : Dictionary, label : String) -> Array[String]:
	var issues : Array[String] = []
	for key in data:
		if not TOP_LEVEL_KEYS.has(str(key)):
			issues.append(_issue("WARN", label, "", "unknown top-level key '%s'" % str(key)))
	var nodes : Variant = data.get("nodes")
	if not nodes is Dictionary or (nodes as Dictionary).is_empty():
		issues.append(_issue("ERROR", label, "", "'nodes' must be a non-empty object"))
		return issues
	var node_map : Dictionary = nodes
	var start := str(data.get("start", ""))
	if not node_map.has(start):
		issues.append(_issue("ERROR", label, "", "start node '%s' does not exist" % start))
	for node_id in node_map:
		_check_node(str(node_id), node_map[node_id], node_map, characters, label, issues)
	if node_map.has(start):
		_check_reachability(start, node_map, label, issues)
	_check_automatic_loops(node_map, label, issues)
	return issues

static func validate_characters(characters : Dictionary, label : String = "characters") -> Array[String]:
	var issues : Array[String] = []
	if not characters.has("player"):
		issues.append(_issue("ERROR", label, "", "missing the 'player' character"))
	for character_id in characters:
		var character : Variant = characters[character_id]
		if not character is Dictionary:
			issues.append(_issue("ERROR", label, str(character_id), "must be an object"))
			continue
		if str(character.get("name", "")).is_empty():
			issues.append(_issue("ERROR", label, str(character_id), "missing 'name'"))
		var portrait_paths : Array[String] = []
		if character.has("portrait"):
			portrait_paths.append(str(character["portrait"]))
		var portraits : Variant = character.get("portraits", {})
		if portraits is Dictionary:
			for mood in portraits:
				portrait_paths.append(str(portraits[mood]))
		for path in portrait_paths:
			if not ResourceLoader.exists(path):
				issues.append(_issue("WARN", label, str(character_id), "portrait file not found: %s" % path))
	return issues

## Validate one conversation and its characters, push each issue to the debugger.
## Returns the number of errors.
static func report(conversation : String, characters_path : String = "") -> int:
	var issues := validate(conversation, characters_path)
	issues.append_array(validate_characters(DialogueLibrary.load_characters(characters_path)))
	return _emit(issues)

## Validate every conversation in DialogueLibrary.search_folders. Returns the error count.
static func validate_all(characters_path : String = "") -> int:
	var issues := validate_characters(DialogueLibrary.load_characters(characters_path))
	for path in DialogueLibrary.list_conversations():
		issues.append_array(validate(path, characters_path))
	return _emit(issues)

static func count_errors(issues : Array[String]) -> int:
	var count := 0
	for issue in issues:
		if issue.begins_with("ERROR"):
			count += 1
	return count
#endregion

#region Nodes
static func _check_node(node_id : String, raw : Variant, nodes : Dictionary, characters : Dictionary, label : String, issues : Array[String]) -> void:
	if not raw is Dictionary:
		issues.append(_issue("ERROR", label, node_id, "node must be an object"))
		return
	var node : Dictionary = raw
	var type_name := DialogueSession.node_type_of(node)
	if not DialogueSession.is_known_node_type(type_name):
		issues.append(_issue("ERROR", label, node_id, "unknown node type '%s'" % type_name))
		return

	var allowed : Array[String] = COMMON_NODE_KEYS.duplicate()
	match type_name:
		DialogueSession.NODE_LINE:
			allowed.append_array(LINE_KEYS)
		DialogueSession.NODE_BRANCH:
			allowed.append_array(BRANCH_KEYS)
		DialogueSession.NODE_ACTION:
			allowed.append_array(ACTION_KEYS)
	if type_name in [DialogueSession.NODE_LINE, DialogueSession.NODE_BRANCH, DialogueSession.NODE_ACTION, DialogueSession.NODE_END]:
		for key in node:
			if not allowed.has(str(key)):
				issues.append(_issue("WARN", label, node_id, "unknown key '%s' for a %s node (typo?)" % [str(key), type_name]))

	if node.has("record") and not node["record"] is Dictionary:
		issues.append(_issue("ERROR", label, node_id, "'record' must be an object"))
	for problem in DialogueEffects.validate(node.get("effects")):
		issues.append(_issue("ERROR", label, node_id, problem))

	match type_name:
		DialogueSession.NODE_LINE:
			_check_line(node_id, node, nodes, characters, label, issues)
		DialogueSession.NODE_BRANCH:
			_check_branch(node_id, node, nodes, label, issues)
		DialogueSession.NODE_ACTION:
			_check_target(node.get("next"), nodes, label, node_id, "'next'", issues)
			if not node.has("next"):
				issues.append(_issue("WARN", label, node_id, "action node has no 'next'; the conversation ends here (use \"next\": null to say so)"))

static func _check_line(node_id : String, node : Dictionary, nodes : Dictionary, characters : Dictionary, label : String, issues : Array[String]) -> void:
	var character_id := str(node.get("character", ""))
	if character_id.is_empty():
		issues.append(_issue("ERROR", label, node_id, "line has no 'character'"))
	elif not characters.has(character_id):
		issues.append(_issue("ERROR", label, node_id, "unknown character '%s'" % character_id))
	else:
		var mood := str(node.get("mood", ""))
		var portraits : Variant = (characters[character_id] as Dictionary).get("portraits", {})
		if not mood.is_empty() and not (portraits is Dictionary and (portraits as Dictionary).has(mood)):
			issues.append(_issue("WARN", label, node_id, "character '%s' has no portrait for mood '%s' (default portrait is used)" % [character_id, mood]))
	var text := str(node.get("text", ""))
	if text.strip_edges().is_empty():
		issues.append(_issue("ERROR", label, node_id, "line has no 'text'"))
	_check_bbcode(text, label, node_id, issues)

	if node.has("choices"):
		_check_choices(node_id, node, nodes, label, issues)
	elif not node.has("next"):
		issues.append(_issue("WARN", label, node_id, "no 'next' and no choices; the conversation ends here (use \"next\": null to say so)"))
	if node.has("next"):
		_check_target(node["next"], nodes, label, node_id, "'next'", issues)

static func _check_choices(node_id : String, node : Dictionary, nodes : Dictionary, label : String, issues : Array[String]) -> void:
	var choices : Variant = node["choices"]
	if not choices is Array or (choices as Array).is_empty():
		issues.append(_issue("ERROR", label, node_id, "'choices' must be a non-empty list"))
		return
	var always_available := false
	for index in choices.size():
		var choice : Variant = choices[index]
		var where := "choice %d" % (index + 1)
		if not choice is Dictionary:
			issues.append(_issue("ERROR", label, node_id, "%s must be an object" % where))
			continue
		for key in choice:
			if not CHOICE_KEYS.has(str(key)):
				issues.append(_issue("WARN", label, node_id, "%s: unknown key '%s' (typo?)" % [where, str(key)]))
		var text := str(choice.get("text", ""))
		if text.strip_edges().is_empty():
			issues.append(_issue("ERROR", label, node_id, "%s has no 'text'" % where))
		_check_bbcode(text, label, node_id, issues)
		if choice.has("say"):
			_check_bbcode(str(choice["say"]), label, node_id, issues)
		if not choice.has("next"):
			issues.append(_issue("ERROR", label, node_id, "%s has no 'next' (use null to end the conversation)" % where))
		else:
			_check_target(choice["next"], nodes, label, node_id, "%s 'next'" % where, issues)
		for problem in DialogueConditions.validate(choice.get("if")):
			issues.append(_issue("ERROR", label, node_id, "%s: %s" % [where, problem]))
		for problem in DialogueEffects.validate(choice.get("effects")):
			issues.append(_issue("ERROR", label, node_id, "%s: %s" % [where, problem]))
		if choice.has("record") and not choice["record"] is Dictionary:
			issues.append(_issue("ERROR", label, node_id, "%s: 'record' must be an object" % where))
		if not choice.has("if") and not bool(choice.get("once", false)):
			always_available = true
	if not always_available and not node.has("next"):
		issues.append(_issue("WARN", label, node_id, "every choice can disappear (if/once) and there is no 'next'; the conversation would end if they all do"))

static func _check_branch(node_id : String, node : Dictionary, nodes : Dictionary, label : String, issues : Array[String]) -> void:
	var cases : Variant = node.get("cases", [])
	if not cases is Array:
		issues.append(_issue("ERROR", label, node_id, "'cases' must be a list"))
		cases = []
	for index in (cases as Array).size():
		var branch_case : Variant = cases[index]
		var where := "case %d" % (index + 1)
		if not branch_case is Dictionary:
			issues.append(_issue("ERROR", label, node_id, "%s must be an object" % where))
			continue
		for key in branch_case:
			if not CASE_KEYS.has(str(key)):
				issues.append(_issue("WARN", label, node_id, "%s: unknown key '%s' (typo?)" % [where, str(key)]))
		if not branch_case.has("next"):
			issues.append(_issue("ERROR", label, node_id, "%s has no 'next'" % where))
		else:
			_check_target(branch_case["next"], nodes, label, node_id, "%s 'next'" % where, issues)
		for problem in DialogueConditions.validate(branch_case.get("if")):
			issues.append(_issue("ERROR", label, node_id, "%s: %s" % [where, problem]))
	for key in ["default", "next"]:
		if node.has(key):
			_check_target(node[key], nodes, label, node_id, "'%s'" % key, issues)
	if not node.has("default") and not node.has("next"):
		issues.append(_issue("WARN", label, node_id, "branch has no 'default'; the conversation ends if no case matches"))

static func _check_target(value : Variant, nodes : Dictionary, label : String, node_id : String, what : String, issues : Array[String]) -> void:
	if value == null:
		return
	var target := str(value)
	if target.is_empty():
		issues.append(_issue("ERROR", label, node_id, "%s is an empty string (use null to end the conversation)" % what))
	elif not nodes.has(target):
		issues.append(_issue("ERROR", label, node_id, "%s points to missing node '%s'" % [what, target]))
#endregion

#region Graph checks
static func _edges(node : Dictionary) -> Array[String]:
	var targets : Array[String] = []
	_add_target(targets, node.get("next"))
	_add_target(targets, node.get("default"))
	var cases : Variant = node.get("cases", [])
	if cases is Array:
		for branch_case in cases:
			if branch_case is Dictionary:
				_add_target(targets, branch_case.get("next"))
	var choices : Variant = node.get("choices", [])
	if choices is Array:
		for choice in choices:
			if choice is Dictionary:
				_add_target(targets, choice.get("next"))
	return targets

static func _add_target(targets : Array[String], value : Variant) -> void:
	if value != null and not str(value).is_empty():
		targets.append(str(value))

static func _check_reachability(start : String, nodes : Dictionary, label : String, issues : Array[String]) -> void:
	var seen : Dictionary = {start: true}
	var queue : Array[String] = [start]
	while not queue.is_empty():
		var node_id : String = queue.pop_front()
		var node : Variant = nodes.get(node_id)
		if not node is Dictionary:
			continue
		for target in _edges(node):
			if nodes.has(target) and not seen.has(target):
				seen[target] = true
				queue.append(target)
	for node_id in nodes:
		if not seen.has(str(node_id)):
			issues.append(_issue("WARN", label, str(node_id), "unreachable from the start node"))

static func _is_automatic(raw : Variant) -> bool:
	if not raw is Dictionary:
		return false
	var type_name := DialogueSession.node_type_of(raw)
	return type_name != DialogueSession.NODE_LINE and type_name != DialogueSession.NODE_END

static func _check_automatic_loops(nodes : Dictionary, label : String, issues : Array[String]) -> void:
	var done : Dictionary = {}
	for node_id in nodes:
		var path : Array[String] = []
		_visit_automatic(str(node_id), nodes, path, done, label, issues)

static func _visit_automatic(node_id : String, nodes : Dictionary, path : Array[String], done : Dictionary, label : String, issues : Array[String]) -> void:
	if done.has(node_id) or not nodes.has(node_id) or not _is_automatic(nodes[node_id]):
		return
	var loop_start := path.find(node_id)
	if loop_start != -1:
		var loop : Array = path.slice(loop_start)
		loop.append(node_id)
		issues.append(_issue("WARN", label, node_id, "branch/action nodes loop: %s (the session stops after %d steps if conditions never change)" % [" > ".join(PackedStringArray(loop)), DialogueSession.MAX_AUTOMATIC_STEPS]))
		return
	path.append(node_id)
	for target in _edges(nodes[node_id]):
		_visit_automatic(target, nodes, path, done, label, issues)
	path.pop_back()
	done[node_id] = true
#endregion

#region Text
static func _check_bbcode(text : String, label : String, node_id : String, issues : Array[String]) -> void:
	if not text.contains("["):
		return
	if _bbcode_regex == null:
		_bbcode_regex = RegEx.create_from_string("\\[(/?)([A-Za-z_][A-Za-z0-9_]*)(?:[= ][^\\]]*)?\\]")
	var open_tags : Array[String] = []
	for tag_match in _bbcode_regex.search_all(text):
		var tag := tag_match.get_string(2).to_lower()
		if not PAIRED_BBCODE_TAGS.has(tag):
			continue
		if tag_match.get_string(1).is_empty():
			open_tags.append(tag)
			continue
		var open_index := open_tags.rfind(tag)
		if open_index == -1:
			issues.append(_issue("WARN", label, node_id, "BBCode [/%s] has no matching opening tag" % tag))
		else:
			if open_index != open_tags.size() - 1:
				issues.append(_issue("WARN", label, node_id, "BBCode tags overlap near [/%s]" % tag))
			open_tags.resize(open_index)
	for tag in open_tags:
		issues.append(_issue("WARN", label, node_id, "BBCode [%s] is never closed" % tag))
#endregion

static func _issue(severity : String, label : String, node_id : String, message : String) -> String:
	var location := label if node_id.is_empty() else "%s > %s" % [label, node_id]
	return "%s  %s: %s" % [severity if severity.length() >= 5 else severity + " ", location, message]

static func _emit(issues : Array[String]) -> int:
	for issue in issues:
		if issue.begins_with("ERROR"):
			push_error("DialogueValidator: " + issue)
		else:
			push_warning("DialogueValidator: " + issue)
	return count_errors(issues)
