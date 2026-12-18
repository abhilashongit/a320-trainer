extends Control
## The guided procedure: a panel that teaches the flow and the checklists step by step, rings the control to use,
## and ticks a step off only when the aircraft itself says it is done. The words live in
## data/lesson/cold_to_after_start.json, so they can be changed without touching this file.

const DATA := "res://data/lesson/cold_to_after_start.json"
const SAVE := "user://lesson.cfg"
const FONTS := "res://data/menu/"
const PANEL := Color(0.059, 0.082, 0.106, 0.92)
const TEXT := Color("e8eef4")
const SOFT := Color("aebccb")
const ACCENT := Color("5cd6e8")
const ON_ACCENT := Color("06222a")
const AMBER := Color("f2b84b")
const DONE := Color("7fdc9a")
const LINE := Color(1, 1, 1, 0.14)
const WIDTH := 430.0

var main: Node3D
var steps: Array = []            # every step, flat, each with its chapter's name
var index := 0
var on_left := false
var folded := false
var _latched := {}               # target number -> true, for tests that only last while held
var _row := 0                    # the checklist row waiting for its answer
var _missed := false             # the last answer was tried before the aircraft agreed
var _complete := false
var _state := ""                 # what was last drawn of the ticks, so the panel is rebuilt only on change
var _panel := PanelContainer.new()
var _scroll := ScrollContainer.new()
var _body := VBoxContainer.new()
var _head := Label.new()
var _count := Label.new()
var _bar := ProgressBar.new()
var _back: Button
var _show: Button
var _next: Button
var _fold: Button
var _marks := Control.new()      # the rings over the cockpit
var _regular: Font
var _medium: Font
var _bold: Font
var _time := 0.0


## Everything the lesson has to hear from the systems.
static func variables() -> Array[String]:
	var out: Array[String] = []
	for chapter: Dictionary in _read().get("chapters", []):
		for step: Dictionary in chapter["steps"]:
			for t: Dictionary in step.get("do", []):
				for c: Array in t["ok"]:
					if not out.has(str(c[0])):
						out.append(str(c[0]))
			for r: Dictionary in step.get("checklist", {}).get("rows", []):
				for c: Array in r.get("ok", []):
					if not out.has(str(c[0])):
						out.append(str(c[0]))
	return out


static func _read() -> Dictionary:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(DATA))
	return data if data is Dictionary else {}


func setup(owner_scene: Node3D) -> void:
	main = owner_scene
	for chapter: Dictionary in _read().get("chapters", []):
		for i in (chapter["steps"] as Array).size():
			var step: Dictionary = chapter["steps"][i]
			step["chapter"] = chapter["title"]
			steps.append(step)
	_regular = _font("400")
	_medium = _font("600")
	_bold = _font("700")
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_marks.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_marks.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_marks.draw.connect(_draw_marks)
	add_child(_marks)
	_build()
	resized.connect(_place)
	var saved := ConfigFile.new()
	if saved.load(SAVE) == OK:
		index = clampi(int(saved.get_value("lesson", "step", 0)), 0, maxi(steps.size() - 1, 0))
		on_left = bool(saved.get_value("lesson", "left", false))
	visible = false


func start(from_beginning := false) -> void:
	if steps.is_empty():
		main.toast("The lesson file could not be read")
		return
	visible = true
	folded = false
	go_to(0 if from_beginning else index)


func stop() -> void:
	visible = false


## True when the pointer is on the panel, so that the cockpit behind it leaves the mouse alone.
func covers(at: Vector2) -> bool:
	return visible and _panel.get_global_rect().has_point(at)


func toggle_fold() -> void:
	folded = not folded
	_fold.text = "Show" if folded else "Hide"
	_scroll.visible = not folded
	_back.get_parent().visible = not folded
	_place()


func go_to(step: int) -> void:
	index = clampi(step, 0, steps.size() - 1)
	_latched.clear()
	_row = 0
	_missed = false
	_complete = false
	var saved := ConfigFile.new()
	saved.set_value("lesson", "step", index)
	saved.set_value("lesson", "left", on_left)
	saved.save(SAVE)
	_fill_body()
	_scroll.scroll_vertical = 0
	_place()


func current() -> Dictionary:
	return steps[index]


# ---------------------------------------------------------------- is it done?

func met(conditions: Array) -> bool:
	for c: Array in conditions:
		if absf(main.bridge.value(str(c[0])) - float(c[2])) > 0.5:
			return false
	return true


func target_done(i: int) -> bool:
	var t: Dictionary = current()["do"][i]
	if _latched.has(i):
		return true
	var now: bool = main.bridge.connected and met(t["ok"])
	if now and current().get("latch", false):
		_latched[i] = true
	return now


func _ticks() -> String:
	var out := ""
	for i in (current().get("do", []) as Array).size():
		out += "1" if target_done(i) else "0"
	return out


func _finished() -> bool:
	if current().has("checklist"):
		return _complete
	return not _ticks().contains("0")


func _process(delta: float) -> void:
	if not visible or steps.is_empty():
		return
	_time += delta
	var state := _ticks()
	if state != _state:
		_fill_body()
	_marks.queue_redraw()


# ---------------------------------------------------------------- the rings

func _pending() -> Array:
	var out := []
	var list: Array = current().get("do", [])
	for i in list.size():
		if not target_done(i):
			out.append(list[i])
	return out


func _draw_marks() -> void:
	if folded or not main.cockpit.ok or main.menu_open():
		return
	var camera: Camera3D = main.camera
	var room := get_viewport_rect().size
	var first := true
	for t: Dictionary in _pending():
		var at: Vector3 = main.cockpit.world_position(t["node"])
		if at == Vector3.ZERO:
			continue
		var behind := camera.is_position_behind(at)
		var point := camera.unproject_position(at)
		var inside := not behind and Rect2(Vector2.ZERO, room).grow(-24).has_point(point)
		var colour := ACCENT if first else Color(ACCENT, 0.45)
		if inside:
			if not covers(point):
				var pulse := 0.5 + 0.5 * sin(_time * 4.0)
				var radius := 22.0 + (4.0 * pulse if first else 0.0)
				_marks.draw_arc(point, radius + 1.5, 0, TAU, 48, Color(0, 0, 0, 0.55), 5.0, true)
				_marks.draw_arc(point, radius, 0, TAU, 48, colour, 2.5, true)
				if first:
					_tag(point + Vector2(0, radius + 8), t["label"], room)
		elif first:
			# off screen: an arrow at the edge, pointing the way to look
			var centre := room / 2.0
			var toward := point - centre
			if behind:
				toward = -toward
			if toward.length() < 1.0:
				toward = Vector2.DOWN
			toward = toward.normalized()
			var reach := minf((centre.x - 60.0) / maxf(absf(toward.x), 0.001),
					(centre.y - 60.0) / maxf(absf(toward.y), 0.001))
			var tip := centre + toward * reach
			var side := toward.orthogonal() * 11.0
			_marks.draw_colored_polygon(PackedVector2Array([tip, tip - toward * 24.0 + side,
					tip - toward * 24.0 - side]), ACCENT)
			_tag(tip - toward * 52.0, t["label"], room)
		first = false


func _tag(at: Vector2, text: String, room: Vector2) -> void:
	var size := _medium.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14)
	var box := Rect2(at - Vector2(size.x / 2.0 + 10, 0), Vector2(size.x + 20, 26))
	box.position = box.position.clamp(Vector2(6, 6), room - box.size - Vector2(6, 6))
	_marks.draw_style_box(_box(PANEL, ACCENT, 8, 0), box)
	_marks.draw_string(_medium, box.position + Vector2(10, 18), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, TEXT)


# ---------------------------------------------------------------- the panel

func _build() -> void:
	_panel.add_theme_stylebox_override("panel", _box(PANEL, LINE, 16, 18))
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	_panel.add_child(column)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 6)
	column.add_child(top)
	_style_label(_head, _medium, 13, ACCENT)
	_head.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_head.clip_text = true
	top.add_child(_head)
	_style_label(_count, _regular, 12, SOFT)
	top.add_child(_count)
	var side := _button("Side", 12, 28)
	side.tooltip_text = "Move the lesson to the other side"
	side.pressed.connect(func() -> void:
		on_left = not on_left
		_place())
	top.add_child(side)
	_fold = _button("Hide", 12, 28)
	_fold.pressed.connect(toggle_fold)
	top.add_child(_fold)
	var close := _button("Exit", 12, 28)
	close.pressed.connect(stop)
	top.add_child(close)
	_bar.show_percentage = false
	_bar.custom_minimum_size = Vector2(0, 4)
	_bar.add_theme_stylebox_override("background", _box(LINE, Color.TRANSPARENT, 2, 0))
	_bar.add_theme_stylebox_override("fill", _box(ACCENT, Color.TRANSPARENT, 2, 0))
	column.add_child(_bar)
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(_scroll)
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", 12)
	_scroll.add_child(_body)
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 8)
	column.add_child(foot)
	_back = _button("Back", 14, 40)
	_back.pressed.connect(func() -> void: go_to(index - 1))
	foot.add_child(_back)
	_show = _button("Show me", 14, 40)
	_show.pressed.connect(func() -> void:
		main.set_view(KEY_0 + int(current().get("view", 1)), true))
	foot.add_child(_show)
	_next = _button("Next", 14, 40)
	_next.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_next.pressed.connect(_advance)
	foot.add_child(_next)


func _advance() -> void:
	if index >= steps.size() - 1:
		go_to(0)
		stop()
	else:
		go_to(index + 1)


func _place() -> void:
	var room := size
	var wide := minf(WIDTH, room.x * 0.42)
	var high := 66.0 if folded else room.y - 68.0
	_panel.custom_minimum_size = Vector2(wide, 0)
	_panel.size = Vector2(wide, high)
	_panel.position = Vector2(12.0 if on_left else room.x - wide - 12.0, 56.0)


func _fill_body() -> void:
	var step := current()
	_state = _ticks()
	_head.text = str(step["chapter"]).to_upper()
	_count.text = "%d of %d" % [index + 1, steps.size()]
	_bar.max_value = steps.size()
	_bar.value = index + 1
	var kept := _scroll.scroll_vertical
	for child in _body.get_children():
		_body.remove_child(child)
		child.queue_free()
	_say(str(step["title"]), _bold, 22, TEXT)
	_say(str(step["say"]), _regular, 16, TEXT)
	if step.has("lines"):
		_lines(step["lines"])
	if step.has("do"):
		_targets(step["do"])
	if step.has("checklist"):
		_checklist(step["checklist"])
	if step.has("why"):
		_block("Why we do it", str(step["why"]), ACCENT)
	if step.has("tip"):
		_block("Between the lines", str(step["tip"]), AMBER)
	if step.has("flag"):
		_say("Note: " + str(step["flag"]), _regular, 12, SOFT)
	if index == 0:
		var fresh := _button("Start from cold and dark", 13, 34)
		fresh.pressed.connect(func() -> void:
			main.cold_and_dark())
		_body.add_child(fresh)
	_back.disabled = index == 0
	_show.visible = step.has("view")
	var ready_now := _finished()
	var waiting := not ready_now and (step.has("do") or step.has("checklist"))
	_next.text = "Finish" if index == steps.size() - 1 else ("Skip for now" if waiting else "Next")
	_style(_next, not waiting)
	_scroll.set_deferred("scroll_vertical", kept)


func _say(text: String, font: Font, points: int, colour: Color, into: Control = null) -> Label:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_label(l, font, points, colour)
	l.add_theme_constant_override("line_spacing", 3)
	(into if into != null else _body).add_child(l)
	return l


func _card(edge: Color) -> VBoxContainer:
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", _box(Color(1, 1, 1, 0.05), edge, 10, 12))
	_body.add_child(card)
	var inside := VBoxContainer.new()
	inside.add_theme_constant_override("separation", 6)
	card.add_child(inside)
	return inside


## Procedure lines, set out as they are printed: the item, a row of dots, what to do with it.
func _lines(lines: Array) -> void:
	var inside := _card(LINE)
	var dots := RegEx.create_from_string("^(.*?) \\.{2,} (.*)$")
	for line: String in lines:
		var parts := dots.search(line)
		if parts == null:
			_say(line, _medium, 13, TEXT, inside)
			continue
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		inside.add_child(row)
		var left := Label.new()
		left.text = parts.get_string(1)
		_style_label(left, _medium, 13, TEXT)
		row.add_child(left)
		var leader := Label.new()
		leader.text = ".".repeat(120)
		leader.clip_text = true
		leader.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_style_label(leader, _regular, 13, Color(1, 1, 1, 0.25))
		row.add_child(leader)
		var right := Label.new()
		right.text = parts.get_string(2)
		_style_label(right, _bold, 13, ACCENT)
		row.add_child(right)


func _block(title: String, text: String, colour: Color) -> void:
	var inside := _card(Color(colour, 0.35))
	_say(title, _bold, 12, colour, inside)
	_say(text, _regular, 14, TEXT, inside)


func _targets(list: Array) -> void:
	for i in list.size():
		var done := _state[i] == "1"
		_say(("✓  " if done else "○  ") + str(list[i]["label"]), _medium, 15, DONE if done else TEXT)


func _checklist(data: Dictionary) -> void:
	var inside := _card(Color(ACCENT, 0.35))
	_say(str(data["name"]), _bold, 13, ACCENT, inside)
	var rows: Array = data["rows"]
	for i in rows.size():
		var row: Dictionary = rows[i]
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", 8)
		inside.add_child(line)
		var challenge := Label.new()
		challenge.text = row["c"]
		challenge.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		challenge.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_style_label(challenge, _medium, 13, TEXT if i <= _row else SOFT)
		line.add_child(challenge)
		if i < _row or _complete:
			var answer := Label.new()
			answer.text = str(row["r"]) + "  ✓"
			_style_label(answer, _bold, 13, DONE)
			line.add_child(answer)
		elif i == _row:
			var b := _button(str(row["r"]), 13, 30)
			_style(b, true)
			b.pressed.connect(_answer)
			line.add_child(b)
			_say(str(row["n"]), _regular, 13, SOFT, inside)
			if _missed:
				_say("Not yet. The aircraft doesn't agree, so look again, fix it, then answer.", _medium, 13, AMBER, inside)
	if _complete:
		_say("\"%s\"" % data["end"], _bold, 14, DONE, inside)


func _answer() -> void:
	var rows: Array = current()["checklist"]["rows"]
	var row: Dictionary = rows[_row]
	if row.has("ok") and not (main.bridge.connected and met(row["ok"])):
		_missed = true
	else:
		_missed = false
		_row += 1
		_complete = _row >= rows.size()
	_fill_body.call_deferred()


# ---------------------------------------------------------------- looks

func _font(weight: String) -> Font:
	var faces: Array[FontFile] = []
	for subset in ["latin", "latin-ext"]:
		var f := FontFile.new()
		f.load_dynamic_font(ProjectSettings.globalize_path(FONTS + "inter-%s-%s-normal.ttf" % [subset, weight]))
		faces.append(f)
	var fallbacks: Array[Font] = [faces[1]]
	# the ticks and rings are not in Inter
	fallbacks.append(ThemeDB.fallback_font)
	faces[0].fallbacks = fallbacks
	return faces[0]


func _style_label(l: Label, font: Font, points: int, colour: Color) -> void:
	l.add_theme_font_override("font", font)
	l.add_theme_font_size_override("font_size", points)
	l.add_theme_color_override("font_color", colour)


func _box(fill: Color, edge: Color, radius: int, pad: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = fill
	s.border_color = edge
	s.set_border_width_all(1 if edge.a > 0.0 else 0)
	s.set_corner_radius_all(radius)
	s.set_content_margin_all(pad)
	return s


func _button(text: String, points: int, high: int) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, high)
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_font_override("font", _medium)
	b.add_theme_font_size_override("font_size", points)
	_style(b, false)
	return b


func _style(b: Button, strong: bool) -> void:
	var fill := ACCENT if strong else Color(1, 1, 1, 0.07)
	var edge := ACCENT if strong else LINE
	for state in ["normal", "hover", "pressed", "disabled"]:
		var box := _box(fill.lightened(0.15) if state == "hover" else fill, edge, 9, 0)
		box.content_margin_left = 12
		box.content_margin_right = 12
		if state == "disabled":
			box.bg_color = Color(1, 1, 1, 0.02)
		b.add_theme_stylebox_override(state, box)
	for role in ["font_color", "font_hover_color", "font_pressed_color"]:
		b.add_theme_color_override(role, ON_ACCENT if strong else TEXT)
	b.add_theme_color_override("font_disabled_color", Color(SOFT, 0.4))
