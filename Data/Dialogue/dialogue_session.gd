class_name DialogueSession
extends RefCounted
## Walks one conversation. Pure logic: no nodes, no UI. Presenters receive DialogueLine
## objects (via DialogueRunner) and never read raw dictionaries.
##
## Node types (inferred when "type" is omitted):
##   line    shows text; may have choices. Has "character", "text", optional "mood", "voice".
##   branch  picks a next node from "cases": [{ "if": cond, "next": id }], then "default".
##   action  runs its effects and moves on to "next".
##   end     finishes the conversation.
## Add your own with DialogueSession.register_node_type().
##
## Choices: "text", "next", optional "say" (what the player speaks instead of the label),
## "if" (condition), "once" (hide after taken this run), "effects", "echo": false
## (skip the spoken echo), "notice".

signal notice(text : String)
signal finished

const KEY_ID : String = "id"
const KEY_TITLE : String = "title"
const KEY_START : String = "start"
const KEY_NODES : String = "nodes"
const KEY_TYPE : String = "type"
const KEY_CHARACTER : String = "character"
const KEY_TEXT : String = "text"
const KEY_MOOD : String = "mood"
const KEY_VOICE : String = "voice"
const KEY_CHOICES : String = "choices"
const KEY_NEXT : String = "next"
const KEY_SAY : String = "say"
const KEY_RECORD : String = "record"
const KEY_EFFECTS : String = "effects"
const KEY_NOTICE : String = "notice"
const KEY_IF : String = "if"
const KEY_ONCE : String = "once"
const KEY_ECHO : String = "echo"
const KEY_CASES : String = "cases"
const KEY_DEFAULT : String = "default"
const KEY_NAME : String = "name"
const KEY_RANK : String = "rank"
const KEY_PORTRAIT : String = "portrait"
const KEY_PORTRAITS : String = "portraits"

const NODE_LINE : String = "line"
const NODE_BRANCH : String = "branch"
const NODE_ACTION : String = "action"
const NODE_END : String = "end"

const PLAYER_CHARACTER_ID : String = "player"
const UNKNOWN_NAME : String = "UNKNOWN"
const UNKNOWN_RANK : String = "UNREGISTERED"
## Branch/action nodes resolved in a row before the session gives up (guards bad loops).
const MAX_AUTOMATIC_STEPS : int = 64

## Optional last step for every line and choice label. Set it to run tr(), profanity
## filters, etc.: DialogueSession.text_filter = func(text, session): return tr(text)
static var text_filter : Callable = Callable()

static var _node_types : Dictionary = {}
static var _token_regex : RegEx

var discussion_id : String = ""
var title : String = ""
var state : DialogueState
## The spoken echo of the last choose() call, or null if the choice was silent.
var last_echo : DialogueLine

var _nodes : Dictionary = {}
var _characters : Dictionary = {}
var _current_node_id : String = ""
var _finished : bool = true
var _visible_choices : Array[Dictionary] = []
var _taken_once : Dictionary = {}
var _warned_characters : Dictionary = {}

#region Node type registry
## handler(node : Dictionary, session : DialogueSession) -> String (next node id, "" to end).
static func register_node_type(type_name : String, handler : Callable) -> void:
	_node_types[type_name] = handler

static func is_known_node_type(type_name : String) -> bool:
	return type_name in [NODE_LINE, NODE_BRANCH, NODE_ACTION, NODE_END] or _node_types.has(type_name)

static func node_type_of(node : Dictionary) -> String:
	if node.has(KEY_TYPE):
		return str(node[KEY_TYPE])
	if node.has(KEY_CASES):
		return NODE_BRANCH
	if node.has(KEY_TEXT) or node.has(KEY_CHOICES) or node.has(KEY_CHARACTER):
		return NODE_LINE
	return NODE_ACTION
#endregion

#region Lifecycle
## conversation is an id ("depot_briefing"), a path, or something passed to DialogueLibrary.register().
func begin(conversation : String, characters_path : String = "", dialogue_state : DialogueState = null) -> bool:
	state = dialogue_state if dialogue_state != null else DialogueState.get_shared()
	var data := DialogueLibrary.load_conversation(conversation)
	_characters = DialogueLibrary.load_characters(characters_path)
	var nodes : Variant = data.get(KEY_NODES, {})
	_nodes = nodes if nodes is Dictionary else {}
	var start_node_id := str(data.get(KEY_START, ""))
	if not _nodes.has(start_node_id):
		push_error("DialogueSession: start node '%s' not found in '%s'." % [start_node_id, conversation])
		_finished = true
		return false
	discussion_id = str(data.get(KEY_ID, conversation.get_file().get_basename()))
	title = str(data.get(KEY_TITLE, discussion_id))
	_taken_once.clear()
	_visible_choices.clear()
	last_echo = null
	_finished = false
	_enter(start_node_id)
	return true

func is_finished() -> bool:
	return _finished

func get_current_node_id() -> String:
	return _current_node_id
#endregion

#region Reading the conversation
func get_current_line() -> DialogueLine:
	var node := _get_current_node()
	var line := _build_line(
		str(node.get(KEY_CHARACTER, "")),
		process_text(str(node.get(KEY_TEXT, ""))),
		str(node.get(KEY_MOOD, "")),
		str(node.get(KEY_VOICE, ""))
	)
	line.node_id = _current_node_id
	line.choices = get_choice_labels()
	return line

func has_choices() -> bool:
	return not _finished and not _visible_choices.is_empty()

func get_choice_labels() -> Array[String]:
	var labels : Array[String] = []
	for entry in _visible_choices:
		labels.append(process_text(str((entry["data"] as Dictionary).get(KEY_TEXT, ""))))
	return labels

func get_character(character_id : String) -> Dictionary:
	var character : Variant = _characters.get(character_id)
	if character is Dictionary:
		return character
	if not character_id.is_empty() and not _warned_characters.has(character_id):
		_warned_characters[character_id] = true
		push_warning("DialogueSession: '%s' uses unknown character '%s'." % [discussion_id, character_id])
	return {}

## Substitutes {player}, {fact:name}, {counter:name}, then applies text_filter.
func process_text(text : String) -> String:
	var result := text
	if state != null and text.contains("{"):
		result = _substitute_tokens(result)
	if text_filter.is_valid():
		result = str(text_filter.call(result, self))
	return result
#endregion

#region Progressing
## Pick one of the currently visible choices (index into get_choice_labels()).
## Returns false if the index is invalid. The spoken echo is left in last_echo.
func choose(visible_index : int) -> bool:
	last_echo = null
	if _finished or visible_index < 0 or visible_index >= _visible_choices.size():
		return false
	var entry := _visible_choices[visible_index]
	var choice : Dictionary = entry["data"]
	var original_index : int = entry["index"]
	var raw_text := str(choice.get(KEY_TEXT, ""))
	var choice_text := process_text(raw_text)
	var next_node_id := _id_or_empty(choice.get(KEY_NEXT))

	if bool(choice.get(KEY_ONCE, false)):
		_taken_once[_once_key(_current_node_id, original_index)] = true
	state.record_choice(discussion_id, _current_node_id, original_index, choice_text, next_node_id)
	state.apply_record(choice.get(KEY_RECORD, {}))
	DialogueEffects.apply_all(choice.get(KEY_EFFECTS), self)
	var notice_text := str(choice.get(KEY_NOTICE, ""))
	if not notice_text.is_empty():
		notice.emit(process_text(notice_text))
	if bool(choice.get(KEY_ECHO, true)):
		last_echo = _build_line(PLAYER_CHARACTER_ID, process_text(str(choice.get(KEY_SAY, raw_text))), "", "")
		last_echo.node_id = _current_node_id

	_enter(next_node_id)
	state.commit()
	return true

## Move past a line without choices. Returns false when the conversation is over.
func advance() -> bool:
	if _finished:
		return false
	if has_choices():
		return true
	_enter(_id_or_empty(_get_current_node().get(KEY_NEXT)))
	return not _finished
#endregion

#region Internal
## Enter a node, then keep resolving automatic nodes (branch, action, ...) until a line is
## reached or the conversation ends.
func _enter(first_node_id : String) -> void:
	var node_id := first_node_id
	for _step in MAX_AUTOMATIC_STEPS:
		if node_id.is_empty():
			_finish()
			return
		var raw : Variant = _nodes.get(node_id)
		if not raw is Dictionary:
			push_error("DialogueSession: '%s' goes to missing node '%s'." % [discussion_id, node_id])
			_finish()
			return
		var node : Dictionary = raw
		_current_node_id = node_id
		state.mark_visited(discussion_id, node_id)
		state.apply_record(node.get(KEY_RECORD, {}))
		DialogueEffects.apply_all(node.get(KEY_EFFECTS), self)
		var type_name := node_type_of(node)
		if type_name == NODE_LINE:
			_refresh_choices(node)
			return
		if type_name == NODE_END:
			_finish()
			return
		node_id = _resolve_automatic(type_name, node)
	push_error("DialogueSession: '%s' ran %d automatic nodes in a row (loop?) near '%s'. Ending." % [discussion_id, MAX_AUTOMATIC_STEPS, _current_node_id])
	_finish()

func _resolve_automatic(type_name : String, node : Dictionary) -> String:
	match type_name:
		NODE_BRANCH:
			return _resolve_branch(node)
		NODE_ACTION:
			return _id_or_empty(node.get(KEY_NEXT))
	if _node_types.has(type_name):
		var handler : Callable = _node_types[type_name]
		return _id_or_empty(handler.call(node, self))
	push_error("DialogueSession: '%s' node '%s' has unknown type '%s'." % [discussion_id, _current_node_id, type_name])
	return ""

func _resolve_branch(node : Dictionary) -> String:
	var cases : Variant = node.get(KEY_CASES, [])
	if cases is Array:
		for branch_case in cases:
			if branch_case is Dictionary and DialogueConditions.evaluate(branch_case.get(KEY_IF), state, discussion_id):
				return _id_or_empty(branch_case.get(KEY_NEXT))
	return _id_or_empty(node.get(KEY_DEFAULT, node.get(KEY_NEXT)))

func _refresh_choices(node : Dictionary) -> void:
	_visible_choices.clear()
	var raw : Variant = node.get(KEY_CHOICES, [])
	if not raw is Array:
		return
	for index in raw.size():
		var choice : Variant = raw[index]
		if not choice is Dictionary:
			continue
		if bool(choice.get(KEY_ONCE, false)) and _taken_once.has(_once_key(_current_node_id, index)):
			continue
		if not DialogueConditions.evaluate(choice.get(KEY_IF), state, discussion_id):
			continue
		_visible_choices.append({"index": index, "data": choice})

func _finish() -> void:
	if _finished:
		return
	_finished = true
	_visible_choices.clear()
	state.complete_discussion(discussion_id)
	state.commit()
	finished.emit()

func _get_current_node() -> Dictionary:
	var node : Variant = _nodes.get(_current_node_id)
	return node if node is Dictionary else {}

func _build_line(character_id : String, text : String, mood : String, voice_override : String) -> DialogueLine:
	var character := get_character(character_id)
	var line := DialogueLine.new()
	line.speaker_id = character_id
	line.speaker_name = str(character.get(KEY_NAME, UNKNOWN_NAME))
	line.rank = str(character.get(KEY_RANK, UNKNOWN_RANK))
	line.mood = mood
	line.portrait = _portrait_for(character, mood)
	line.voice = voice_override if not voice_override.is_empty() else str(character.get(KEY_VOICE, ""))
	line.text = text
	line.is_player = character_id == PLAYER_CHARACTER_ID
	return line

func _portrait_for(character : Dictionary, mood : String) -> String:
	var portraits : Variant = character.get(KEY_PORTRAITS)
	if not mood.is_empty() and portraits is Dictionary and (portraits as Dictionary).has(mood):
		return str(portraits[mood])
	return str(character.get(KEY_PORTRAIT, ""))

func _substitute_tokens(text : String) -> String:
	if _token_regex == null:
		_token_regex = RegEx.create_from_string("\\{(player|fact:[A-Za-z0-9_]+|counter:[A-Za-z0-9_]+)\\}")
	var matches := _token_regex.search_all(text)
	matches.reverse()
	var result := text
	for token_match in matches:
		var token := token_match.get_string(1)
		var value := ""
		if token == "player":
			value = str(get_character(PLAYER_CHARACTER_ID).get(KEY_NAME, ""))
		elif token.begins_with("fact:"):
			value = str(state.get_fact(token.substr(5), ""))
		else:
			value = str(state.get_counter(token.substr(8)))
		result = result.substr(0, token_match.get_start()) + value + result.substr(token_match.get_end())
	return result

func _once_key(node_id : String, choice_index : int) -> String:
	return "%s#%d" % [node_id, choice_index]

## JSON null means "end here"; str(null) would give the text "<null>".
func _id_or_empty(value : Variant) -> String:
	return "" if value == null else str(value)
#endregion
