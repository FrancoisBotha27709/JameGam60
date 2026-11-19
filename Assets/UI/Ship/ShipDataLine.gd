extends Line2D
class_name ShipDataLine

@export var straight_length: float = 50.0:
	set(value):
		straight_length = maxf(value, 0.0)
		if not _suspend_updates:
			_update_line()

@export_range(0.0, 89.9, 0.1) var turn_angle: float = 45.0:
	set(value):
		turn_angle = clampf(value, 0.0, 89.9)
		if not _suspend_updates:
			_update_line()

## -1 bends left, 1 bends right.
@export_range(-1, 1, 2) var horizontal_direction: int = 1:
	set(value):
		horizontal_direction = -1 if value < 0 else 1
		if not _suspend_updates:
			_update_line()

## -1 bends upward, 1 bends downward.
@export_range(-1, 1, 2) var vertical_direction: int = -1:
	set(value):
		vertical_direction = -1 if value < 0 else 1
		if not _suspend_updates:
			_update_line()

var start_point: Vector2 = Vector2.ZERO:
	set(value):
		start_point = value
		if not _suspend_updates:
			_update_line()

var target_point: Vector2 = Vector2.ZERO:
	set(value):
		target_point = value
		if not _suspend_updates:
			_update_line()

var line_data: Dictionary = {}:
	set(value):
		line_data = value.duplicate(true)

## 0 = nothing drawn, 1 = full line. Tween this to animate the line in.
var reveal: float = 1.0:
	set(value):
		reveal = clampf(value, 0.0, 1.0)
		_apply_reveal()

var _full_path := PackedVector2Array()
var _segment_lengths := PackedFloat32Array()
var _path_total_length: float = 0.0
var _reveal_tween: Tween
var _suspend_updates: bool = false


func setup(start: Vector2, target: Vector2, data: Dictionary = {},
		direction_x: int = 1, direction_y: int = -1) -> void:
	_suspend_updates = true
	start_point = start
	target_point = target
	line_data = data
	horizontal_direction = direction_x
	vertical_direction = direction_y
	_suspend_updates = false
	_update_line()


func update_endpoints(start: Vector2, target: Vector2) -> void:
	start_point = start
	target_point = target
	_update_line()


func set_data(data: Dictionary) -> void:
	line_data = data


func animate_in(duration: float = 0.35) -> void:
	if _reveal_tween != null and _reveal_tween.is_valid():
		_reveal_tween.kill()

	reveal = 0.0
	_reveal_tween = create_tween()
	_reveal_tween.tween_property(self, "reveal", 1.0, duration) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func _update_line() -> void:
	if not is_inside_tree():
		return

	_full_path = _build_path()
	_segment_lengths.clear()
	_path_total_length = 0.0

	for point_index in range(1, _full_path.size()):
		var segment_length := _full_path[point_index].distance_to(_full_path[point_index - 1])
		_segment_lengths.append(segment_length)
		_path_total_length += segment_length

	_apply_reveal()


func _apply_reveal() -> void:
	var revealed_points := PackedVector2Array()

	if _full_path.is_empty():
		points = revealed_points
		return

	if _full_path.size() < 2 or reveal >= 1.0:
		points = _full_path
		return

	var remaining := _path_total_length * reveal
	revealed_points.append(_full_path[0])

	for segment_index in _segment_lengths.size():
		var segment := _full_path[segment_index + 1] - _full_path[segment_index]
		var segment_length := _segment_lengths[segment_index]

		if remaining >= segment_length:
			revealed_points.append(_full_path[segment_index + 1])
			remaining -= segment_length
		else:
			if segment_length > 0.0:
				revealed_points.append(_full_path[segment_index] + segment / segment_length * remaining)
			break

	points = revealed_points


func _build_path() -> PackedVector2Array:
	var pts := PackedVector2Array([start_point])

	var difference := target_point - start_point
	var distance := difference.length()

	if distance <= 0.001:
		return pts

	var direction := float(horizontal_direction)
	var vertical := float(vertical_direction)

	# First segment always extends horizontally from the marker.
	var straight_distance := minf(straight_length, distance)
	var straight_end := start_point + Vector2(direction * straight_distance, 0.0)
	pts.append(straight_end)

	if straight_distance >= distance:
		return pts

	# The diagonal must move toward the endpoint's horizontal and
	# vertical directions, including for left-side callouts.
	var remaining := target_point - straight_end
	var diagonal_x := signf(remaining.x)
	var diagonal_y := signf(remaining.y)

	if diagonal_x == 0.0:
		diagonal_x = direction

	if diagonal_y == 0.0:
		diagonal_y = vertical

	var angle := deg_to_rad(turn_angle)
	var diagonal_length := minf(
		absf(remaining.x) / maxf(cos(angle), 0.001),
		absf(remaining.y) / maxf(sin(angle), 0.001)
	)

	if turn_angle <= 0.001:
		diagonal_length = absf(remaining.x)

	var diagonal_end := straight_end + Vector2(
		diagonal_x * cos(angle) * diagonal_length,
		diagonal_y * sin(angle) * diagonal_length
	)
	pts.append(diagonal_end)

	if not diagonal_end.is_equal_approx(target_point):
		pts.append(target_point)

	return pts