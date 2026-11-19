class_name DialogueEvents
extends RefCounted
## Dialogue files never call into game systems. They raise events and the game decides
## what each one means:
##
##   DialogueEvents.get_shared().raised.connect(_on_dialogue_event)
##
##   func _on_dialogue_event(event_name : StringName, args : Dictionary) -> void:
##       match event_name:
##           &"give_item": Inventory.add(args.get("id", ""), args.get("count", 1))

signal raised(event_name : StringName, args : Dictionary)

static var _shared : DialogueEvents

static func get_shared() -> DialogueEvents:
	if _shared == null:
		_shared = DialogueEvents.new()
	return _shared
