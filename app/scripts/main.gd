extends Node3D
## A320 Trainer: panel views, head look, every cockpit control, screens, sound and a first power-up guide.

const Hearing := preload("res://scripts/hearing.gd")
const Bridge := preload("res://scripts/bridge.gd")
const Cockpit := preload("res://scripts/cockpit.gd")
const Screens := preload("res://scripts/screens.gd")
const SharpScreens := preload("res://scripts/sharp_screens.gd")
const Lamps := preload("res://scripts/lamps.gd")
const Rain := preload("res://scripts/rain.gd")
const Exterior := preload("res://scripts/exterior.gd")
const World := preload("res://scripts/world.gd")
const Sound := preload("res://scripts/sound.gd")
const Selftest := preload("res://scripts/selftest.gd")
const Instructor := preload("res://scripts/instructor.gd")
const Views := preload("res://scripts/views.gd")
const Walk := preload("res://scripts/walk.gd")
const Keys := preload("res://scripts/keys.gd")
const Menu := preload("res://scripts/menu.gd")

const EFB_PORT := Bridge.PORT + 1
# [part, text, variable, value that counts as done]
const STEPS := [
	["PUSH_OVHD_ELEC_BAT1", "Battery 1 on", "OVHD_ELEC_BAT_1_PB_IS_AUTO", 1.0],
	["PUSH_OVHD_ELEC_BAT2", "Battery 2 on", "OVHD_ELEC_BAT_2_PB_IS_AUTO", 1.0],
	["PUSH_OVHD_ELEC_EXTPWR", "External power on", "OVHD_ELEC_EXT_PWR_PB_IS_ON", 1.0],
	["KNOB_OVHD_ADIRS_1", "ADIRS 1 to NAV", "OVHD_ADIRS_IR_1_MODE_SELECTOR_KNOB", 1.0],
	["KNOB_OVHD_ADIRS_2", "ADIRS 2 to NAV", "OVHD_ADIRS_IR_2_MODE_SELECTOR_KNOB", 1.0],
	["KNOB_OVHD_ADIRS_3", "ADIRS 3 to NAV", "OVHD_ADIRS_IR_3_MODE_SELECTOR_KNOB", 1.0],
	["PUSH_OVHD_APU_MASTERSW", "APU master switch on", "OVHD_APU_MASTER_SW_PB_IS_ON", 1.0],
	["PUSH_OVHD_APU_START", "Hold APU START, wait for AVAIL", "OVHD_APU_START_PB_IS_AVAILABLE", 1.0],
]
# the screens whose picture can change places, and what the systems process may put on them
const PICTURES := {"PFD_L": ["", "PFD_L"], "ND_L": ["", "ND_L", "PFD_L", "ECAM_EWD", "ECAM_SD"],
	"ND_R": ["", "ND_R", "", "", "ECAM_SD"], "ECAM_EWD": ["", "ECAM_EWD"],
	"ECAM_SD": ["", "ECAM_SD", "", "ECAM_EWD", "ECAM_SD"]}
const ALIGN := {0: "realistic", 2: "fast", 1: "instant"}

const Mirrors = preload("res://scripts/mirrors.gd")
var mirrors: Node
var bridge: Node
var cockpit: Node3D
var screens: Node
var sharp: CanvasLayer
var rain: Rain
var exterior: Exterior
var world: Node3D
var sound: Node
var camera := Camera3D.new()
var views := Views.new()
var walk := Walk.new()
var keys := Keys.new()
var menu: CanvasLayer           # the main menu; none during automated checks
var hud: CanvasLayer
var show_fps := true
var hints := true               # names under the pointer
var _status := Label.new()
var _steps := Label.new()
var _tip := Label.new()
var _help := Label.new()
var instructor := Instructor.new()
var lesson := preload("res://scripts/lesson.gd").new()   # the guided procedure
var _toast := Label.new()
var _toast_time := 0.0
var _reset_armed := 0.0
var testing := false
var _align := 0
# true from the start: the alignment runs at the real aircraft's speed unless T says otherwise, whatever the
# tablet's saved settings hold
var _align_chosen := true
var _hover := ""
var _pan := 0.0
# the mouse gesture in progress
var _grab := ""            # control under the left button
var _grab_button := 0
var _grab_at := Vector2.ZERO
var _grab_held := false    # "down" was sent and "up" is owed
var _grab_dragged := 0.0
var _looking := false
# the EFB: its own mouse gesture, and the plan last announced
var _tablet := PacketPeerUDP.new()
var _since_attention := 0.0
var _efb_nits := -1.0
var _efb_smudge := -1.0
var _tablet_held := false
var _tablet_at := Vector2.ZERO
var _tablet_moved := 0.0
var _plan := 0.0
var hearing: Hearing
var _toast_long := 0.0


func _ready() -> void:
	Hearing.prepare()          # before anything that plays: the panning is read when a player is made
	bridge = Bridge.new()
	add_child(bridge)
	world = World.new()
	add_child(world)
	screens = Screens.new()
	add_child(screens)
	cockpit = Cockpit.new()
	add_child(cockpit)
	cockpit.setup(screens)
	sound = Sound.new()
	add_child(sound)
	sound.setup(bridge, cockpit, camera)
	hearing = Hearing.new()
	hearing.name = "Hearing"
	add_child(hearing)
	hearing.setup(camera)
	bridge.light.connect(cockpit.set_light)
	bridge.motion.connect(cockpit.set_motion)
	bridge.shown.connect(cockpit.set_shown)
	bridge.sound.connect(sound.control)
	var watch: Array[String] = []
	for s in STEPS:
		watch.append(s[2])
	watch.append_array(sound.watch())
	watch.append_array(Instructor.variables())
	for screen: String in PICTURES:
		watch.append("TRAINER_DU_" + screen)
	watch.append("TRAINER_FEED_SPEAKER_L")
	watch.append_array(lesson.variables())
	if cockpit.ok:
		watch.append_array(cockpit.flight.variables())
		cockpit.flight.bridge = bridge
		cockpit.flight.sound = sound
		cockpit.loose.sound = sound
	# start the systems after the slow model load, so they are not left waiting
	bridge.start(watch)
	screens.start(Bridge.PORT)
	watch.append_array(["TRAINER_EFB_TYPING", "TRAINER_DEP_SEQUENCE", "TRAINER_PLAN_OTHER_TYPE",
			"TRAINER_DEP_SKY", "TRAINER_DEP_RAIN", "TRAINER_EFB_NITS", "TRAINER_EFB_SMUDGE",
			"GLASSCOCKPIT AUTOMATIC BRIGHTNESS", "TRAINER_WEATHER"])
	_tablet.set_dest_address("127.0.0.1", EFB_PORT)
	add_child(camera)
	camera.near = 0.03
	camera.far = 3000.0
	camera.current = true
	camera.cull_mask &= ~World.Airport.OWN      # our own aircraft from outside: only the terminal glass sees it
	views.setup(camera, cockpit)
	walk.setup(camera)
	set_view(KEY_1)
	get_viewport().size_changed.connect(views.refit)
	_build_hud()
	if cockpit.ok:
		world.light_the_cockpit(cockpit)
		var lamps := Lamps.new()
		add_child(lamps)
		lamps.setup(cockpit, bridge, screens)
		world.add_lamps(lamps)
		rain = Rain.new()
		add_child(rain)
		rain.setup(cockpit, bridge)
		world._airport.here_changed.connect(rain.surroundings)
		cockpit.windows.say = toast
		cockpit.windows.rain = rain
		cockpit.windows.lamps = lamps
		cockpit.windows.settled.connect(world.retake_reflections)
		cockpit.trays.say = toast
		cockpit.trays.settled.connect(world.retake_reflections)
		cockpit.visors.say = toast
		cockpit.visors.windows = cockpit.windows
		cockpit.visors.daylight = world.daylight
		cockpit.visors.hang(world.daylight.panes)
		cockpit.visors.settled.connect(world.retake_reflections)
		exterior = Exterior.new()
		add_child(exterior)
		exterior.setup(bridge, world.apron(), rain, world._airport)
		cockpit.weather()
		mirrors = Mirrors.new()
		mirrors.world = world
		add_child(mirrors)
		mirrors.setup(camera, world.environment, cockpit.panes(), cockpit.glass())
		_apply_time()
		sharp = SharpScreens.new()
		add_child(sharp)
		sharp.setup(camera, world.environment, cockpit._screen_places)
	var checking := false
	for arg in OS.get_cmdline_user_args():
		checking = checking or arg.begins_with("--soak=") or arg.begins_with("--selftest=")
	if not checking:
		menu = Menu.new()
		add_child(menu)
		menu.setup(self)
		open_menu()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--soak="):
			var soak := Selftest.new()
			add_child(soak)
			soak.soak(self, arg.trim_prefix("--soak="))
		if arg.begins_with("--selftest="):
			var test := Selftest.new()
			add_child(test)
			test.run(self, arg.trim_prefix("--selftest="))


func _label(label: Label, layer: CanvasLayer, size: int) -> void:
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	label.add_theme_constant_override("outline_size", 6)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(label)


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	hud = layer
	_label(_status, layer, 14)
	_label(_steps, layer, 15)
	_label(_tip, layer, 14)
	_label(_help, layer, 14)
	_label(_toast, layer, 18)
	_status.position = Vector2(14, 10)
	_steps.position = Vector2(14, 62)
	_help.text = _help_text()
	_help.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT, Control.PRESET_MODE_MINSIZE, 12)
	_help.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_help.visible = false
	layer.add_child(lesson)
	lesson.setup(self)
	layer.add_child(instructor)
	instructor.setup(bridge, cockpit.breakers)
	instructor.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 12)
	instructor.grow_horizontal = Control.GROW_DIRECTION_BEGIN


func _help_text() -> String:
	var k := keys.name_of
	return "\n".join([
		"Click: press a button (hold it for as long as you need)",
		"Switches and knobs: click the upper/right or lower/left half, scroll, or drag",
		"FCU knobs: click to push, right-click (two fingers) to pull, scroll to turn",
		"Levers: drag up or down, or scroll        Guards: click to open or close",
		"Thrust: %s up, %s down (both)    %s lever 1, %s lever 2 (add Shift for down)    detents: press again to leave"
				% [k.call(KEY_F4), k.call(KEY_F5), k.call(KEY_F6), k.call(KEY_F7)],
		"Move: %s, %s, %s, %s (forward, back, left, right)    Shift + forward or back: raise or lower your head"
				% [k.call(KEY_UP), k.call(KEY_DOWN), k.call(KEY_LEFT), k.call(KEY_RIGHT)],
		"Look around: drag empty space, or Option + the move keys        Zoom: scroll or pinch",
		"%s captain's seat   %s first officer's seat   %s overhead   %s captain PFD+ND   %s first officer PFD+ND"
				% [k.call(KEY_1), k.call(KEY_2), k.call(KEY_3), k.call(KEY_4), k.call(KEY_5)],
		"%s FCU   %s ECAMs   %s lower central console   %s captain EFB   %s first officer EFB"
				% [k.call(KEY_6), k.call(KEY_7), k.call(KEY_8), k.call(KEY_9), k.call(KEY_0)],
		"%s time of day    %s weather    %s guide    %s quality    %s sound    %s alignment speed"
				% [k.call(KEY_L), k.call(KEY_W), k.call(KEY_H), k.call(KEY_Q), k.call(KEY_M), k.call(KEY_T)],
		"EFB: click and scroll on its glass; click a box to type, Esc or Return to finish",
		"Sliding windows: handle to draw in, pull bar to slide; past one third open, move the pin aft to close",
		"Sidesticks, pedals, nosewheel handwheels: hold and drag; they spring back. Toe brakes: press and hold a pedal's upper part",
		"Sun visors: click to lower or stow, drag to swing to the side window        Side window blinds: click or drag down",
		"Tray tables: click the tray's edge in the slot under the screens to draw it out, then click the tray to unfold it",
		"%s %s cold and dark   %s help   Esc main menu" % [k.call(KEY_R), k.call(KEY_R), k.call(KEY_F1)],
		"Overhead circuit breakers: click to pull, click again to push in; point at one to see what it feeds",
		"%s instructor panel (warning computer faults, tripping breakers, sound and lights check)" % k.call(KEY_I)])


func keys_changed() -> void:
	_help.text = _help_text()


# ---------------------------------------------------------------- the main menu

func menu_open() -> bool:
	return menu != null and menu.visible


## Anything still held is let go first, so that nothing stays pressed behind the menu.
func open_menu() -> void:
	_throttle_keys.clear()
	Walk.release_all()
	if _grab != "":
		if _grab_held:
			bridge.act("up", _grab)
		if _hand(_grab) != null:
			_hand(_grab).release(_grab, false)
		_grab = ""
	if _tablet_held:
		_tablet_held = false
		_tablet_send("up")
	_looking = false
	_hover = ""
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)
	hud.visible = false
	menu.open()


func menu_closed() -> void:
	hud.visible = true


func set_guide(on: bool) -> void:
	_steps.visible = on


func guide_shown() -> bool:
	return _steps.visible


func toast(text: String) -> void:
	_toast.text = text
	_toast_time = 2.5


## The cockpit follows the light outside: window glass, display brightness and the tablet's own light sensor.
func _apply_time() -> void:
	var t: Dictionary = world.now()
	if cockpit.ok:
		cockpit.daylight(world.sun_toward(), t["colour"], t["energy"], t["screens"], t["night"])
	if rain != null:
		var outside: Array = world.outside_light()
		rain.light(outside[0], outside[1], world.now()["night"])
		rain.rate = world.rain_rate()
	if mirrors != null:
		mirrors.set_conditions(t["night"], world.rain_rate(), world.quality)
	if exterior != null:
		exterior.night(world.now()["night"])
	if world.lamps != null:
		world.lamps.set_night(world.now()["night"])


## One of the views on the number keys: at once, or moving there.
func set_view(key: Key, glide := false) -> void:
	views.go(key, glide)


func look(pixels: Vector2) -> void:
	views.take_over()
	var speed := 0.0032 * camera.fov / 62.0
	camera.rotation.y += pixels.x * speed
	camera.rotation.x = clampf(camera.rotation.x + pixels.y * speed, -1.35, 1.35)


func zoom(by: float) -> void:
	views.take_over()
	camera.fov = clampf(camera.fov + by, 18.0, 82.0)


# ---------------------------------------------------------------- controls

func _definition(node: String) -> Dictionary:
	return cockpit.controls.get(node, {})


func _has(c: Dictionary, key: String) -> bool:
	return not (c.get(key, []) as Array).is_empty()


## How a left click works on this control: "pushpull", "switch", "half", "lever" or "press".
func gesture(node: String) -> String:
	var c := _definition(node)
	if _has(c, "push") or _has(c, "pull"):
		return "pushpull"
	if node.begins_with("LEVER_") and node != "LEVER_PARKINGBRAKE":
		return "lever"
	var states: Array = c.get("states", [])
	var spring: bool = not states.is_empty() and str(states[0].get("test", "")) == ""
	if _has(c, "press") or node.begins_with("LOCK_"):
		return "press"
	if spring or states.size() > 2:
		return "half"
	if states.size() == 2:
		return "switch"
	if _has(c, "cw") or _has(c, "ccw"):
		return "half"
	return "press"


func _turnable(node: String) -> bool:
	var c := _definition(node)
	return node.begins_with("LEVER_") or _has(c, "cw") or _has(c, "ccw") or not (c.get("states", []) as Array).is_empty()


## One notch of rotation or travel. Brightness knobs move in bigger steps.
func turn(node: String, up: bool) -> void:
	var c := _definition(node)
	var repeat := 5 if str(c.get("cw", [])).contains("POTENTIOMETER") else 1
	var action := "cw" if up else "ccw"
	for i in repeat:
		bridge.act(action, node)
	if gesture(node) == "pushpull":
		cockpit.spin(node, up)


func _half(node: String, at: Vector2) -> bool:
	var centre := camera.unproject_position(cockpit.world_position(node))
	if _definition(node).get("direction", "") == "Horizontal":
		return at.x >= centre.x
	return at.y <= centre.y


func _grab_start(node: String, button: int, at: Vector2) -> void:
	_grab = node
	_grab_button = button
	_grab_at = at
	_grab_dragged = 0.0
	_grab_held = false
	var hand := _hand(node)
	if hand != null:
		hand.grab(node)
		return
	if button == MOUSE_BUTTON_LEFT and gesture(node) == "press":
		cockpit.touch(node)
		bridge.act("down", node)
		_grab_held = true


## Thrust lever keys: F4 and F5 move both levers up and down; F6 and F7 move lever 1 or 2 up, down with Shift.
## A press moves the lever off wherever it is; holding the key slides it on until the next detent catches it.
const THROTTLE_KEY_DELAY := 0.28
const THROTTLE_KEY_REPEAT := 0.045
var _throttle_keys := {}


func _throttle_key(event: InputEventKey) -> bool:
	if event.meta_pressed or event.ctrl_pressed:
		return false
	var node := ""
	var up := not event.shift_pressed
	match event.keycode:
		KEY_F4:
			node = "LEVER_THROTTLE_BOTH"
			up = true
		KEY_F5:
			node = "LEVER_THROTTLE_BOTH"
			up = false
		KEY_F6:
			node = "LEVER_THROTTLE_1"
		KEY_F7:
			node = "LEVER_THROTTLE_2"
		_:
			return false
	if not event.echo:
		var way := "up" if up else "down"
		bridge.act("step_" + way, node)
		_throttle_keys[event.keycode] = {"node": node, "way": way, "wait": THROTTLE_KEY_DELAY}
	return true


func _hold_throttle_keys(delta: float) -> void:
	for key: int in _throttle_keys:
		var held: Dictionary = _throttle_keys[key]
		held["wait"] -= minf(delta, 0.1)
		while held["wait"] <= 0.0:
			bridge.act("slide_" + held["way"], held["node"])
			held["wait"] += THROTTLE_KEY_REPEAT


## The sliding windows are worked by the app itself, not by the simulator.
func _is_window(node: String) -> bool:
	return node.begins_with("WINDOW_")


## So are the tray tables.
func _is_tray(node: String) -> bool:
	return node.begins_with("TRAY_")


## What works a part that the app itself moves; null for everything the systems process looks after.
func _hand(node: String) -> Node:
	if node == "" or not cockpit.ok:
		return null
	if _is_window(node):
		return cockpit.windows
	if _is_tray(node):
		return cockpit.trays
	if cockpit.visors.works(node):
		return cockpit.visors
	if cockpit.flight.works(node):
		return cockpit.flight
	if cockpit.loose.works(node):
		return cockpit.loose
	return null


## The windows and trays wait for a real drag, since a trackpad click wobbles; a stick answers at once.
func _at_once(node: String) -> bool:
	return cockpit.flight.works(node)


func _is_throttle(node: String) -> bool:
	return node == "LEVER_THROTTLE_1" or node == "LEVER_THROTTLE_2"


func _grab_move(relative: Vector2) -> void:
	_grab_dragged += relative.length()
	var hand := _hand(_grab)
	if hand != null:
		# a trackpad click wobbles a little: only a real drag moves a window or a tray
		if _grab_dragged > 9.0 or _at_once(_grab):
			hand.drag(camera, _grab, relative)
		return
	if _grab_held and gesture(_grab) == "press" and not _turnable(_grab):
		return
	if not _turnable(_grab):
		return
	# dragging up or to the right counts as increasing; levers move the other way, like the real handle
	var along := relative.x - relative.y
	if gesture(_grab) == "lever":
		along = -relative.y if _grab == "LEVER_SPEEDBRAKE" or _grab == "LEVER_FLAPS" else -relative.y
	_pan += along / (6.0 if _is_throttle(_grab) else 22.0)
	while absf(_pan) >= 1.0:
		var up := _pan > 0.0
		if _is_throttle(_grab):
			bridge.act("drag_up" if up else "drag_down", _grab)
		else:
			turn(_grab, up)
		_pan -= signf(_pan)


func _grab_end(at: Vector2) -> void:
	var node := _grab
	_grab = ""
	_pan = 0.0
	var hand := _hand(node)
	if hand != null:
		hand.release(node, _grab_dragged <= 9.0)
		return
	if _is_throttle(node):
		bridge.act("rest", node)
	if _grab_held:
		bridge.act("up", node)
		return
	if _grab_dragged > 9.0:
		return
	var how := gesture(node)
	if _grab_button == MOUSE_BUTTON_RIGHT:
		if how == "pushpull":
			bridge.act("pull", node)
			cockpit.tug(node, true)
		elif _turnable(node):
			turn(node, false)
		return
	match how:
		"pushpull":
			bridge.act("push", node)
			cockpit.tug(node, false)
		"switch":
			bridge.act("flip", node)
		"half":
			turn(node, _half(node, at))
		_:
			bridge.act("down", node)
			bridge.act("up", node)


func _scroll(at: Vector2, steps: float) -> void:
	var node: String = cockpit.pick(camera, at) if cockpit.ok else ""
	var hand := _hand(node)
	if hand != null:
		hand.scroll(node, steps)
		return
	if node == "" or not _turnable(node):
		zoom(-steps * 2.0)
		return
	_pan += steps
	while absf(_pan) >= 1.0:
		if _is_throttle(node):
			for i in 2:
				bridge.act("drag_up" if _pan > 0.0 else "drag_down", node)
		else:
			turn(node, _pan > 0.0)
		_pan -= signf(_pan)


func _over_panel(at: Vector2) -> bool:
	return lesson.covers(at) or (instructor.visible and instructor.get_global_rect().has_point(at))


## A button or lever let go over the instructor panel must still be released.
func _input(event: InputEvent) -> void:
	if menu_open():
		return
	# arrow keys are followed before anything else sees them, so that no panel or text box can take them
	if event is InputEventKey and not event.echo:
		var as_meant := keys.translate(event)
		# a letter given to walking must not walk while it is being typed on the tablet
		if as_meant == event or not event.pressed or bridge.value("TRAINER_EFB_TYPING") < 0.5:
			Walk.note(as_meant)
	if event is InputEventKey and not event.pressed:
		_throttle_keys.erase(keys.original(event.keycode))
	if event is InputEventMouseButton and not event.pressed and _over_panel(event.position):
		_looking = false
		if _grab != "":
			_grab_end(event.position)


# ---------------------------------------------------------------- the EFB's glass and keyboard

func _tablet_send(type: String, extra: Dictionary = {}) -> void:
	var message := {"view": "EFB", "type": type, "x": _tablet_at.x, "y": _tablet_at.y}
	message.merge(extra)
	_tablet.put_packet(JSON.stringify(message).to_utf8_buffer())


## Mouse and scrolling over an EFB belong to the tablet. True if the event was used up there.
func _tablet_event(event: InputEvent) -> bool:
	if not cockpit.ok:
		return false
	if _tablet_held:
		if event is InputEventMouseMotion:
			_tablet_moved += event.relative.length()
			var at: Vector2 = cockpit.efb_point(camera, event.position)
			if at.x >= 0.0:
				_tablet_at = at
				_tablet_send("move")
			return true
		if event is InputEventMouseButton and not event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			_tablet_held = false
			# a trackpad click wobbles a little: the tablet should still see a click
			_tablet_send("up")
			return true
	var scrolled := 0.0
	if event is InputEventPanGesture:
		scrolled = event.delta.y * 40.0
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_UP:
		scrolled = -80.0
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
		scrolled = 80.0
	var press: bool = event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT
	if not press and scrolled == 0.0:
		return false
	if _grab != "":
		return false
	var point: Vector2 = cockpit.efb_point(camera, event.position)
	if point.x < 0.0:
		# a click elsewhere ends typing on the tablet
		if press and bridge.value("TRAINER_EFB_TYPING") > 0.5:
			_tablet_send("key", {"key": "Escape"})
		return false
	_tablet_at = point
	if press:
		_tablet_held = true
		_tablet_moved = 0.0
		_tablet_send("down")
	else:
		_tablet_send("wheel", {"delta": scrolled})
	return true


## While a box on the EFB has the cursor, the keyboard types there. True if the key went to the tablet.
func _tablet_key(event: InputEventKey) -> bool:
	if bridge.value("TRAINER_EFB_TYPING") < 0.5:
		return false
	var key := ""
	match event.keycode:
		KEY_ESCAPE:
			key = "Escape"
		KEY_ENTER, KEY_KP_ENTER:
			key = "Enter"
		KEY_BACKSPACE:
			key = "Backspace"
		_:
			if event.unicode >= 32 and not event.meta_pressed and not event.ctrl_pressed:
				key = String.chr(event.unicode)
	if key == "":
		return false
	_tablet_send("key", {"key": key})
	return true


func _unhandled_input(event: InputEvent) -> void:
	if menu_open():
		return
	# the lesson panel keeps its own scrolling and clicks
	if (event is InputEventGesture or (event is InputEventMouseButton and event.pressed)) and lesson.covers(event.position):
		return
	if event is InputEventKey and event.pressed and _tablet_key(event):
		return
	if _tablet_event(event):
		return
	if event is InputEventKey and event.pressed:
		if event.keycode == KEY_ESCAPE and not event.echo and menu != null:
			open_menu()
			return
		event = keys.translate(event)
	if event is InputEventKey and event.pressed and _throttle_key(event):
		return
	if event is InputEventMouseButton:
		match event.button_index:
			MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE:
				if event.pressed:
					if _grab != "":
						return
					var node: String = cockpit.pick(camera, event.position) if cockpit.ok else ""
					var button: int = event.button_index
					if button == MOUSE_BUTTON_LEFT and event.ctrl_pressed:
						button = MOUSE_BUTTON_RIGHT
					if button == MOUSE_BUTTON_MIDDLE:
						if node != "" and gesture(node) == "pushpull":
							bridge.act("push", node)
							cockpit.tug(node, false)
					elif node != "":
						_pan = 0.0
						_grab_start(node, button, event.position)
					else:
						_looking = true
				else:
					_looking = false
					if _grab != "":
						_grab_end(event.position)
			MOUSE_BUTTON_WHEEL_UP:
				if event.pressed:
					_scroll(event.position, 1.0)
			MOUSE_BUTTON_WHEEL_DOWN:
				if event.pressed:
					_scroll(event.position, -1.0)
	elif event is InputEventMouseMotion:
		if _grab != "":
			_grab_move(event.relative)
		elif _looking:
			look(event.relative)
	elif event is InputEventPanGesture:
		_scroll(event.position, -event.delta.y * 0.6)
	elif event is InputEventMagnifyGesture:
		views.take_over()
		camera.fov = clampf(camera.fov / event.factor, 18.0, 82.0)
	elif event is InputEventKey and event.pressed:
		_key(event)


func _key(event: InputEventKey) -> void:
	match event.keycode:
		KEY_LEFT when event.alt_pressed:
			look(Vector2(30, 0))
		KEY_RIGHT when event.alt_pressed:
			look(Vector2(-30, 0))
		KEY_UP when event.alt_pressed:
			look(Vector2(0, 30))
		KEY_DOWN when event.alt_pressed:
			look(Vector2(0, -30))
		KEY_EQUAL, KEY_PLUS:
			zoom(-3.0)
		KEY_MINUS:
			zoom(3.0)
	if event.echo:
		return
	if Views.LIST.has(event.keycode):
		set_view(event.keycode, true)
		return
	match event.keycode:
		KEY_H:
			if lesson.visible:
				lesson.toggle_fold()
			else:
				_steps.visible = not _steps.visible
		KEY_F1, KEY_SLASH:
			_help.visible = not _help.visible
		KEY_I:
			instructor.visible = not instructor.visible
		KEY_Q:
			world.set_quality(world.quality + 1)
			toast("Graphics: " + World.QUALITY[world.quality])
		KEY_M:
			toast("Sound off" if sound.toggle_mute() else "Sound on (%s)" % Sound.layout())
		KEY_L:
			world.set_time(world.time_of_day + 1)
			_apply_time()
			toast("Light: " + world.time_name())
		KEY_W:
			world.set_weather(world.weather + 1)
			_apply_time()
			toast("Weather: " + world.weather_name())
		KEY_T:
			var order := [0, 2, 1]
			_align = order[(order.find(_align) + 1) % order.size()]
			_align_chosen = true
			bridge.set_value("CONFIG_ADIRS_IR_ALIGN_TIME", _align)
			toast("ADIRS alignment: " + ALIGN[_align])
		KEY_R:
			if _reset_armed > 0.0:
				cold_and_dark()
			else:
				_reset_armed = 3.0
				toast("Press %s again to return to cold and dark" % keys.name_of(KEY_R))


func cold_and_dark() -> void:
	_reset_armed = 0.0
	_grab = ""
	bridge.restart()
	screens.restart()
	sound.reset()
	if cockpit.ok:
		cockpit.windows.reset()
		cockpit.trays.reset()
		cockpit.visors.reset()
		cockpit.flight.reset()
		cockpit.loose.reset()
	toast("Back to cold and dark")


func _notification(what: int) -> void:
	# never leave a button stuck when the window loses focus
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_throttle_keys.clear()
		Walk.release_all()
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and _grab != "":
		if _grab_held:
			bridge.act("up", _grab)
		if _hand(_grab) != null:
			_hand(_grab).release(_grab, false)
		_grab = ""
		_looking = false


func _process(delta: float) -> void:
	_hold_throttle_keys(delta)
	var wish := Vector3.ZERO if menu_open() else Walk.held()
	if wish != Vector3.ZERO or walk.velocity != Vector3.ZERO:
		views.take_over()
		walk.step(delta, wish)
	views.step(delta)
	var plan: float = bridge.value("TRAINER_DEP_SEQUENCE")
	if plan != _plan:
		_plan = plan
		if plan > 0.0:
			var said := "Flight plan loaded: aircraft moved to its departure"
			# the clouds follow the departure report: 1 clear, 2 scattered, 3 broken, 4 overcast, 0 not given
			var cloud := int(bridge.value("TRAINER_DEP_SKY"))
			# rain reported: 1 light, 2 moderate, 3 heavy
			var wet := int(bridge.value("TRAINER_DEP_RAIN"))
			if wet > 0:
				cloud = 4 + wet
			if cloud > 0:
				world.set_weather(cloud - 1)
				_apply_time()
				said += "\nSky from its weather report: " + world.weather_name()
			var long := cloud > 0
			if bridge.value("TRAINER_PLAN_OTHER_TYPE") > 0.5:
				said += ".\nThe plan is for another aircraft type: use its route only, not its weights or fuel."
				long = true
			toast(said)
			_toast_time = 9.0 if long else 5.0
	_toast_time -= delta
	_reset_armed -= delta
	_toast.visible = _toast_time > 0.0
	_toast.position = Vector2((get_viewport().get_visible_rect().size.x - _toast.size.x) / 2.0, 24)
	world.adapt(camera.rotation.x)
	# the tablet's own brightness (nits) and smudge level, as its page asked for them
	var nits: float = bridge.value("TRAINER_EFB_NITS")
	var smudge: float = bridge.value("TRAINER_EFB_SMUDGE")
	if cockpit.ok and (nits != _efb_nits or smudge != _efb_smudge):
		_efb_nits = nits
		_efb_smudge = smudge
		var gain: float = 1.0
		if nits > 0.5:
			gain = nits / 1800.0 if nits >= 1800.0 else 0.2 + 0.8 * (nits - 100.0) / 1700.0
		cockpit.efb_display(gain, [0.35, 0.0, 0.35, 0.8, 1.25][clampi(int(smudge), 0, 4)])
	_since_attention += delta
	if _since_attention >= 0.2 and cockpit.ok:
		_since_attention = 0.0
		screens.attend(cockpit.screen_attention(camera))
	if cockpit.ok and bridge.values.has("TRAINER_DU_PFD_L"):
		for screen: String in PICTURES:
			var on_it: Array = PICTURES[screen]
			cockpit.show_picture(screen, on_it[clampi(roundi(bridge.value("TRAINER_DU_" + screen)), 0, on_it.size() - 1)])
	var glass: float = world.now()["glass"]
	if bridge.connected and absf(bridge.value("GLASSCOCKPIT AUTOMATIC BRIGHTNESS") - glass) > 0.5:
		bridge.set_value("GLASSCOCKPIT AUTOMATIC BRIGHTNESS", glass)
	# the weather radar on the NDs rains where the sky does
	if bridge.connected and roundi(bridge.value("TRAINER_WEATHER")) != world.weather:
		bridge.set_value("TRAINER_WEATHER", world.weather)
	if _align_chosen and bridge.connected and bridge.value("CONFIG_ADIRS_IR_ALIGN_TIME") != _align:
		bridge.set_value("CONFIG_ADIRS_IR_ALIGN_TIME", _align)
	_update_hud()


func _update_hud() -> void:
	var state := "FlyByWire systems running" if bridge.connected else "Starting the systems..."
	if not cockpit.ok:
		state = "Cockpit model not found. Run setup.sh first."
	var rate := "    %d fps" % Engine.get_frames_per_second() if show_fps else ""
	_status.text = "%s%s    %s for help    Esc for menu" % [state, rate, keys.name_of(KEY_F1)]
	_status.visible = _steps.visible or show_fps
	var test_left: float = bridge.value("TRAINER_FWC_SELF_TEST_REMAINING")
	if test_left > 0.5:
		_status.text += "\nFlight warning computer power-up test: %d s" % test_left
	var steps := PackedStringArray(["First power-up (a starter guide, not the full procedure)"])
	var next_found := false
	for s in STEPS:
		var done: bool = absf(bridge.value(s[2]) - s[3]) < 0.5
		var mark := "done  " if done else "         "
		if not done and not next_found:
			mark = "next  "
			next_found = true
		steps.append(mark + s[1])
	_steps.text = "\n".join(steps)
	_steps.modulate.a = 0.0 if lesson.visible else 1.0
	if menu_open():
		return

	var mouse := get_viewport().get_mouse_position()
	_hover = _grab
	if _grab == "" and not _looking and cockpit.ok:
		_hover = "" if _over_panel(mouse) else cockpit.pick(camera, mouse)
	_tip.visible = _hover != "" and hints and not testing
	if _hover != "":
		_tip.text = describe(_hover)
		var at := mouse + Vector2(18, 14)
		var room := get_viewport().get_visible_rect().size - _tip.size - Vector2(8, 8)
		_tip.position = Vector2(minf(at.x, room.x), minf(at.y, room.y))
	var shape := Input.CURSOR_ARROW
	if _hover != "":
		shape = Input.CURSOR_POINTING_HAND
	Input.set_default_cursor_shape(shape)


## A readable name taken from the part's own name, plus how to work it.
func describe(node: String) -> String:
	if _hand(node) != null:
		return _hand(node).describe(node)
	if _definition(node).has("breaker"):
		return describe_breaker(_definition(node)["breaker"])
	var text := node.trim_prefix("A32NX_")
	for prefix: String in ["PUSH_", "SWITCH_", "KNOB_", "LEVER_"]:
		text = text.trim_prefix(prefix)
	if node.begins_with("LOCK_"):
		text = text.trim_prefix("LOCK_").trim_suffix("_MOUSE") + " guard"
	for pair: Array in [["OVHD_", "Overhead "], ["AUTOPILOT_", "FCU "], ["EXTLT_", "Exterior light "],
			["INTLT_", "Interior light "], ["ELEC_", "Elec "], ["_L", " (left)"], ["_R", " (right)"]]:
		if (pair[0] as String).begins_with("_"):
			if text.ends_with(pair[0]):
				text = text.trim_suffix(pair[0]) + pair[1]
		else:
			text = text.replace(pair[0], pair[1])
	text = text.replace("_", " ")
	var how := {"pushpull": "click push, right-click pull, scroll turn", "switch": "click to move",
		"half": "click either half, scroll or drag", "lever": "drag or scroll", "press": "click"}
	return "%s\n%s" % [text, how[gesture(node)]]


## A circuit breaker: its place, what the panel prints beside it, and what is lost with it.
func describe_breaker(b: Dictionary) -> String:
	var label: String = b["label"] if b["label"] != "" else "no label"
	var out := instructor.is_out(b["id"])
	var lines := PackedStringArray(["%s   %s   %s A" % [b["id"], label, String.num(b["amps"])]])
	lines.append("%s   %s" % ["OUT, click to push in" if out else "In, click to pull",
			"watched by the ECAM" if b["monitored"] else "not watched by the ECAM"])
	var line := ""
	for word: String in String(b["text"]).split(" "):
		if line.length() + word.length() > 58:
			lines.append(line)
			line = ""
		line += ("" if line == "" else " ") + word
	lines.append(line)
	if b["level"] == "none":
		lines.append("Not simulated: nothing else changes in the trainer.")
	if String(b["sources"]).contains("P:"):
		lines.append("Provisional: " + String(b["sources"]).split("P:")[1].split(";")[0] + ".")
	return "\n".join(lines)
