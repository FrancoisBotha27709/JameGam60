class_name DialoguePanel
extends DialoguePresenter

const CHARACTERS_PER_SECOND : float = 45.0
const MINIMUM_TYPE_TIME : float = 0.2
const STAGE_FADE_TIME : float = 0.25
const HIDE_CHOICES_TIME : float = 0.2
const NOTICE_FADE_TIME : float = 0.3
const NOTICE_HOLD_TIME : float = 2.5
const FADE_TIME_RATIO : float = 0.5
const DIMMED_STAGE_COLOR : Color = Color(0.45, 0.5, 0.6)
const RANK_PREFIX : String = "// "
const NOTICE_PREFIX : String = "// DATA LOGGED: "
const REVEAL_HIDDEN : float = 0.0
const REVEAL_SHOWN : float = 1.0
const TRANSPARENT : float = 0.0
const OPAQUE : float = 1.0
const HINT_ALPHA : float = 0.5
const FIRST_CHOICE_INDEX : int = 0
const PLAYER_ID : String = "player"

@export_group("Discussion")
@export_file("*.json") var characters_path : String = "res://Data/Dialogue/characters.json"
@export_group("Time")
@export_range(0.0, 1.0, 0.01) var frozen_time_scale : float = 0.0
@export_range(0.0, 3.0, 0.05, "suffix:s") var slow_down_time : float = 0.6
@export_range(0.0, 3.0, 0.05, "suffix:s") var resume_time : float = 0.4
@export_group("Nodes", "node_")
@export var node_frame : Control
@export var node_npc_stage : Control
@export var node_player_stage : Control
@export var node_npc_portrait : TextureRect
@export var node_ship : TextureRect
@export var node_header : HBoxContainer
@export var node_name_label : Label
@export var node_rank_label : Label
@export var player_node_name_label : Label
@export var player_node_rank_label : Label
@export var node_speech : RichTextLabel
@export var node_choices : VBoxContainer
@export var node_notice_label : Label
@export var node_hint_label : Label

var _audio : Node
var _voice_player : Node
var _current_voice : String = ""
var _choice_buttons : Array[HangarButton] = []
var _choices_open : bool = false
var _is_open : bool = false
var _holds_time_scale : bool = false
var _resume_time_scale : float = 1.0
var _speaker_is_player : bool = false
var _speaker_is_talking : bool = false
var _talking_is_player : bool = false
var _type_tween : Tween
var _fade_tween : Tween
var _stage_tween : Tween
var _choice_tween : Tween
var _notice_tween : Tween
var _time_tween : Tween

func _ready() -> void:
	_audio = get_node_or_null("/root/Audio")
	_collect_choice_buttons()
	_load_player_portrait()
	node_frame.modulate.a = TRANSPARENT
	node_notice_label.modulate.a = TRANSPARENT
	node_hint_label.modulate.a = TRANSPARENT
	hide()

func _exit_tree() -> void:
	_stop_voice()
	_stop_speaker_talking()

	if _holds_time_scale:
		Engine.time_scale = _resume_time_scale
		_holds_time_scale = false

func _collect_choice_buttons() -> void:
	for child in node_choices.get_children():
		var button := child as HangarButton
		if button != null:
			button.hide()
			_choice_buttons.append(button)
			button.pressed.connect(_pick.bind(_choice_buttons.size() - 1))

func _load_player_portrait() -> void:
	var player_data := DialogueLibrary.get_character(PLAYER_ID, characters_path)
	var portrait_path := str(player_data.get(DialogueSession.KEY_PORTRAIT, ""))
	if not portrait_path.is_empty():
		node_ship.texture = load(portrait_path) as Texture2D

func _open_for_conversation() -> void:
	if _is_open:
		return

	_is_open = true
	node_frame.mouse_filter = Control.MOUSE_FILTER_STOP

	if not _holds_time_scale:
		_holds_time_scale = true
		_resume_time_scale = Engine.time_scale

	node_npc_stage.modulate = Color.WHITE
	node_player_stage.modulate = Color.WHITE

	show()

	_time_tween = _tween_time_scale(frozen_time_scale, slow_down_time)
	_fade_to(OPAQUE)

	conversation_started.emit()


func cancel() -> void:
	if not _is_open:
		return

	close()

func is_open() -> bool:
	return _is_open

func present_line(line : DialogueLine) -> void:
	_open_for_conversation()

	_stop_speaker_talking()

	_speaker_is_player = line.is_player
	_current_voice = line.voice

	if not line.is_player and not line.portrait.is_empty():
		node_npc_portrait.texture = load(line.portrait) as Texture2D

	line_started.emit()
	_start_speaker_talking()

	if line.is_player:
		player_node_name_label.text = line.speaker_name
		player_node_rank_label.text = RANK_PREFIX + line.rank
		node_name_label.text = ""
		node_rank_label.text = ""
	else:
		node_name_label.text = line.speaker_name
		node_rank_label.text = RANK_PREFIX + line.rank
		player_node_name_label.text = ""
		player_node_rank_label.text = ""
	node_header.alignment = BoxContainer.ALIGNMENT_END if line.is_player else BoxContainer.ALIGNMENT_BEGIN
	node_speech.text = line.text
	node_speech.visible_ratio = REVEAL_HIDDEN
	node_hint_label.modulate.a = TRANSPARENT

	_stage_tween = _restart_tween(_stage_tween).set_parallel()
	_stage_tween.tween_property(node_npc_stage, "modulate", DIMMED_STAGE_COLOR if line.is_player else Color.WHITE, STAGE_FADE_TIME)
	_stage_tween.tween_property(node_player_stage, "modulate", Color.WHITE if line.is_player else DIMMED_STAGE_COLOR, STAGE_FADE_TIME)

	var type_time := maxf(node_speech.get_parsed_text().length() / CHARACTERS_PER_SECOND, MINIMUM_TYPE_TIME)
	_type_tween = _restart_tween(_type_tween)
	_type_tween.tween_property(node_speech, "visible_ratio", REVEAL_SHOWN, type_time)
	_type_tween.finished.connect(_finish_line)
	_start_voice()

func present_choices(labels : Array[String]) -> void:
	if labels.is_empty():
		return
	_choices_open = true
	node_hint_label.modulate.a = TRANSPARENT
	_choice_tween = _restart_tween(_choice_tween).set_parallel()
	for button_index in _choice_buttons.size():
		var button := _choice_buttons[button_index]
		button.visible = button_index < labels.size()
		if not button.visible:
			continue
		button.text = labels[button_index]
		button.set_reveal(REVEAL_HIDDEN)
		_choice_tween.tween_method(button.set_reveal, REVEAL_HIDDEN, REVEAL_SHOWN, MenuStyle.REVEAL_DURATION) \
			.set_delay(button_index * MenuStyle.REVEAL_STAGGER).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_choice_buttons[FIRST_CHOICE_INDEX].focus_button()

func present_notice(text : String) -> void:
	node_notice_label.text = NOTICE_PREFIX + text
	_notice_tween = _restart_tween(_notice_tween)
	_notice_tween.tween_property(node_notice_label, "modulate:a", OPAQUE, NOTICE_FADE_TIME)
	_notice_tween.tween_interval(NOTICE_HOLD_TIME)
	_notice_tween.tween_property(node_notice_label, "modulate:a", TRANSPARENT, NOTICE_FADE_TIME)

func close() -> void:
	if not _is_open:
		return

	_is_open = false
	_choices_open = false
	_stop_voice()
	_stop_speaker_talking()

	if _type_tween != null:
		_type_tween.kill()
	_hide_choices_now()

	_time_tween = _tween_time_scale(_resume_time_scale, resume_time)
	_time_tween.finished.connect(_on_time_restored)

	_fade_to(TRANSPARENT)

func _finish_line() -> void:
	node_speech.visible_ratio = REVEAL_SHOWN
	_stop_voice()
	_stop_speaker_talking()
	_current_voice = ""

	if not _choices_open:
		node_hint_label.modulate.a = HINT_ALPHA

	line_finished.emit()

func _pick(index : int) -> void:
	if not _choices_open:
		return
	_choices_open = false
	_choice_tween = _restart_tween(_choice_tween).set_parallel()
	for button in _choice_buttons:
		if button.visible:
			_choice_tween.tween_method(button.set_reveal, REVEAL_SHOWN, REVEAL_HIDDEN, HIDE_CHOICES_TIME)
	_choice_tween.chain().tween_callback(_hide_choices_now)
	choice_picked.emit(index)

#region Speaker events
func _start_speaker_talking() -> void:
	if _speaker_is_talking:
		_stop_speaker_talking()

	_speaker_is_talking = true
	_talking_is_player = _speaker_is_player

	if _talking_is_player:
		player_started_talking.emit()
	else:
		character_started_talking.emit()

func _stop_speaker_talking() -> void:
	if not _speaker_is_talking:
		return

	_speaker_is_talking = false

	if _talking_is_player:
		player_stopped_talking.emit()
	else:
		character_stopped_talking.emit()
#endregion

func _hide_choices_now() -> void:
	for button in _choice_buttons:
		button.hide()

func _start_voice() -> void:
	if _audio == null or _current_voice.is_empty():
		return
	_stop_voice()
	_voice_player = _audio.loop(_current_voice, self, 0.0, 1.0, false)

func _stop_voice() -> void:
	if _audio == null or not is_instance_valid(_voice_player):
		_voice_player = null
		return
	AudioTrigger.stop_loop_unscaled(_audio, _voice_player, 0.2, get_tree())
	_voice_player = null

func _fade_to(target_alpha : float) -> void:
	_fade_tween = _restart_tween(_fade_tween)
	_fade_tween.tween_property(node_frame, "modulate:a", target_alpha, maxf(slow_down_time, resume_time) * FADE_TIME_RATIO)

func _tween_time_scale(target_scale : float, duration : float) -> Tween:
	var tween := _restart_tween(_time_tween)
	tween.tween_method(_apply_time_scale, Engine.time_scale, target_scale, duration)
	return tween

func _apply_time_scale(value : float) -> void:
	Engine.time_scale = value

func _on_time_restored() -> void:
	if _is_open:
		return
	node_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_holds_time_scale = false
	hide()
	conversation_finished.emit()

func _restart_tween(existing : Tween) -> Tween:
	if existing != null:
		existing.kill()
	return create_tween().set_ignore_time_scale(true)


func _unhandled_input(event : InputEvent) -> void:
	if not _is_open:
		return

	# Hover effects on choice buttons still need motion events.
	if event is InputEventMouseMotion:
		return

	# Everything else is consumed here; nothing reaches the player, touch controls, pause menu, etc.
	get_viewport().set_input_as_handled()

	var mouse_event := event as InputEventMouseButton
	if mouse_event != null:
		if mouse_event.pressed and mouse_event.button_index == MOUSE_BUTTON_LEFT:
			if _choices_open:
				var hovered := _choice_index_under_mouse()
				if hovered >= 0:
					_pick(hovered)
			else:
				_advance_or_skip()
		return

	if event.is_action_pressed(&"ui_accept"):
		if _choices_open:
			var focused := _focused_choice_index()
			_pick(focused if focused >= 0 else FIRST_CHOICE_INDEX)
		else:
			_advance_or_skip()
	elif _choices_open and event.is_action_pressed(&"ui_down"):
		_move_choice_focus(1)
	elif _choices_open and event.is_action_pressed(&"ui_up"):
		_move_choice_focus(-1)

func _advance_or_skip() -> void:
	if _type_tween != null and _type_tween.is_running():
		_type_tween.kill()
		_finish_line()
	elif not _choices_open:
		advanced.emit()
		advance_requested.emit()

func _choice_index_under_mouse() -> int:
	for i in _choice_buttons.size():
		var button := _choice_buttons[i]
		if button.visible and button.get_global_rect().has_point(button.get_global_mouse_position()):
			return i
	return -1

func _focused_choice_index() -> int:
	var owner := get_viewport().gui_get_focus_owner()
	for i in _choice_buttons.size():
		if _choice_buttons[i] == owner and _choice_buttons[i].visible:
			return i
	return -1

func _move_choice_focus(step : int) -> void:
	var visible_indices : Array[int] = []
	for i in _choice_buttons.size():
		if _choice_buttons[i].visible:
			visible_indices.append(i)
	if visible_indices.is_empty():
		return
	var current := visible_indices.find(_focused_choice_index())
	var next := wrapi(current + step, 0, visible_indices.size())
	_choice_buttons[visible_indices[next]].focus_button()