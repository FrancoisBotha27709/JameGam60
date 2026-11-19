extends PanelContainer
class_name RunReport

const TAB_SCENE := preload("res://Assets/Nodes/Menu/hangar_tab_container.tscn")
const PAGES : Array[String] = ["SCORE", "FLIGHT", "DANGER"]
const PAGE_KEYS := {&"ui_page_up": -1, &"ui_page_down": 1}
const BIG_FONT := 30
const ROW_FONT := 18
const NOTE_FONT := 13
const TAG_FONT := 16

@export var min_size : Vector2 = Vector2(780.0, 480.0)
@export var row_stagger : float = 0.045
@export var count_time : float = 0.6
@export var good_color : Color = Color(0.0, 0.917, 0.592)
@export var bad_color : Color = Color(1.0, 0.35, 0.4)
@export var bonus_color : Color = Color(1.0, 0.8, 0.3)

var accent : Color = MenuStyle.ACCENT
var text_color : Color = MenuStyle.TEXT
var dim_color : Color = MenuStyle.TEXT_DIM
var _report : Dictionary = {}
var _headline : Label
var _tabs : HangarTabContainer
var _boxes : Array[VBoxContainer] = []
var _tween : Tween


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	custom_minimum_size = min_size
	add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	hide()

	var plate := HangarPlate.new()
	plate.slide_reserve = 0.0
	plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(plate)

	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 44)
	for side in ["top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 22)
	add_child(margin)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	margin.add_child(column)

	var sub := Label.new()
	sub.text = "// FLIGHT RECORDER"
	sub.add_theme_font_size_override("font_size", TAG_FONT)
	sub.add_theme_color_override("font_color", accent)
	column.add_child(sub)

	_headline = Label.new()
	_headline.add_theme_font_size_override("font_size", 40)
	_headline.add_theme_color_override("font_color", text_color)
	_headline.add_theme_color_override("font_shadow_color", Color(accent, 0.5))
	_headline.add_theme_constant_override("shadow_offset_x", 0)
	_headline.add_theme_constant_override("shadow_offset_y", 0)
	_headline.add_theme_constant_override("shadow_outline_size", 10)
	column.add_child(_headline)

	_tabs = TAB_SCENE.instantiate()
	_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_tabs.custom_minimum_size.y = 260.0
	for page_name in PAGES:
		var page := ScrollContainer.new()
		page.name = page_name
		page.set_anchors_preset(Control.PRESET_FULL_RECT)
		page.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		var box := VBoxContainer.new()
		box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		box.add_theme_constant_override("separation", 6)
		page.add_child(box)
		_tabs.page_container.add_child(page)
		_boxes.append(box)
	_tabs.tab_changed.connect(_show_page)
	column.add_child(_tabs)

	var hint := Label.new()
	hint.text = "PAGE UP / PAGE DOWN  SWITCH PAGE"
	hint.add_theme_font_size_override("font_size", NOTE_FONT + 1)
	hint.add_theme_color_override("font_color", Color(dim_color, 0.7))
	column.add_child(hint)


func _unhandled_input(event : InputEvent) -> void:
	if not is_visible_in_tree():
		return
	for action in PAGE_KEYS:
		if event.is_action_pressed(action):
			_tabs.step_tab(PAGE_KEYS[action])
			get_viewport().set_input_as_handled()
			return


func show_report(report : Dictionary) -> void:
	_report = report
	_headline.text = "RUN %02d REPORT" % int(report.get("run_number", 1))
	show()
	_tabs.select_tab(0, false)
	_show_page(_tabs.current_tab)


func close() -> void:
	if _tween:
		_tween.kill()
	hide()


#region Pages

func _show_page(index : int) -> void:
	var box := _boxes[index]
	for child in box.get_children():
		child.queue_free()

	var specs : Array[Dictionary]
	match index:
		0: specs = _score_rows()
		1: specs = _flight_rows()
		_: specs = _danger_rows()
	specs.push_front(_gap())

	var nodes : Array[Control] = []
	for spec in specs:
		var node := _make_row(spec)
		box.add_child(node)
		nodes.append(node)
	_animate(nodes)


func _score_rows() -> Array[Dictionary]:
	var r := _report
	var quota : int = r.get("quota", 0)
	var progress : float = r.get("quota_progress", 0.0)
	var peak : float = r.get("danger", {}).get("peak_multiplier", 1.0)
	var met : bool = r.get("quota_met", false)
	var rows : Array[Dictionary] = []

	rows.append(_r("RUN SCORE", r.get("score", 0.0), "%d", accent, "", true))
	rows.append(_r("Base points", r.get("base_points", 0.0)))
	rows.append(_r("Danger bonus", r.get("bonus_points", 0.0), "+%d",
		bonus_color if r.get("bonus_points", 0.0) > 0.0 else dim_color, "peak ×%.2f" % peak))
	rows.append(_gap())

	rows.append(_h("QUOTA"))
	if met:
		rows.append(_r("Target", quota, "%d", good_color, "MET"))
		rows.append(_r("Surplus carried over", progress))
	else:
		rows.append(_r("Progress", "%d / %d" % [roundi(progress), quota]))
		rows.append(_r("Short by", maxf(quota - progress, 0.0), "%d", bad_color))
	rows.append({kind = "bar", value = clampf(progress / maxf(quota, 1.0), 0.0, 1.0), color = good_color if met else accent})
	rows.append(_gap())

	rows.append(_h("CARGO DELIVERED"))
	var tags : Array = r.get("tags", [])
	if tags.is_empty():
		rows.append(_r("Nothing delivered", "—", "", dim_color))
	for t in tags:
		rows.append(_r("%s  ×%d" % [t.name, t.count], t.points, "%d", text_color,
			"×%.1f value" % t.mult))

	rows.append(_gap())
	rows.append(_h("SORTIE TOTAL"))
	rows.append(_r("Sortie score", r.get("sortie_score", 0.0), "%d", accent))
	rows.append(_r("Credits earned", r.get("sortie_credits", 0), "+%d", bonus_color))
	if r.get("sortie_new_record", false):
		rows.append(_r("NEW BEST SORTIE", r.get("sortie_score", 0.0), "%d", good_color, "RECORD", true))
	else:
		rows.append(_r("Best sortie", r.get("best_sortie_score", 0.0), "%d", dim_color))
	return rows


func _flight_rows() -> Array[Dictionary]:
	var f : Dictionary = _report.get("flight", {})
	var t : float = f.get("time", 0.0)
	var crashes : int = int(f.get("crashes", 0))
	var rows : Array[Dictionary] = []
	rows.append(_h("SORTIE"))
	rows.append(_r("Time", "%d:%02d" % [int(t) / 60, int(t) % 60]))
	rows.append(_r("Distance", f.get("distance", 0.0)))
	rows.append(_r("Debris collected", f.get("debris_collected", 0)))
	rows.append(_r("Debris delivered", f.get("debris_delivered", 0)))
	rows.append(_r("Peak load", f.get("peak_load", 0.0), "%.1f"))
	rows.append(_gap())
	rows.append(_h("SHIP"))
	rows.append(_r("Top speed", f.get("top_speed", 0.0)))
	rows.append(_r("Average speed", f.get("avg_speed", 0.0)))
	rows.append(_r("Boost time", f.get("boost_time", 0.0), "%.1fs"))
	rows.append(_r("Fuel burned", f.get("fuel_burned", 0.0)))
	rows.append(_r("Peak heat", f.get("peak_heat_pct", 0.0), "%d%%"))
	rows.append(_r("Crashes", crashes, "%d", bad_color if crashes > 0 else good_color))
	return rows


func _danger_rows() -> Array[Dictionary]:
	var d : Dictionary = _report.get("danger", {})
	var closest : float = d.get("closest_gap", INF)
	var rows : Array[Dictionary] = []
	rows.append(_r("DANGER RATING", _rating(), "", bonus_color, "", true))
	rows.append(_r("Peak multiplier", d.get("peak_multiplier", 1.0), "×%.2f", bonus_color))
	rows.append(_r("Bonus points earned", _report.get("sortie_bonus_points", 0.0), "+%d", bonus_color))
	rows.append(_r("Time at ×2 or higher", d.get("time_above_2", 0.0), "%.1fs"))
	rows.append(_gap())
	rows.append(_h("CLOSE CALLS"))
	rows.append(_r("Near misses", d.get("near_misses", 0)))
	rows.append(_r("Boosted near misses", d.get("boost_grazes", 0)))
	rows.append(_r("Squeezes", d.get("squeezes", 0)))
	rows.append(_r("Time threading rocks", d.get("squeeze_time", 0.0), "%.1fs"))
	rows.append(_r("Closest call", "—" if is_inf(closest) else "%d px" % roundi(closest)))
	rows.append(_r("Best single graze", d.get("best_gain", 0.0), "+%.2f"))
	rows.append(_gap())
	rows.append(_h("PENALTIES"))
	rows.append(_r("Multiplier lost to crashes", d.get("multiplier_lost", 0.0), "−%.2f",
		bad_color if d.get("multiplier_lost", 0.0) > 0.0 else dim_color))
	return rows


func _rating() -> String:
	var bonus : float = _report.get("sortie_bonus_points", 0.0)
	if bonus <= 0.0:
		return "—"
	var ratio : float = bonus / maxf(_report.get("sortie_base_points", 0.0), 1.0)
	if ratio >= 1.0: return "S"
	if ratio >= 0.5: return "A"
	if ratio >= 0.2: return "B"
	return "C"

#endregion

#region Row building

func _h(text : String) -> Dictionary:
	return {kind = "header", label = text}


func _gap() -> Dictionary:
	return {kind = "gap"}


func _r(label : String, value : Variant, fmt : String = "%d", color : Color = MenuStyle.TEXT,
		note : String = "", big : bool = false) -> Dictionary:
	return {kind = "row", label = label, value = value, fmt = fmt, color = color, note = note, big = big}


func _format(spec : Dictionary, t : float) -> String:
	if spec.value is String:
		return spec.value
	var v : float = float(spec.value) * t
	return spec.fmt % (roundi(v) if "%d" in spec.fmt else v)


func _make_row(spec : Dictionary) -> Control:
	if spec.kind == "gap":
		var gap := Control.new()
		gap.custom_minimum_size.y = 8.0
		return gap

	if spec.kind == "bar":
		var bar := HangarProgressBar.new()
		bar.accent_color = spec.color
		bar.slide_reserve = 0.0
		bar.custom_minimum_size = Vector2(0.0, 28.0)
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bar.set_meta("bar_target", spec.value)
		return bar

	if spec.kind == "header":
		var header := HBoxContainer.new()
		header.add_theme_constant_override("separation", 12)
		var tag := Label.new()
		tag.text = "// " + spec.label
		tag.add_theme_font_size_override("font_size", TAG_FONT)
		tag.add_theme_color_override("font_color", accent)
		header.add_child(tag)
		var line := ColorRect.new()
		line.color = Color(accent, 0.25)
		line.custom_minimum_size.y = 1.0
		line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		header.add_child(line)
		return header

	var size : int = BIG_FONT if spec.big else ROW_FONT
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)

	var name_label := Label.new()
	name_label.text = spec.label
	name_label.uppercase = spec.big
	name_label.add_theme_font_size_override("font_size", size)
	name_label.add_theme_color_override("font_color", text_color)
	row.add_child(name_label)

	var note_label := Label.new()
	note_label.text = spec.note
	note_label.add_theme_font_size_override("font_size", NOTE_FONT)
	note_label.add_theme_color_override("font_color", dim_color)
	note_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	note_label.size_flags_vertical = Control.SIZE_SHRINK_END
	row.add_child(note_label)

	var value_label := Label.new()
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value_label.custom_minimum_size.x = 140.0
	value_label.add_theme_font_size_override("font_size", size)
	value_label.add_theme_color_override("font_color", spec.color)
	if spec.big:
		value_label.add_theme_color_override("font_shadow_color", Color(spec.color, 0.45))
		value_label.add_theme_constant_override("shadow_offset_x", 0)
		value_label.add_theme_constant_override("shadow_offset_y", 0)
		value_label.add_theme_constant_override("shadow_outline_size", 8)
	value_label.text = _format(spec, 0.0)
	value_label.set_meta("spec", spec)
	row.add_child(value_label)
	row.set_meta("value_label", value_label)
	return row

#endregion

func _animate(nodes : Array[Control]) -> void:
	if _tween:
		_tween.kill()
	var calm := Settings.photosensitive()
	_tween = create_tween().set_parallel(true)
	for i in nodes.size():
		var node := nodes[i]
		var delay := 0.0 if calm else i * row_stagger
		node.modulate.a = 0.0
		_tween.tween_property(node, "modulate:a", 1.0, 0.12 if not calm else 0.01).set_delay(delay)
		if node.has_meta("bar_target"):
			var target : float = node.get_meta("bar_target")
			if calm:
				(node as HangarProgressBar).value = target
			else:
				_tween.tween_property(node, "value", target, count_time * 1.5) \
					.set_delay(delay).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		if node.has_meta("value_label"):
			var label : Label = node.get_meta("value_label")
			var spec : Dictionary = label.get_meta("spec")
			if spec.value is String or calm:
				label.text = _format(spec, 1.0)
			else:
				_tween.tween_method(func(t : float) -> void:
					label.text = _format(spec, t), 0.0, 1.0, count_time) \
					.set_delay(delay).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)