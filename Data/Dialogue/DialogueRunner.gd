class_name DialogueRunner
extends RefCounted
## Connects a DialogueSession to any DialoguePresenter and owns the flow:
## show line -> (choices) -> echo -> next line. Keep a reference to the runner for as
## long as the conversation is running.
##
##   var runner := DialogueRunner.new()
##   runner.start("depot_briefing", my_presenter)

signal finished

enum Mode { IDLE, SPEAKING, CHOOSING, ECHO }

var session : DialogueSession = DialogueSession.new()
var presenter : DialoguePresenter

var _mode : Mode = Mode.IDLE

func _init() -> void:
	session.notice.connect(_on_notice)

func start(conversation : String, target : DialoguePresenter, characters_path : String = "", dialogue_state : DialogueState = null) -> bool:
	stop()
	presenter = target
	_set_connected(true)
	if not session.begin(conversation, characters_path, dialogue_state):
		_set_connected(false)
		presenter = null
		return false
	_show_current()
	return true

## Abandon the conversation without calling presenter.close().
func stop() -> void:
	_set_connected(false)
	_mode = Mode.IDLE
	presenter = null

func is_running() -> bool:
	return _mode != Mode.IDLE

#region Flow
func _show_current() -> void:
	if session.is_finished():
		_finish()
		return
	_mode = Mode.SPEAKING
	presenter.present_line(session.get_current_line())

func _finish() -> void:
	var target := presenter
	stop()
	if target != null:
		target.close()
	finished.emit()

func _on_line_finished() -> void:
	if _mode == Mode.SPEAKING and session.has_choices():
		_mode = Mode.CHOOSING
		presenter.present_choices(session.get_choice_labels())

func _on_advance_requested() -> void:
	match _mode:
		Mode.SPEAKING:
			if session.has_choices():
				return
			if session.advance():
				_show_current()
			else:
				_finish()
		Mode.ECHO:
			_show_current()

func _on_choice_picked(index : int) -> void:
	if _mode != Mode.CHOOSING:
		return
	if not session.choose(index):
		presenter.present_choices(session.get_choice_labels())
		return
	if session.last_echo != null:
		_mode = Mode.ECHO
		presenter.present_line(session.last_echo)
	else:
		_show_current()

func _on_notice(text : String) -> void:
	if presenter != null:
		presenter.present_notice(text)
#endregion

func _set_connected(connected : bool) -> void:
	if presenter == null:
		return
	var pairs : Array[Array] = [
		[presenter.line_finished, _on_line_finished],
		[presenter.advance_requested, _on_advance_requested],
		[presenter.choice_picked, _on_choice_picked],
	]
	for pair in pairs:
		var source : Signal = pair[0]
		var target : Callable = pair[1]
		if connected and not source.is_connected(target):
			source.connect(target)
		elif not connected and source.is_connected(target):
			source.disconnect(target)
