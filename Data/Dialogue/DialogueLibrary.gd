class_name DialogueLibrary
extends RefCounted
## Finds, parses and caches conversation and character files.
##
##   DialogueLibrary.load_conversation("depot_briefing")   # by id
##   DialogueLibrary.load_conversation("res://x/y.json")   # or by path
##   DialogueLibrary.register("generated_barks", { ... })  # or built in code
##
## Ids are looked up as "<folder>/<id>.json" in search_folders, in order.

const DEFAULT_CHARACTERS_PATH : String = "res://Data/Talking/characters.json"

static var search_folders : Array[String] = ["res://Data/Talking/discussions/", "res://Data/Talking/"]

static var _cache : Dictionary = {}
static var _characters_cache : Dictionary = {}
static var _registered : Dictionary = {}

#region Conversations
## Parsed conversation, or {} (with an error pushed) if it can't be loaded.
static func load_conversation(conversation : String) -> Dictionary:
	if _registered.has(conversation):
		return _registered[conversation]
	if _cache.has(conversation):
		return _cache[conversation]
	var result := fetch(conversation)
	if not str(result["error"]).is_empty():
		push_error("DialogueLibrary: %s" % result["error"])
		return {}
	_cache[conversation] = result["data"]
	return result["data"]

## Like load_conversation but reports problems instead of pushing errors.
## Returns { "data": Dictionary, "error": String }; error is "" on success.
static func fetch(conversation : String) -> Dictionary:
	if _registered.has(conversation):
		return {"data": _registered[conversation], "error": ""}
	var path := resolve_path(conversation)
	if path.is_empty():
		return {"data": {}, "error": "no conversation '%s' (searched %s)" % [conversation, ", ".join(PackedStringArray(search_folders))]}
	return parse_file(path)

static func resolve_path(conversation : String) -> String:
	if conversation.ends_with(".json"):
		return conversation
	for folder in search_folders:
		var candidate := folder.path_join(conversation + ".json")
		if FileAccess.file_exists(candidate):
			return candidate
	return ""

## Add a conversation built in code (procedural barks, tests, mods).
static func register(conversation_id : String, data : Dictionary) -> void:
	_registered[conversation_id] = data

static func unregister(conversation_id : String) -> void:
	_registered.erase(conversation_id)

## Every file in search_folders that looks like a conversation (has a "nodes" object).
static func list_conversations() -> Array[String]:
	var paths : Array[String] = []
	for folder in search_folders:
		for file_name in DirAccess.get_files_at(folder):
			if not file_name.ends_with(".json"):
				continue
			var path := folder.path_join(file_name)
			if paths.has(path):
				continue
			var parsed := parse_file(path)
			if parsed["data"] is Dictionary and (parsed["data"] as Dictionary).get("nodes") is Dictionary:
				paths.append(path)
	return paths
#endregion

#region Characters
static func load_characters(path : String = "") -> Dictionary:
	var key := DEFAULT_CHARACTERS_PATH if path.is_empty() else path
	if _characters_cache.has(key):
		return _characters_cache[key]
	var result := parse_file(key)
	if not str(result["error"]).is_empty():
		push_error("DialogueLibrary: %s" % result["error"])
		return {}
	_characters_cache[key] = result["data"]
	return result["data"]

static func get_character(character_id : String, characters_path : String = "") -> Dictionary:
	var character : Variant = load_characters(characters_path).get(character_id)
	return character if character is Dictionary else {}
#endregion

#region Files
## Returns { "data": Dictionary, "error": String } with the parser's line number on failure.
static func parse_file(path : String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"data": {}, "error": "file not found '%s'" % path}
	var json := JSON.new()
	var error := json.parse(FileAccess.get_file_as_string(path))
	if error != OK:
		return {"data": {}, "error": "'%s' line %d: %s" % [path, json.get_error_line(), json.get_error_message()]}
	if not json.data is Dictionary:
		return {"data": {}, "error": "'%s' must contain a JSON object at the top level" % path}
	return {"data": json.data, "error": ""}

## Forget parsed files (not code-registered conversations). Call after editing JSON at runtime.
static func clear_cache() -> void:
	_cache.clear()
	_characters_cache.clear()
#endregion
