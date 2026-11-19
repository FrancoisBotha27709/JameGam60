class_name DialogueState
extends RefCounted

const FORMAT_VERSION : int = 1
const DEFAULT_SAVE_PATH : String = "user://dialogue_state.json"
const JSON_INDENT : String = "\t"

const KEY_VERSION : String = "version"
const KEY_DISCUSSIONS : String = "discussions"
const KEY_FLAGS : String = "flags"
const KEY_FACTS : String = "facts"
const KEY_COUNTERS : String = "counters"
const KEY_VISITED_NODES : String = "visited_nodes"
const KEY_CHOICES : String = "choices"
const KEY_COMPLETED : String = "completed"
const KEY_NODE : String = "node"
const KEY_INDEX : String = "index"
const KEY_TEXT : String = "text"
const KEY_NEXT : String = "next"
const KEY_TIME : String = "time"

static var _shared : DialogueState

var data : Dictionary = {}
var autosave_path : String = DEFAULT_SAVE_PATH

func _init() -> void:
	reset()

static func get_shared() -> DialogueState:
	if _shared == null:
		_shared = DialogueState.new()
		_shared.load_from_file()
	return _shared

func reset() -> void:
	data = {
		KEY_VERSION: FORMAT_VERSION,
		KEY_DISCUSSIONS: {},
		KEY_FLAGS: {},
		KEY_FACTS: {},
		KEY_COUNTERS: {},
	}

func mark_visited(discussion_id : String, node_id : String) -> void:
	var visited_nodes : Array = _get_discussion_entry(discussion_id)[KEY_VISITED_NODES]
	if not visited_nodes.has(node_id):
		visited_nodes.append(node_id)

func record_choice(discussion_id : String, node_id : String, choice_index : int, choice_text : String, next_node_id : String) -> void:
	var choice_history : Array = _get_discussion_entry(discussion_id)[KEY_CHOICES]
	choice_history.append({
		KEY_NODE: node_id,
		KEY_INDEX: choice_index,
		KEY_TEXT: choice_text,
		KEY_NEXT: next_node_id,
		KEY_TIME: Time.get_unix_time_from_system(),
	})

func complete_discussion(discussion_id : String) -> void:
	_get_discussion_entry(discussion_id)[KEY_COMPLETED] = true

func set_flag(flag_name : String, value : bool = true) -> void:
	data[KEY_FLAGS][flag_name] = value

func set_fact(fact_name : String, value : Variant) -> void:
	data[KEY_FACTS][fact_name] = value

func set_counter(counter_name : String, value : int) -> void:
	data[KEY_COUNTERS][counter_name] = value

func add_counter(counter_name : String, amount : int = 1) -> void:
	set_counter(counter_name, get_counter(counter_name) + amount)

func apply_record(record : Variant) -> void:
	if not record is Dictionary:
		return
	var flags : Dictionary = data[KEY_FLAGS]
	var facts : Dictionary = data[KEY_FACTS]
	var record_flags : Variant = record.get(KEY_FLAGS)
	var record_facts : Variant = record.get(KEY_FACTS)
	var counter_changes : Variant = record.get(KEY_COUNTERS)
	if record_flags is Dictionary:
		flags.merge(record_flags, true)
	if record_facts is Dictionary:
		facts.merge(record_facts, true)
	if counter_changes is Dictionary:
		for counter_name : String in counter_changes:
			add_counter(counter_name, int(counter_changes[counter_name]))

func commit() -> void:
	if not autosave_path.is_empty():
		save_to_file(autosave_path)

func has_flag(flag_name : String) -> bool:
	return bool(data[KEY_FLAGS].get(flag_name, false))

func get_fact(fact_name : String, default_value : Variant = null) -> Variant:
	return data[KEY_FACTS].get(fact_name, default_value)

func get_counter(counter_name : String) -> int:
	return int(data[KEY_COUNTERS].get(counter_name, 0))

func has_visited(discussion_id : String, node_id : String) -> bool:
	var entry : Dictionary = data[KEY_DISCUSSIONS].get(discussion_id, {})
	return (entry.get(KEY_VISITED_NODES, []) as Array).has(node_id)

func is_discussion_completed(discussion_id : String) -> bool:
	var entry : Dictionary = data[KEY_DISCUSSIONS].get(discussion_id, {})
	return bool(entry.get(KEY_COMPLETED, false))

func get_choice_history(discussion_id : String) -> Array:
	var entry : Dictionary = data[KEY_DISCUSSIONS].get(discussion_id, {})
	return entry.get(KEY_CHOICES, [])

func to_dict() -> Dictionary:
	return data.duplicate(true)

func load_dict(source : Dictionary) -> Error:
	reset()
	if int(source.get(KEY_VERSION, FORMAT_VERSION)) > FORMAT_VERSION:
		push_warning("DialogueState: save data comes from a newer version (%s)." % str(source.get(KEY_VERSION)))
	for section_name : String in [KEY_DISCUSSIONS, KEY_FLAGS, KEY_FACTS, KEY_COUNTERS]:
		var section : Variant = source.get(section_name, {})
		if section is Dictionary:
			data[section_name].merge(section, true)
	return OK

func save_to_file(path : String = DEFAULT_SAVE_PATH) -> Error:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify(data, JSON_INDENT))
	return OK

func load_from_file(path : String = DEFAULT_SAVE_PATH) -> Error:
	if not FileAccess.file_exists(path):
		return ERR_FILE_NOT_FOUND
	var parsed : Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary:
		return ERR_PARSE_ERROR
	return load_dict(parsed)

func _get_discussion_entry(discussion_id : String) -> Dictionary:
	var discussions : Dictionary = data[KEY_DISCUSSIONS]
	if not discussions.has(discussion_id):
		discussions[discussion_id] = {
			KEY_VISITED_NODES: [],
			KEY_CHOICES: [],
			KEY_COMPLETED: false,
		}
	return discussions[discussion_id]