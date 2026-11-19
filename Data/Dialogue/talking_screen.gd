
class_name TalkingScreen
extends DialoguePresenter

signal discussion_finished

@export_group("Discussion")
@export_file("*.json") var discussion_path : String = "res://Data/Dialogue/Discussions/depot_briefing.json"
@export var auto_start : bool = true
@export var npc_portrait : Texture2D

@export_group("Nodes", "node_")
@export var node_backdrop : HangarBackdrop
@export var node_topic_label : Label
@export var node_back_button : HangarButton
@export var node_dialogue_panel : DialoguePanel

var runner : DialogueRunner = DialogueRunner.new()

#region Lifecycle
func _ready() -> void:
	resized.connect(_update_focal_point)
	_update_focal_point()

	if npc_portrait != null:
		node_dialogue_panel.node_npc_portrait.texture = npc_portrait

	_connect_panel_signals()
	node_back_button.pressed.connect(_on_back_pressed)

	if auto_start:
		start_discussion()


func _exit_tree() -> void:
	runner.stop()

	if is_instance_valid(node_dialogue_panel):
		node_dialogue_panel.cancel()


func _update_focal_point() -> void:
	node_backdrop.focal_point = size * 0.5
#endregion

#region Discussion flow
func start_discussion(path_override : String = "") -> bool:
	var path_to_load := discussion_path if path_override.is_empty() else path_override

	if not runner.start(path_to_load, self, node_dialogue_panel.characters_path):
		return false

	node_topic_label.text = runner.session.title
	return true


func present_line(line : DialogueLine) -> void:
	node_dialogue_panel.present_line(line)


func present_choices(labels : Array[String]) -> void:
	node_dialogue_panel.present_choices(labels)


func present_notice(text : String) -> void:
	node_dialogue_panel.present_notice(text)


func close() -> void:
	node_dialogue_panel.close()
#endregion

#region Panel signals
func _connect_panel_signals() -> void:
	node_dialogue_panel.conversation_started.connect(_on_panel_conversation_started)
	node_dialogue_panel.conversation_finished.connect(_on_panel_conversation_finished)

	node_dialogue_panel.line_started.connect(_on_panel_line_started)
	node_dialogue_panel.line_finished.connect(_on_panel_line_finished)

	node_dialogue_panel.advance_requested.connect(_on_panel_advance_requested)
	node_dialogue_panel.choice_picked.connect(_on_panel_choice_picked)
	node_dialogue_panel.advanced.connect(_on_panel_advanced)

	node_dialogue_panel.character_started_talking.connect(_on_panel_character_started_talking)
	node_dialogue_panel.character_stopped_talking.connect(_on_panel_character_stopped_talking)

	node_dialogue_panel.player_started_talking.connect(_on_panel_player_started_talking)
	node_dialogue_panel.player_stopped_talking.connect(_on_panel_player_stopped_talking)


func _on_panel_conversation_started() -> void:
	conversation_started.emit()


func _on_panel_conversation_finished() -> void:
	conversation_finished.emit()
	discussion_finished.emit()


func _on_panel_line_started() -> void:
	line_started.emit()


func _on_panel_line_finished() -> void:
	line_finished.emit()


func _on_panel_advance_requested() -> void:
	advance_requested.emit()


func _on_panel_choice_picked(index : int) -> void:
	choice_picked.emit(index)


func _on_panel_advanced() -> void:
	advanced.emit()


func _on_panel_character_started_talking() -> void:
	character_started_talking.emit()


func _on_panel_character_stopped_talking() -> void:
	character_stopped_talking.emit()


func _on_panel_player_started_talking() -> void:
	player_started_talking.emit()


func _on_panel_player_stopped_talking() -> void:
	player_stopped_talking.emit()
#endregion

#region Input
func _on_back_pressed() -> void:
	runner.stop()
	close()
	get_tree().change_scene_to_file("res://Data/Menu/main_menu.tscn")
#endregion
