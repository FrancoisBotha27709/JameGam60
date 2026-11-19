class_name DialogueLine
extends RefCounted
## One displayable line of dialogue. Presenters read this and never touch raw JSON.

var node_id : String = ""
var speaker_id : String = ""
var speaker_name : String = ""
var rank : String = ""
var portrait : String = ""
var voice : String = ""
var text : String = ""
var mood : String = ""
## Decided in exactly one place (DialogueSession): speaker_id == "player".
var is_player : bool = false
## Labels of the choices that follow this line, already filtered by conditions.
var choices : Array[String] = []

func has_choices() -> bool:
	return not choices.is_empty()
