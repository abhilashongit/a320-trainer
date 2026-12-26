extends CanvasLayer
## The main menu: glass cards over a blurred apron, and a small panel for each group of settings. It is shown at
## start-up and comes back with Esc. It is laid out on a fixed 16:9 sheet that is scaled to fit the window.
## While it is open the trainer takes no keys or clicks. Choices are kept in user://menu.cfg.

const FOLDER := "res://data/menu/"
const SIZE := Vector2(1600, 900)
const CONFIG := "user://menu.cfg"

const INK := Color("0f151b")
const TEXT := Color("e8eef4")
const SOFT := Color("c3ceda")
const ACCENT := Color("5cd6e8")
const ON_ACCENT := Color("06222a")
const NEW := Color("f2b84b")
const LINE := Color(1, 1, 1, 0.16)

const TABS := [["home", "Home"], ["flight", "Flight setup"], ["practice", "Practice"], ["graphics", "Graphics"],
		["controls", "Controls"], ["sound", "Sound"], ["help", "Help and about"]]
const WIDTHS := {"flight": 1240, "practice": 920, "graphics": 920, "controls": 1180, "sound": 860, "help": 720}
# [label, index in World.WEATHER / World.TIMES / World.QUALITY]
const WEATHERS := [["Clear", 0], ["Scattered", 1], ["Broken", 2], ["Overcast", 3], ["Light rain", 4], ["Rain", 5],
		["Heavy rain", 6]]
const TIMES := [["Day", 3], ["Golden hour", 0], ["Dusk", 1], ["Night", 2]]
const QUALITIES := [["Low", 2], ["Medium", 1], ["High", 0]]
const ALIGNS := [["Realistic", 0], ["Fast", 2], ["Instant", 1]]
const OFF_ON := [["Off", false], ["On", true]]
# [setting, label, audio bus]
const VOLUMES := [["volume", "Overall", "Master"], ["volume_cockpit", "Flight deck", "Cockpit"],
		["volume_outside", "Apron ambience", "Outside"]]

const CARD := """
shader_type canvas_item;
render_mode blend_mix;
uniform sampler2D picture : source_color, filter_linear;
uniform sampler2D soft : source_color, filter_linear;
uniform vec2 size;
uniform float caption = 84.0;
uniform float zoom = 0.0;
uniform float lit = 0.0;

float inside(vec2 p, vec2 box, float r) {
	vec2 q = abs(p - box * 0.5) - (box * 0.5 - vec2(r));
	return length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - r;
}

void fragment() {
	vec2 p = UV * size;
	vec2 tex = vec2(textureSize(picture, 0));
	float cover = max(size.x / tex.x, size.y / tex.y);
	vec2 uv = (p - size * 0.5) / (tex * cover);
	uv = uv / (1.0 + 0.12 * zoom) + vec2(0.5) + vec2(0.02, 0.015) * zoom;
	bool low = p.y > size.y - caption;
	vec3 c = low ? texture(soft, uv).rgb : texture(picture, uv).rgb;
	float grey = dot(c, vec3(0.299, 0.587, 0.114));
	c = mix(vec3(grey), c, 1.0 + 0.08 * lit) * (1.0 + 0.18 * lit);
	if (low) {
		c = mix(c, vec3(0.063, 0.094, 0.133), 0.56);
		if (p.y < size.y - caption + 1.2) c = mix(c, vec3(1.0), 0.18);
	}
	float d = inside(p, size, 14.0);
	if (d > -1.2) c = mix(c, vec3(1.0), 0.16);
	if (d > -2.4) c = mix(c, vec3(1.0), lit);
	COLOR = vec4(c, clamp(0.5 - d, 0.0, 1.0));
}
"""

const GLASS := """
shader_type canvas_item;
uniform sampler2D soft : source_color, filter_linear;
uniform vec2 size;
uniform float radius = 16.0;

void fragment() {
	vec2 screen = 1.0 / SCREEN_PIXEL_SIZE;
	vec2 tex = vec2(textureSize(soft, 0));
	float cover = max(screen.x / tex.x, screen.y / tex.y);
	vec2 uv = (SCREEN_UV * screen - screen * 0.5) / (tex * cover) + vec2(0.5);
	vec2 p = UV * size;
	vec2 q = abs(p - size * 0.5) - (size * 0.5 - vec2(radius));
	float d = length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - radius;
	vec3 c = mix(texture(soft, uv).rgb, vec3(0.063, 0.094, 0.133), 0.52);
	if (d > -1.2) c = mix(c, vec3(1.0), 0.16);
	COLOR = vec4(c, clamp(0.5 - d, 0.0, 1.0));
}
"""

var main: Node3D
## True once the flight deck has been entered: Esc then goes back to it.
var entered := false
var tab := "home"
var waiting := 0    # the action waiting for its new key, or KEY_NONE

var _config := ConfigFile.new()
var _volume := {"volume": 100.0, "volume_cockpit": 100.0, "volume_outside": 100.0}
var _upscaling := true
var _sharp := true
var _guided := false          # the session picked on the Practice page
var _seat := KEY_1
var _seated := KEY_1       # the seat last taken
var _regular: Font
var _medium: Font
var _bold: Font
var _textures := {}
var _cover := Control.new()     # the whole window
var _sheet := Control.new()     # the 16:9 sheet on it
var _body := Control.new()      # what changes with the tab
var _tabs := {}
var _summary: Label
var _note: Label
var _glass := Shader.new()
var _card := Shader.new()
var _still := false


func setup(owner_scene: Node3D) -> void:
	main = owner_scene
	layer = 10
	_glass.code = GLASS
	_card.code = CARD
	_regular = _font("400")
	_medium = _font("600")
	_bold = _font("700")
	if DisplayServer.has_method("accessibility_should_reduce_animation"):
		_still = DisplayServer.call("accessibility_should_reduce_animation") == 1
	for n in ["bg_back", "bg_glass", "deck", "setup", "practice", "graphics", "controls", "deck_blur", "setup_blur",
			"practice_blur", "graphics_blur", "controls_blur"]:
		_textures[n] = _texture(n + ".jpg")

	_cover.set_anchors_preset(Control.PRESET_FULL_RECT)
	_cover.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_cover)
	var ground := ColorRect.new()
	ground.color = INK
	ground.set_anchors_preset(Control.PRESET_FULL_RECT)
	_cover.add_child(ground)
	var back := TextureRect.new()
	back.texture = _textures["bg_back"]
	back.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	back.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	back.set_anchors_preset(Control.PRESET_FULL_RECT)
	_cover.add_child(back)
	for c: Control in [ground, back]:
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sheet.size = SIZE
	_sheet.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cover.add_child(_sheet)
	_build_header()
	_body.size = SIZE
	_body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sheet.add_child(_body)
	_cover.resized.connect(_fit)
	_fit()
	_load()
	visible = false


func _fit() -> void:
	var room := _cover.size
	var s := minf(room.x / SIZE.x, room.y / SIZE.y)
	_sheet.scale = Vector2(s, s)
	_sheet.position = ((room - SIZE * s) / 2.0).round()


func open() -> void:
	visible = true
	if entered:
		_guided = main.lesson.visible
	waiting = KEY_NONE
	_seat = _seated
	show_tab("home")


func enter() -> void:
	visible = false
	waiting = KEY_NONE
	var focused := get_viewport().gui_get_focus_owner()
	if focused != null:
		focused.release_focus()
	if not entered or _seat != _seated:
		main.set_view(_seat)
		_seated = _seat
	entered = true
	_save()
	main.menu_closed()
	if _guided != main.lesson.visible:
		if _guided:
			main.lesson.start()
		else:
			main.lesson.stop()


func _input(event: InputEvent) -> void:
	if not visible or not event is InputEventKey or not event.pressed or event.echo:
		return
	if waiting != KEY_NONE:
		get_viewport().set_input_as_handled()
		_take_key(event.keycode)
	elif event.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		if tab != "home":
			show_tab("home")
		elif entered:
			enter()


# ---------------------------------------------------------------- settings

func _load() -> void:
	if _config.load(CONFIG) != OK:
		return
	var world: Node3D = main.world
	main.keys.load_from(_config)
	for key: String in _volume:
		_volume[key] = clampf(float(_config.get_value("sound", key, 100.0)), 0.0, 100.0)
		_apply_volume(key)
	main.hearing.swap_sides(bool(_config.get_value("sound", "swap", false)))
	main.hearing.wear_headphones(bool(_config.get_value("sound", "headphones", false)))
	world.set_quality(int(_config.get_value("graphics", "quality", world.quality)))
	_set_upscaling(bool(_config.get_value("graphics", "upscaling", true)))
	_set_sharp(bool(_config.get_value("graphics", "sharp", true)))
	_set_full_screen(bool(_config.get_value("graphics", "full_screen", false)))
	main.show_fps = bool(_config.get_value("graphics", "fps", true))
	world.weather = posmod(int(_config.get_value("flight", "weather", world.weather)), world.WEATHER.size())
	world.set_time(int(_config.get_value("flight", "time", world.time_of_day)))
	main._apply_time()
	_set_align(int(_config.get_value("flight", "align", 0)))
	_seat = KEY_2 if int(_config.get_value("flight", "seat", 1)) == 2 else KEY_1
	_seated = _seat
	main.set_guide(bool(_config.get_value("practice", "guide", true)))
	main.instructor.visible = bool(_config.get_value("practice", "instructor", false))
	main.hints = bool(_config.get_value("practice", "hints", true))


func _save() -> void:
	var world: Node3D = main.world
	for key: String in _volume:
		_config.set_value("sound", key, _volume[key])
	if main.hearing.can_wear_headphones():
		_config.set_value("sound", "headphones", main.hearing.headphones)
	if main.hearing.channels() == 8:
		_config.set_value("sound", "swap", main.hearing.swapped())
	_config.set_value("graphics", "quality", world.quality)
	_config.set_value("graphics", "upscaling", _upscaling)
	_config.set_value("graphics", "sharp", _sharp)
	_config.set_value("graphics", "full_screen", _full_screen())
	_config.set_value("graphics", "fps", main.show_fps)
	_config.set_value("flight", "weather", world.weather)
	_config.set_value("flight", "time", world.time_of_day)
	_config.set_value("flight", "align", main._align)
	_config.set_value("flight", "seat", 2 if _seat == KEY_2 else 1)
	_config.set_value("practice", "guide", main.guide_shown())
	_config.set_value("practice", "instructor", main.instructor.visible)
	_config.set_value("practice", "hints", main.hints)
	main.keys.save(_config)
	_config.save(CONFIG)


func _apply_volume(key: String) -> void:
	for spec: Array in VOLUMES:
		if spec[0] == key:
			var bus := AudioServer.get_bus_index(spec[2])
			if bus >= 0:
				AudioServer.set_bus_volume_db(bus, linear_to_db(maxf(_volume[key] / 100.0, 0.0001)))


func _set_upscaling(on: bool) -> void:
	_upscaling = on
	main.world.upscale.on = on
	main.world.upscale.start(main.world.quality)


func _set_sharp(on: bool) -> void:
	_sharp = on
	var sharp: CanvasLayer = main.sharp
	if sharp != null:
		sharp.enable(on)


func _full_screen() -> bool:
	return DisplayServer.window_get_mode() in [DisplayServer.WINDOW_MODE_FULLSCREEN,
			DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN]


func _set_full_screen(on: bool) -> void:
	if on != _full_screen():
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if on
				else DisplayServer.WINDOW_MODE_WINDOWED)


func _set_weather(index: int) -> void:
	main.world.set_weather(index)
	main._apply_time()


func _set_time(index: int) -> void:
	main.world.set_time(index)
	main._apply_time()


func _set_align(value: int) -> void:
	main._align = value if value in [0, 1, 2] else 0
	main._align_chosen = true


func summary() -> String:
	var world: Node3D = main.world
	var sky: String = world.weather_name()
	return "  ·  ".join(["Cold and dark", sky.substr(0, 1).to_upper() + sky.substr(1), _name_in(TIMES, world.time_of_day),
			"Captain seat" if _seat == KEY_1 else "First officer seat",
			_name_in(QUALITIES, world.quality) + " graphics"])


func _name_in(list: Array, value: Variant) -> String:
	for entry: Array in list:
		if entry[1] == value:
			return entry[0]
	return ""


# ---------------------------------------------------------------- pages

func _build_header() -> void:
	_add_text(_sheet, "A320 Trainer", Vector2(24, 16), 22, TEXT, _bold)
	_add_text(_sheet, "LJLJ, stand 5", Vector2(182, 23), 14, SOFT)
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 6)
	bar.position = Vector2(330, 12)
	_sheet.add_child(bar)
	for t: Array in TABS:
		var id: String = t[0]
		var b := _button(t[1], 14, 38)
		b.pressed.connect(show_tab.bind(id))
		bar.add_child(b)
		_tabs[id] = b
	var quit := _button("Quit trainer", 14, 38)
	quit.pressed.connect(_quit)
	_sheet.add_child(quit)
	quit.position = Vector2(SIZE.x - 24 - quit.get_combined_minimum_size().x, 12)


func _quit() -> void:
	_save()
	get_tree().quit()


func show_tab(id: String) -> void:
	tab = id
	waiting = KEY_NONE
	for child in _body.get_children():
		_body.remove_child(child)
		child.queue_free()
	for key: String in _tabs:
		_style(_tabs[key], key == id, 19)
	if id == "home":
		_home()
		return
	_footer_bar()
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 16)
	var panel := _panel(column, float(WIDTHS[id]))
	_body.add_child(panel)
	call("_page_" + id, column)
	# centred between the header and the footer, and again whenever wrapped text changes its height
	panel.resized.connect(_centre.bind(panel))
	_centre.call_deferred(panel)
	var first: Control = _tabs[id]
	first.grab_focus()


func _centre(panel: Control) -> void:
	if is_instance_valid(panel):
		panel.position = Vector2((SIZE.x - panel.size.x) / 2.0, 62.0 + maxf((752.0 - panel.size.y) / 2.0, 0.0)).round()


func _home() -> void:
	var quality := _name_in(QUALITIES, main.world.quality)
	var x := 24.0
	var wide := (SIZE.x - 48.0 - 14.0) / 2.0
	var third := (SIZE.x - 48.0 - 28.0) / 3.0
	var tall := floorf((SIZE.y - 66.0 - 20.0 - 14.0) * 1.4 / 2.4)
	var short_one := SIZE.y - 66.0 - 20.0 - 14.0 - tall
	var first := _home_card("deck", "Enter flight deck", summary(), Rect2(x, 66, wide, tall), enter)
	_home_card("setup", "Flight setup", "Weather, time of day, aircraft state and flight plan",
			Rect2(x + wide + 14, 66, wide, tall), show_tab.bind("flight"))
	var low := 66.0 + tall + 14.0
	_home_card("practice", "Practice", "Free practice, guided steps and faults", Rect2(x, low, third, short_one),
			show_tab.bind("practice"))
	_home_card("graphics", "Graphics", quality + " quality, upscaling and screen sharpness",
			Rect2(x + third + 14, low, third, short_one), show_tab.bind("graphics"))
	_home_card("controls", "Controls", "Keybindings, mouse and trackpad",
			Rect2(x + (third + 14) * 2, low, third, short_one), show_tab.bind("controls"))
	first.grab_focus()


func _home_card(picture: String, title: String, line: String, at: Rect2, pressed: Callable) -> Button:
	var b := Button.new()
	b.position = at.position
	b.size = at.size
	for state in ["normal", "hover", "pressed", "focus", "disabled"]:
		b.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.pressed.connect(pressed)
	_body.add_child(b)
	var face := ColorRect.new()
	face.set_anchors_preset(Control.PRESET_FULL_RECT)
	face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var m := ShaderMaterial.new()
	m.shader = _card
	m.set_shader_parameter("picture", _textures[picture])
	m.set_shader_parameter("soft", _textures[picture + "_blur"])
	m.set_shader_parameter("size", at.size)
	face.material = m
	b.add_child(face)
	_add_text(b, title, Vector2(20, at.size.y - 72), 24, TEXT, _bold)
	_add_text(b, line, Vector2(20, at.size.y - 36), 14, SOFT)
	var arrow := Control.new()
	arrow.position = Vector2(at.size.x - 62, at.size.y - 62)
	arrow.size = Vector2(40, 40)
	arrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(arrow)
	var state := {"lit": 0.0, "zoom": 0.0, "on": false, "tween": null}
	arrow.draw.connect(func() -> void:
		var lit: float = state["lit"]
		var centre := Vector2(20, 20)
		arrow.draw_circle(centre, 19.0, Color(1, 1, 1, lit), true, -1.0, true)
		arrow.draw_arc(centre, 19.0, 0.0, TAU, 48, Color(1, 1, 1, 0.45).lerp(Color.WHITE, lit), 1.5, true)
		var ink := TEXT.lerp(INK, lit)
		arrow.draw_polyline(PackedVector2Array([Vector2(17, 13), Vector2(24, 20), Vector2(17, 27)]), ink, 2.2, true))
	var light := func(v: float) -> void:
		state["lit"] = v
		m.set_shader_parameter("lit", v)
		arrow.queue_redraw()
	var zoom := func(v: float) -> void:
		state["zoom"] = v
		m.set_shader_parameter("zoom", v)
	var move := func() -> void:
		var on := b.is_hovered() or b.has_focus()
		if on == state["on"]:
			return
		state["on"] = on
		if state["tween"] != null:
			(state["tween"] as Tween).kill()
		var tween := b.create_tween().set_parallel()
		state["tween"] = tween
		tween.tween_method(light, state["lit"], 1.0 if on else 0.0, 0.25 if on else 0.7)
		if not _still:
			var start: float = state["zoom"]
			tween.tween_method(zoom, start, 1.0 if on else 0.0, 7.0 if on else 0.7) \
					.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	for s: Signal in [b.mouse_entered, b.mouse_exited, b.focus_entered, b.focus_exited]:
		s.connect(move)
	return b


func _footer_bar() -> void:
	var bar := _panel(HBoxContainer.new(), SIZE.x - 48.0, 12)
	bar.position = Vector2(24, 820)
	_body.add_child(bar)
	var row := bar.get_child(1).get_child(0) as HBoxContainer
	_summary = _text(summary(), 15, SOFT)
	_summary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_summary.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(_summary)
	var go := _button("Enter flight deck", 16, 40)
	_fill(go, ACCENT, ACCENT, ON_ACCENT, 10)
	go.add_theme_font_override("font", _bold)
	go.pressed.connect(enter)
	row.add_child(go)


func _page_flight(column: VBoxContainer) -> void:
	_title(column, "Flight setup", "Set the scene before you step in.")
	var two := HBoxContainer.new()
	two.add_theme_constant_override("separation", 36)
	column.add_child(two)
	var left := _column(two, 700)
	var right := _column(two, 0)
	_group(left, "Weather")
	_chips(left, WEATHERS, main.world.weather, _set_weather)
	_group(left, "Time of day")
	_chips(left, TIMES, main.world.time_of_day, _set_time)
	_group(left, "Aircraft state")
	var states := GridContainer.new()
	states.columns = 2
	states.add_theme_constant_override("h_separation", 10)
	states.add_theme_constant_override("v_separation", 10)
	left.add_child(states)
	for s: Array in [["Cold and dark", "Everything off", true], ["Powered", "External power on", false],
			["Ready to start", "APU running, checks done", false], ["Engines running", "At idle, on the stand", false]]:
		var b := _button("%s%s\n%s" % [s[0], "" if s[2] else "  (soon)", s[1]], 14, 62)
		b.custom_minimum_size.x = 345
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.disabled = not s[2]
		_style(b, s[2], 12)
		states.add_child(b)
	_group(right, "Seat")
	_chips(right, [["Captain", KEY_1], ["First officer", KEY_2]], _seat, func(v: int) -> void: _seat = v as Key)
	_group(right, "ADIRS alignment")
	_chips(right, ALIGNS, main._align, _set_align)
	_hint(right, "Realistic takes about 10 minutes from cold.")
	_group(right, "Flight plan")
	_hint(right, "Once inside, open your EFB (key %s) with batteries and external power on, then import from SimBrief. The plan's weather report sets the sky for you."
			% main.keys.name_of(KEY_9))


func _page_practice(column: VBoxContainer) -> void:
	_title(column, "Practice", "Choose how much help you would like.")
	_group(column, "Session type")
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	column.add_child(row)
	for s: Array in [["Free practice", false], ["Guided procedure", true]]:
		var b := _button(s[0], 14, 40)
		_style(b, _guided == s[1])
		b.pressed.connect(func() -> void:
			_guided = s[1]
			show_tab("practice"))
		row.add_child(b)
	var later := _button("Start scenarios  (soon)", 14, 40)
	later.disabled = true
	_style(later, false)
	row.add_child(later)
	if _guided:
		var fresh := _button("Start the lesson from the beginning", 13, 34)
		_style(fresh, false)
		fresh.pressed.connect(func() -> void:
			enter()
			main.lesson.start(true))
		column.add_child(fresh)
	_line(column, "Power-up guide", "A starter checklist on screen (key %s)." % main.keys.name_of(KEY_H),
			OFF_ON, main.guide_shown(), main.set_guide)
	_line(column, "Instructor faults", "The panel for warnings and faults (key %s)." % main.keys.name_of(KEY_I),
			OFF_ON, main.instructor.visible, func(v: bool) -> void: main.instructor.visible = v)
	_line(column, "Hints on hover", "Names each control and how to work it.", OFF_ON, main.hints,
			func(v: bool) -> void: main.hints = v)


func _page_graphics(column: VBoxContainer) -> void:
	_title(column, "Graphics", "Lower settings keep a warm Mac smooth.")
	_line(column, "Quality", "Lights, shadows and reflections.", QUALITIES, main.world.quality, main.world.set_quality)
	_line(column, "Smart upscaling", "Draws a little smaller and sharpens back up.", OFF_ON, _upscaling,
			_set_upscaling)
	_line(column, "Sharp screens", "Draws the cockpit displays at full resolution.", OFF_ON, _sharp, _set_sharp)
	_line(column, "Frame rate counter", "In the top left corner.", OFF_ON, main.show_fps,
			func(v: bool) -> void: main.show_fps = v)
	_line(column, "Window", "", [["Windowed", false], ["Full screen", true]], _full_screen(), _set_full_screen)


func _page_controls(column: VBoxContainer) -> void:
	_title(column, "Controls", "Click a key, then press the one you would like instead.")
	var three := HBoxContainer.new()
	three.add_theme_constant_override("separation", 32)
	column.add_child(three)
	for group: Array in main.keys.GROUPS:
		var list := _column(three, 356, 5)
		_group(list, group[0])
		for entry: Array in group[1]:
			var action: int = entry[0]
			var row := HBoxContainer.new()
			list.add_child(row)
			var label := _text(entry[1], 14, TEXT)
			label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			row.add_child(label)
			var key := _button(main.keys.name_of(action), 13, 30)
			key.custom_minimum_size.x = 74
			key.name = "key_%d" % action
			key.pressed.connect(_listen.bind(action, key))
			row.add_child(key)
	var foot := HBoxContainer.new()
	column.add_child(foot)
	_note = _text("Mouse: click to press, scroll to turn, drag levers and empty space to look around.", 13, SOFT)
	_note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_note.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	foot.add_child(_note)
	var restore := _button("Restore defaults", 14, 36)
	restore.pressed.connect(func() -> void:
		main.keys.restore()
		main.keys_changed()
		show_tab("controls"))
	foot.add_child(restore)


func _listen(action: int, button: Button) -> void:
	if waiting != KEY_NONE:
		show_tab("controls")
		return
	waiting = action
	button.text = "Press…"
	_style(button, true)
	_note.text = "Press a key for “%s”, or Esc to keep the current one." % main.keys.label_of(action)


func _take_key(key: int) -> void:
	var action := waiting
	waiting = KEY_NONE
	var said := ""
	if key != KEY_ESCAPE:
		if key in main.keys.RESERVED:
			said = "That key is kept for the trainer itself. Please pick another."
		else:
			var other: int = main.keys.bind(action, key)
			main.keys_changed()
			if other != KEY_NONE:
				said = "“%s” had that key, so the two have swapped." % main.keys.label_of(other)
	show_tab("controls")
	if said != "":
		_note.text = said


func _page_sound(column: VBoxContainer) -> void:
	_title(column, "Sound", "Set the levels to suit your room.")
	for spec: Array in VOLUMES:
		var key: String = spec[0]
		var row := _row(column, spec[1], "")
		var slider := HSlider.new()
		slider.custom_minimum_size = Vector2(360, 24)
		slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		slider.max_value = 100
		slider.step = 5
		slider.value = _volume[key]
		row.add_child(slider)
		var shown := _text("%d%%" % _volume[key], 14, SOFT)
		shown.custom_minimum_size.x = 52
		shown.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		shown.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.add_child(shown)
		slider.value_changed.connect(func(v: float) -> void:
			_volume[key] = v
			shown.text = "%d%%" % v
			_apply_volume(key))
	_line(column, "Sound", "Same as the %s key." % main.keys.name_of(KEY_M), OFF_ON, not main.sound.muted,
			func(v: bool) -> void:
				if v == main.sound.muted:
					main.sound.toggle_mute())
	if main.hearing.can_wear_headphones():
		_line(column, "Headphones", "Places every sound around your head. Headphones only, with the Mac's Spatial Audio off.",
				OFF_ON, main.hearing.headphones, func(v: bool) -> void: main.hearing.wear_headphones(v))
	if main.hearing.channels() == 8:
		_line(column, "Swap side and rear speakers", "Use this if the speaker check names them the wrong way round.",
				OFF_ON, main.hearing.swapped(), func(v: bool) -> void: main.hearing.swap_sides(v))
	if main.hearing.ready_:
		var row := _row(column, "Speaker check", "A soft noise in each speaker in turn.")
		var check := _button("Start", 14, 38)
		check.custom_minimum_size.x = 160
		check.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(check)
		check.pressed.connect(func() -> void:
			if main.hearing.testing >= 0:
				main.hearing.stop_test()
			else:
				main.hearing.start_test())
		var told := func(name: String) -> void: check.text = name if name != "" else "Start"
		main.hearing.test_moved.connect(told)
		check.tree_exiting.connect(func() -> void:
			main.hearing.test_moved.disconnect(told)
			main.hearing.stop_test())
	_hint(column, "Speaker layout: found by itself (%s now). For 5.1 or 7.1, set the speakers up in Audio MIDI Setup first, then restart the app." % main.sound.layout())


func _page_help(column: VBoxContainer) -> void:
	_title(column, "Help and about", "Everything you need to get comfortable.")
	var guide := _button("Open the user guide", 14, 40)
	guide.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	guide.pressed.connect(func() -> void:
		OS.shell_open(ProjectSettings.globalize_path("res://").path_join("../docs/USER_GUIDE.md").simplify_path()))
	column.add_child(guide)
	_hint(column, "Press Esc in the flight deck to come back to this menu. Press %s there for a quick list of controls."
			% main.keys.name_of(KEY_F1))
	_group(column, "Credits and licences")
	_hint(column, "Aircraft, systems, displays and sounds come from FlyByWire Simulations. Airport data from OurAirports and FlightGear. Menu type is Inter.")
	_hint(column, "This trainer is for practice. It is not a certified training device.")


# ---------------------------------------------------------------- parts

func _font(weight: String) -> Font:
	var faces: Array[FontFile] = []
	for subset in ["latin", "latin-ext"]:
		var f := FontFile.new()
		f.load_dynamic_font(ProjectSettings.globalize_path(FOLDER + "inter-%s-%s-normal.ttf" % [subset, weight]))
		f.multichannel_signed_distance_field = true
		faces.append(f)
	faces[0].fallbacks = [faces[1]] as Array[Font]
	return faces[0]


## Loaded as plain files, so that adding them does not re-import the model.
func _texture(file: String) -> Texture2D:
	var image := Image.load_from_file(ProjectSettings.globalize_path(FOLDER + file))
	if image == null:
		# The card pictures are renders of the cockpit model and are not part of the repository.
		image = Image.create_empty(8, 8, false, Image.FORMAT_RGB8)
		image.fill(Color(0.05, 0.07, 0.10))
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


func _text(text: String, size: int, colour: Color, font: Font = null) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_override("font", font if font != null else _regular)
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", colour)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _add_text(parent: Control, text: String, at: Vector2, size: int, colour: Color, font: Font = null) -> void:
	var label := _text(text, size, colour, font)
	label.position = at
	parent.add_child(label)


func _box(fill: Color, border: Color, radius: int) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = border
	box.set_border_width_all(1)
	box.set_corner_radius_all(radius)
	box.content_margin_left = 16
	box.content_margin_right = 16
	box.content_margin_top = 6
	box.content_margin_bottom = 6
	box.anti_aliasing = true
	return box


func _fill(b: Button, fill: Color, border: Color, ink: Color, radius: int) -> void:
	b.add_theme_stylebox_override("normal", _box(fill, border, radius))
	b.add_theme_stylebox_override("pressed", _box(fill, border, radius))
	b.add_theme_stylebox_override("hover", _box(fill.lightened(0.12), Color(1, 1, 1, 0.55), radius))
	b.add_theme_stylebox_override("disabled", _box(Color(1, 1, 1, 0.03), Color(1, 1, 1, 0.08), radius))
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		b.add_theme_color_override(state, ink)
	b.add_theme_color_override("font_disabled_color", Color(SOFT, 0.45))
	var ring := _box(Color(0, 0, 0, 0), Color.WHITE, radius)
	ring.draw_center = false
	ring.set_border_width_all(2)
	b.add_theme_stylebox_override("focus", ring)


## A chip, chosen or not.
func _style(b: Button, chosen: bool, radius := 10) -> void:
	_fill(b, Color(0.094, 0.431, 0.502, 0.55) if chosen else Color(1, 1, 1, 0.06), ACCENT if chosen else LINE,
			Color.WHITE if chosen else TEXT, radius)
	b.set_meta("chosen", chosen)


func _button(text: String, size: int, height: float) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size.y = height
	b.add_theme_font_override("font", _medium)
	b.add_theme_font_size_override("font_size", size)
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_style(b, false)
	return b


func _chips(parent: Control, options: Array, current: Variant, chosen: Callable) -> void:
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 8)
	row.add_theme_constant_override("v_separation", 8)
	parent.add_child(row)
	for option: Array in options:
		var b := _button(option[0], 14, 38)
		_style(b, option[1] == current)
		b.pressed.connect(func() -> void:
			chosen.call(option[1])
			for other: Button in row.get_children():
				_style(other, other == b)
			if _summary != null and is_instance_valid(_summary):
				_summary.text = summary())
		row.add_child(b)


## A named setting with its control on the right.
func _row(parent: Control, name_text: String, about: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	row.custom_minimum_size.y = 52
	parent.add_child(row)
	var words := VBoxContainer.new()
	words.add_theme_constant_override("separation", 1)
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(words)
	words.add_child(_text(name_text, 16, TEXT, _medium))
	if about != "":
		words.add_child(_text(about, 13, SOFT))
	return row


func _line(parent: Control, name_text: String, about: String, options: Array, current: Variant,
		chosen: Callable) -> void:
	var row := _row(parent, name_text, about)
	var holder := HBoxContainer.new()
	holder.add_theme_constant_override("separation", 8)
	holder.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(holder)
	for option: Array in options:
		var b := _button(option[0], 14, 38)
		b.custom_minimum_size.x = 76
		_style(b, option[1] == current)
		b.pressed.connect(func() -> void:
			chosen.call(option[1])
			for other: Button in holder.get_children():
				_style(other, other == b)
			if _summary != null and is_instance_valid(_summary):
				_summary.text = summary())
		holder.add_child(b)


func _column(parent: Control, width: float, gap := 10) -> VBoxContainer:
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", gap)
	column.custom_minimum_size.x = width
	if width == 0.0:
		column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(column)
	return column


func _title(parent: Control, title: String, line: String) -> void:
	var head := VBoxContainer.new()
	head.add_theme_constant_override("separation", 2)
	head.add_child(_text(title, 24, TEXT, _bold))
	head.add_child(_text(line, 14, SOFT))
	parent.add_child(head)


func _group(parent: Control, title: String) -> void:
	var label := _text(title, 13, ACCENT, _medium)
	label.custom_minimum_size.y = 24
	label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	parent.add_child(label)


func _hint(parent: Control, text: String) -> void:
	var label := _text(text, 13, SOFT)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size.x = 100
	parent.add_child(label)


## A frosted panel: child 0 is the glass, child 1 a margin holding the contents.
func _panel(content: Control, width: float, pad := 26) -> Control:
	var panel := Container.new()
	panel.custom_minimum_size.x = width
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var glass := ColorRect.new()
	glass.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var m := ShaderMaterial.new()
	m.shader = _glass
	m.set_shader_parameter("soft", _textures["bg_glass"])
	m.set_shader_parameter("size", Vector2(width, 100))
	glass.material = m
	panel.add_child(glass)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, pad)
	margin.add_child(content)
	panel.add_child(margin)
	var lay := func() -> void:
		var need := margin.get_combined_minimum_size()
		need.x = maxf(need.x, width)
		panel.custom_minimum_size = need
		panel.size = need
		glass.size = need
		margin.size = need
		m.set_shader_parameter("size", need)
	margin.minimum_size_changed.connect(lay)
	panel.ready.connect(lay)
	return panel
