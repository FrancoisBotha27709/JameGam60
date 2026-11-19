extends Control
class_name ShipInfoPanel

signal typing(value : bool)
signal typing_started
signal typing_stopped

@export var node_title : Label
@export var node_data : RichTextLabel

@export var padding : float = 8.0:
	set(value):
		padding = maxf(value, 0.0)
		_layout()

@export var title_height : float = 24.0:
	set(value):
		title_height = maxf(value, 0.0)
		_layout()

@export var title_gap : float = 4.0:
	set(value):
		title_gap = maxf(value, 0.0)
		_layout()

@export_group("Typewriter")
@export var chars_per_second : float = 90.0
@export var replace_chars_per_second : float = 700.0
## Retained for compatibility with existing scenes. The native reveal avoids rebuilding text per frame.
@export_range(0, 12) var scramble_window : int = 3
@export var scramble_glyphs : String = "█▓▒░▚▞◆◇○●□■△▲▽▼◈⌬⎔≡∑∆∇Ω¤§¶ϟᚠᚢᚦᚨᚱ"
@export var key_color : Color = Color("#aaaaaa"):
	set(value):
		key_color = value
		_key_hex = value.to_html(false)
		_text_dirty = true
@export var value_color : Color = Color("#ffffff"):
	set(value):
		value_color = value
		_value_hex = value.to_html(false)
		_text_dirty = true

var _key_hex : String = key_color.to_html(false)
var _value_hex : String = value_color.to_html(false)
var _title : String = ""
var _data : Dictionary = {}
var _body_bbcode : String = ""
var _body_character_count : int = 0
var _total_chars : int = 0
var _reveal : float = 0.0
var _tween : Tween
var _is_typing : bool = false
var _play_pending : bool = false
var _pending_replace : bool = false
var _pending_delay : float = 0.0
var _text_dirty : bool = true

func _ready() -> void:
	if is_instance_valid(node_data):
		node_data.bbcode_enabled = true
	_layout()
	if _text_dirty:
		_rebuild_text()
	if _play_pending:
		_play_pending = false
		_play(_pending_replace, _pending_delay)
	else:
		_render()

func _exit_tree() -> void:
	_stop_tween()

## animate: play the typewriter. replace: use the fast speed (ship swap).
## delay: seconds to wait before typing starts.
func setup(title: String, data: Dictionary, animate: bool = true,
		replace: bool = false, delay: float = 0.0) -> void:
	_title = title
	_data = data.duplicate(true)
	_text_dirty = true
	_rebuild_text()
	_layout()
	_stop_tween()
	_play_pending = false

	if not animate or _total_chars <= 0:
		_set_reveal(float(_total_chars))
		return

	_set_reveal(0.0)
	if is_inside_tree():
		_play(replace, delay)
	else:
		_play_pending = true
		_pending_replace = replace
		_pending_delay = delay

## Halts the typewriter where it is and reports typing(false).
func stop_typing() -> void:
	_play_pending = false
	_stop_tween()

func is_typing() -> bool:
	return _is_typing

func get_title() -> String:
	return _title

func set_title(value: String) -> void:
	setup(value, _data, false)

func get_data() -> Dictionary:
	return _data.duplicate(true)

func set_data(value: Dictionary) -> void:
	setup(_title, value, false)

func _set_typing(value: bool) -> void:
	if _is_typing == value:
		return
	_is_typing = value
	typing.emit(value)
	if value:
		typing_started.emit()
	else:
		typing_stopped.emit()

func _play(replace: bool, delay: float) -> void:
	_stop_tween()
	var characters_per_second := maxf(
		replace_chars_per_second if replace else chars_per_second,
		1.0
	)
	_tween = create_tween()
	if delay > 0.0:
		_tween.tween_interval(delay)
	_tween.tween_callback(_set_typing.bind(true))
	_tween.tween_method(
		_set_reveal,
		0.0,
		float(_total_chars),
		maxf(float(_total_chars) / characters_per_second, 0.001)
	)
	_tween.tween_callback(_set_typing.bind(false))

## Killing the tween skips its final callback, so the state is reset here.
func _stop_tween() -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = null
	_set_typing(false)

func _set_reveal(value: float) -> void:
	_reveal = value
	_render()

func _rebuild_text() -> void:
	var lines := PackedStringArray()
	var visible_character_count := 0
	for key in _data:
		var value: Variant = _data[key]
		var value_text: String = ("%.2f" % value) if value is float else str(value)
		var key_text := str(key)
		lines.append("[color=#%s]%s[/color]  [color=#%s]%s[/color]" % [
			_key_hex, key_text, _value_hex, value_text
		])
		visible_character_count += key_text.length() + 2 + value_text.length()
	_body_bbcode = "\n".join(lines)
	_body_character_count = visible_character_count + maxi(lines.size() - 1, 0)
	_text_dirty = true
	_rebuild_text_controls()

func _rebuild_text_controls() -> void:
	if is_instance_valid(node_title) and node_title.text != _title:
		node_title.text = _title
	if is_instance_valid(node_data):
		node_data.bbcode_enabled = true
		if node_data.text != _body_bbcode:
			node_data.text = _body_bbcode
		_body_character_count = node_data.get_total_character_count()
	_total_chars = _title.length() + _body_character_count
	_text_dirty = false

func _render() -> void:
	var reveal_count := clampi(int(floor(_reveal)), 0, _total_chars)
	var title_count := mini(reveal_count, _title.length())
	var body_count := maxi(reveal_count - _title.length(), 0)
	if is_instance_valid(node_title):
		node_title.visible_characters = title_count
	if is_instance_valid(node_data):
		node_data.visible_characters = mini(body_count, _body_character_count)

func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_layout()

func _layout() -> void:
	if not is_inside_tree():
		return
	var inner_width := maxf(size.x - padding * 2.0, 0.0)
	if is_instance_valid(node_title):
		node_title.position = Vector2(padding, padding)
		node_title.size = Vector2(inner_width, title_height)
	if is_instance_valid(node_data):
		var top := padding + title_height + title_gap
		node_data.position = Vector2(padding, top)
		node_data.size = Vector2(inner_width, maxf(size.y - padding - top, 0.0))
