extends Node
## Automated check: works the real controls with mouse events, saves screenshots and a report, then quits.

var main: Node3D
var out := ""
var report := PackedStringArray()


# where the checks put the camera to work the controls: eye, aim, field of view (not the pilot's views)
const PLACES := {
	"captain": [Vector3(0.57, 2.12, 10.98), Vector3(0.36, 1.68, 11.86), 62.0],
	"overhead": [Vector3(0.16, 2.02, 10.72), Vector3(-0.02, 2.47, 11.19), 52.0],
	"pedestal": [Vector3(0.30, 2.08, 10.95), Vector3(0.0, 1.22, 11.45), 52.0],
	"first-officer": [Vector3(-0.57, 2.12, 10.98), Vector3(-0.36, 1.68, 11.86), 62.0],
	"pfd": [Vector3(0.52, 2.0, 11.25), Vector3(0.52, 1.66, 11.95), 34.0],
	"fcu": [Vector3(0.12, 2.05, 11.2), Vector3(0.0, 1.93, 11.8), 40.0],
	"ecam": [Vector3(0.0, 1.73, 11.22), Vector3(-0.014, 1.54, 11.86), 36.0],
	"nd": [Vector3(0.39, 1.98, 11.27), Vector3(0.388, 1.63, 11.885), 34.0],
}
var _efb_side := "L"
var _tap: AudioEffectCapture
var _heard := PackedByteArray()


func run(owner_scene: Node3D, folder: String) -> void:
	main = owner_scene
	main.testing = true
	out = folder
	DirAccess.make_dir_recursive_absolute(out)
	if not main.sound.muted:
		main.sound.toggle_mute()    # the check runs in silence; sounds are still counted
	# a window that is covered by another is not drawn: no pictures, and a meaningless frame rate
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_ALWAYS_ON_TOP, true)
	DisplayServer.window_move_to_foreground()
	if out.ends_with("window"):
		_window()
		return
	if out.ends_with("tray"):
		_tray()
		return
	if out.ends_with("weather"):
		_weather()
		return
	if out.ends_with("views"):
		_views()
		return
	if out.ends_with("walk"):
		_walk()
		return
	if out.ends_with("fcu"):
		_fcu_and_sound()
		return
	if out.ends_with("bench"):
		_bench()
		return
	if out.ends_with("fmgs"):
		_fmgs()
		return
	if out.ends_with("radio"):
		_radio()
		return
	if out.ends_with("master"):
		_master()
		return
	if out.ends_with("stick"):
		_sticks()
		return
	if out.ends_with("look"):
		_look()
		return
	if out.ends_with("fws"):
		_fws()
		return
	if out.ends_with("ecam"):
		_ecam()
		return
	if out.ends_with("perf"):
		_perf()
		return
	_run()


## Radio tuning and the navigation display's own selectors: beacon pointers, VOR and ILS pages, the five symbol keys.
func _radio() -> void:
	await _wait(8.0)
	var bridge: Node = main.bridge
	for n: String in ["EFIS_L_ND_MODE", "EFIS_L_ND_RANGE", "EFIS_L_NAVAID_1_MODE", "EFIS_L_NAVAID_2_MODE",
			"EFIS_L_OPTION", "NAV ACTIVE FREQUENCY:1", "NAV ACTIVE FREQUENCY:2", "NAV ACTIVE FREQUENCY:3"]:
		bridge.send("sub " + n)
	main._align = 1
	main._align_chosen = true
	_place("overhead")
	await _wait(1.0)
	for node: String in ["PUSH_OVHD_ELEC_BAT1", "PUSH_OVHD_ELEC_BAT2", "PUSH_OVHD_ELEC_EXTPWR"]:
		await _click(node)
	await _wait(2.0)
	for n in [1, 2, 3]:
		await _click("KNOB_OVHD_ADIRS_%d" % n, 0.1, Vector2(7, 0))
	await _wait(60.0)
	_place("mcdu")
	await _wait(1.0)
	await _mcdu("L", ["MENU", "L1"], 3.0)
	await _mcdu("L", ["RAD"], 3.0)
	await _shot("radio-01-mcdu-tuned-by-itself")
	bridge.act("cw", "A32NX_SWITCH_AUTOPILOT_ADF1_L")
	await _wait(0.4)
	bridge.act("ccw", "A32NX_SWITCH_AUTOPILOT_ADF2_L")
	await _wait(4.0)
	_vars(["EFIS_L_NAVAID_1_MODE", "EFIS_L_NAVAID_2_MODE", "EFIS_L_ND_MODE", "EFIS_L_ND_RANGE",
			"NAV ACTIVE FREQUENCY:1", "NAV ACTIVE FREQUENCY:2"])
	_place("nd")
	await _shot("radio-02-nd-arc-pointers")
	_place("mcdu")
	await _wait(0.5)
	await _mcdu("L", ["D", "O", "L"], 0.6)
	await _mcdu("L", ["L1"], 5.0)
	await _shot("radio-03-mcdu-vor-typed")
	await _mcdu("L", ["L", "J", "B"], 0.6)
	await _mcdu("L", ["L3"], 5.0)
	await _shot("radio-04-mcdu-ils-typed")
	_vars(["NAV ACTIVE FREQUENCY:1", "NAV ACTIVE FREQUENCY:3"])
	for step in 2:
		bridge.act("ccw", "A32NX_KNOB_AUTOPILOT_ROSE_L")
		await _wait(0.5)
	_place("nd")
	await _wait(4.0)
	_vars(["EFIS_L_ND_MODE"])
	await _shot("radio-05-nd-rose-vor")
	bridge.act("ccw", "A32NX_KNOB_AUTOPILOT_ROSE_L")
	await _wait(4.0)
	_vars(["EFIS_L_ND_MODE"])
	await _shot("radio-06-nd-rose-ils")
	bridge.act("down", "A32NX_PUSH_AUTOPILOT_LS_L")
	await _wait(0.2)
	bridge.act("up", "A32NX_PUSH_AUTOPILOT_LS_L")
	_place("pfd")
	await _wait(3.0)
	await _shot("radio-07-pfd-landing-system")
	for step in 3:
		bridge.act("cw", "A32NX_KNOB_AUTOPILOT_ROSE_L")
		await _wait(0.5)
	bridge.act("cw", "A32NX_KNOB_AUTOPILOT_L1")
	await _wait(0.5)
	bridge.act("cw", "A32NX_KNOB_AUTOPILOT_L1")
	_place("nd")
	await _wait(4.0)
	_vars(["EFIS_L_ND_MODE", "EFIS_L_ND_RANGE"])
	await _shot("radio-08-nd-arc-plain")
	var number := 9
	for option: String in ["CSTR", "WPT", "VORD", "NDB", "ARPT"]:
		bridge.act("down", "A32NX_PUSH_AUTOPILOT_%s_L" % option)
		await _wait(0.2)
		bridge.act("up", "A32NX_PUSH_AUTOPILOT_%s_L" % option)
		await _wait(6.0)
		_vars(["EFIS_L_OPTION"])
		await _shot("radio-%02d-nd-%s" % [number, option.to_lower()])
		number += 1
	_place("fcu")
	await _shot("radio-14-fcu-lights")
	_note("finished")
	get_tree().quit()


## A warning already there while a warning computer is starting must still light MASTER WARN once it is up.
func _master() -> void:
	await _wait(8.0)
	for n: String in ["MASTER_WARNING", "FWC_1_HEALTHY", "FWC_2_HEALTHY", "TRAINER_FWC_SELF_TEST_REMAINING"]:
		main.bridge.send("sub " + n)
	_place("overhead")
	await _wait(1.0)
	for node: String in ["PUSH_OVHD_ELEC_BAT1", "PUSH_OVHD_ELEC_BAT2", "PUSH_OVHD_ELEC_EXTPWR"]:
		await _click(node)
	await _wait(20.0)
	main.bridge.act("down", "PUSH_FIRE_APU_TEST")    # held from before the computers are up
	await _wait(25.0)
	_master_state("test held, computers still testing")
	await _wait(20.0)
	_master_state("test held since before the computers came up")
	var light: Vector3 = main.cockpit.world_position("A32NX_PUSH_WARN_L")
	main.camera.position = light + Vector3(0.0, 0.1, -0.45)
	main.camera.look_at(light + Vector3(0.0, -0.012, 0.0), Vector3.UP)
	main.camera.fov = 12.0
	await _shot("master-held-through-start-up")
	main.bridge.act("up", "PUSH_FIRE_APU_TEST")
	await _wait(2.0)
	_master_state("released")
	main.bridge.act("down", "PUSH_FIRE_APU_TEST")
	await _wait(2.0)
	_master_state("pressed again")
	main.bridge.act("up", "PUSH_FIRE_APU_TEST")
	_note("finished")
	get_tree().quit()


func _master_state(label: String) -> void:
	_note(label + ":")
	_vars(["MASTER_WARNING", "FWC_1_HEALTHY", "FWC_2_HEALTHY", "TRAINER_FWC_SELF_TEST_REMAINING"])
	for side: String in ["L", "R"]:
		var levels := PackedStringArray()
		for end: String in ["", "_SEQ1", "_SEQ2"]:
			levels.append("%.2f" % main.cockpit.light_level("A32NX_PUSH_WARN_%s%s" % [side, end]))
		_note("  master warning %s: %s" % [side, ", ".join(levels)])


## Close pictures of both sidesticks, from above and from each pilot's side, in daylight.
func _sticks() -> void:
	await _wait(8.0)
	while main.world.time_name() != "day":
		_press_key(KEY_L)
		await _wait(0.5)
	for side: String in ["LEFT", "RIGHT"]:
		var inboard := -1.0 if side == "LEFT" else 1.0    # the captain's side is towards +x
		var views := {"above": Vector3(inboard * 0.08, 0.5, -0.12), "seat": Vector3(inboard * 0.3, 0.4, -0.28),
				"ahead": Vector3(inboard * 0.12, 0.24, 0.42), "low": Vector3(inboard * 0.38, 0.14, 0.06)}
		for v: String in views:
			_look_at_part("YOKE_%s" % side, views[v], 42.0)
			await _shot("stick-%s-%s" % [side.to_lower(), v])
		_note("stick %s at %s, button at %s, base at %s" % [side, main.cockpit.world_position("YOKE_%s" % side),
				main.cockpit.world_position("PUSH_YOKE_%s" % side), main.cockpit.world_position("YOKE_%s_LEATHER" % side)])
	_note("finished")
	get_tree().quit()


## Flight management, navigation displays, the tablet, the light outside, and that displays leave no trails.
func _fmgs() -> void:
	await _wait(8.0)
	var bridge: Node = main.bridge
	for n: String in ["TRAINER_DEP_SEQUENCE", "TRAINER_PLAN_OTHER_TYPE", "TRAINER_DEP_LAT", "TRAINER_DEP_LON",
			"TRAINER_DEP_HDG", "TRAINER_EFB_TYPING", "PLANE LATITUDE", "PLANE HEADING DEGREES MAGNETIC",
			"EFIS_L_ND_MODE", "EFIS_L_ND_RANGE", "EFB_BRIGHTNESS", "GEAR_LEVER_POSITION_REQUEST"]:
		bridge.send("sub " + n)
	main._align = 1
	main._align_chosen = true
	_place("captain")
	await _shot("fmgs-01-opening-golden-hour")
	_place("overhead")
	await _wait(1.0)
	for node: String in ["PUSH_OVHD_ELEC_BAT1", "PUSH_OVHD_ELEC_BAT2", "PUSH_OVHD_ELEC_EXTPWR"]:
		await _click(node)
	await _wait(2.0)
	for n in [1, 2, 3]:
		await _click("KNOB_OVHD_ADIRS_%d" % n, 0.1, Vector2(7, 0))
	await _shot("fmgs-02-overhead")
	await _wait(60.0)
	_place("mcdu")
	await _wait(1.0)
	await _mcdu("L", ["MENU", "L1"], 3.0)
	await _mcdu("L", ["INIT"], 1.5)
	await _shot("fmgs-03-mcdu-init")
	await _mcdu("L", ["R2"], 25.0)
	_note("after INIT REQUEST (live from SimBrief):")
	_vars(["TRAINER_DEP_SEQUENCE", "TRAINER_PLAN_OTHER_TYPE", "TRAINER_DEP_LAT", "TRAINER_DEP_LON", "TRAINER_DEP_HDG",
			"PLANE LATITUDE", "PLANE HEADING DEGREES MAGNETIC"])
	await _shot("fmgs-04-mcdu-init-filled")
	await _mcdu("R", ["MENU", "L1"], 3.0)
	await _mcdu("L", ["FPLN"], 2.0)
	await _mcdu("R", ["PERF"], 2.0)
	await _shot("fmgs-05-two-mcdus-two-pages")
	await _mcdu("L", ["Z", "Z", "Z"], 0.8)
	await _shot("fmgs-06-scratchpad-left-only")
	await _mcdu("L", ["CLR", "CLR", "CLR"], 0.8)
	_place("nd")
	await _wait(2.0)
	await _shot("fmgs-07-nd-arc")
	bridge.act("cw", "A32NX_KNOB_AUTOPILOT_L1")
	await _wait(0.5)
	bridge.act("cw", "A32NX_KNOB_AUTOPILOT_L1")
	await _wait(3.0)
	_vars(["EFIS_L_ND_RANGE"])
	await _shot("fmgs-08-nd-wider-range")
	bridge.act("ccw", "A32NX_KNOB_AUTOPILOT_ROSE_L")
	await _wait(3.0)
	_vars(["EFIS_L_ND_MODE"])
	await _shot("fmgs-09-nd-rose-nav")
	bridge.act("cw", "A32NX_KNOB_AUTOPILOT_ROSE_L")
	await _wait(0.4)
	bridge.act("cw", "A32NX_KNOB_AUTOPILOT_ROSE_L")
	await _wait(3.0)
	_vars(["EFIS_L_ND_MODE"])
	await _shot("fmgs-10-nd-plan")
	bridge.act("ccw", "A32NX_KNOB_AUTOPILOT_ROSE_L")
	# the tablet, worked with the mouse on its glass
	_place_efb("L")
	await _wait(1.5)
	await _shot("fmgs-11-efb-before")
	await _tablet_click(Vector2(715, 500), 8.0)
	await _shot("fmgs-12-efb-on")
	await _tablet_click(Vector2(440, 565), 12.0)
	await _shot("fmgs-13-efb-import")
	await _tablet_click(Vector2(64, 944), 2.0)
	await _tablet_click(Vector2(700, 472), 2.0)
	await _tablet_click(Vector2(1157, 242), 1.0)
	_note("typing box chosen on the tablet:")
	_vars(["TRAINER_EFB_TYPING"])
	# type a figure and rub it out again, straight at the tablet, to tell a dead box from a silent one
	main._tablet_send("key", {"key": "1"})
	await _wait(1.5)
	await _shot("fmgs-14b-efb-typed")
	main._tablet_send("key", {"key": "Backspace"})
	await _wait(0.5)
	await _shot("fmgs-14-efb-simbrief-id")
	_press_key(KEY_ESCAPE)
	await _wait(1.0)
	_vars(["TRAINER_EFB_TYPING", "EFB_BRIGHTNESS"])
	await _tablet_click(Vector2(64, 190), 2.0)
	_place_efb("R")
	await _wait(1.5)
	await _shot("fmgs-15-efb-first-officer")
	# no trails: the first picture after a page change must already be clean
	_place("ecam")
	await _wait(2.0)
	for page: String in ["PUSH_ECAM_ENG", "PUSH_ECAM_HYD"]:
		var seen: int = main.screens.frames["ECAM_SD"]
		bridge.act("down", page)
		await _wait(0.2)
		bridge.act("up", page)
		for i in 240:
			if main.screens.frames["ECAM_SD"] != seen:
				break
			await get_tree().process_frame
		await _wait(0.4)
		await get_tree().process_frame
		await get_tree().process_frame
		await _grab_picture("fmgs-16-%s-first" % page.trim_prefix("PUSH_ECAM_"))
		await _wait(2.0)
		await _grab_picture("fmgs-16-%s-later" % page.trim_prefix("PUSH_ECAM_"))
	# gear lever and sidesticks
	_look_at_part("LEVER_LANDINGGEAR", Vector3(0.3, 0.12, -0.42), 38.0)
	await _shot("fmgs-17-gear-lever")
	_vars(["GEAR_LEVER_POSITION_REQUEST"])
	_look_at_part("YOKE_LEFT", Vector3(-0.3, 0.4, -0.28), 42.0)
	await _shot("fmgs-18-sidestick-captain")
	_look_at_part("YOKE_RIGHT", Vector3(0.3, 0.4, -0.28), 42.0)
	await _shot("fmgs-19-sidestick-first-officer")
	# the sidesticks in plain daylight
	while main.world.time_name() != "day":
		_press_key(KEY_L)
		await _wait(0.5)
	_look_at_part("YOKE_LEFT", Vector3(-0.3, 0.4, -0.28), 42.0)
	await _shot("fmgs-18d-sidestick-captain-day")
	_look_at_part("YOKE_RIGHT", Vector3(0.3, 0.4, -0.28), 42.0)
	await _shot("fmgs-19d-sidestick-first-officer-day")
	while main.world.time_name() != "golden hour":
		_press_key(KEY_L)
		await _wait(0.5)
	# the four kinds of light
	for round in 4:
		_place("captain")
		await _wait(3.0)
		var name: String = main.world.time_name().replace(" ", "-")
		var drawn := Engine.get_frames_drawn()
		await _wait(6.0)
		_note("%s captain view: %.0f fps" % [name, (Engine.get_frames_drawn() - drawn) / 6.0])
		await _shot("light-%s-captain" % name)
		_place("ecam")
		await _shot("light-%s-ecam" % name)
		_place("overhead")
		await _shot("light-%s-overhead" % name)
		main.camera.position = Vector3(0.78, 2.2, 10.95)
		main.camera.look_at(Vector3(-0.1, 1.82, 11.82), Vector3.UP)
		main.camera.fov = 58.0
		await _shot("light-%s-wide" % name)
		_press_key(KEY_L)
		await _wait(1.0)
	for screen: String in ["PFD_L", "PFD_R", "ND_L", "ND_R", "MCDU_L", "MCDU_R", "EFB", "ECAM_EWD", "ECAM_SD"]:
		_note("screen %s pictures %d" % [screen, main.screens.frames[screen]])
	_note("finished")
	get_tree().quit()


func _press_key(code: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	get_viewport().push_input(event, true)


func _mcdu(side: String, keys: Array, settle: float) -> void:
	for key: String in keys:
		var node := "PUSH_MCDU%s_%s" % [side, key]
		main.bridge.act("down", node)
		await _wait(0.2)
		main.bridge.act("up", node)
		await _wait(settle)


## A click at a place on the picture of the EFB being looked at.
func _tablet_click(at: Vector2, settle: float) -> void:
	var mesh: MeshInstance3D = main.cockpit._nodes["SCREEN_EFB_" + _efb_side]
	var box := mesh.mesh.get_aabb()
	var local := Vector3(box.position.x + at.y / 1000.0 * box.size.x, box.end.y - at.x / 1430.0 * box.size.y,
			box.get_center().z)
	var point: Vector2 = main.camera.unproject_position(mesh.global_transform * local)
	var found: Vector2 = main.cockpit.efb_point(main.camera, point)
	if found.distance_to(at) > 8.0:
		_note("tablet point %s read as %s" % [at, found])
	_mouse(point, true, MOUSE_BUTTON_LEFT)
	await _wait(0.2)
	_mouse(point, false, MOUSE_BUTTON_LEFT)
	await _wait(settle)


func _place(name: String) -> void:
	main.views.take_over()
	if name == "mcdu":
		var middle: Vector3 = main.cockpit.world_position("SCREEN_MCDUL").lerp(
				main.cockpit.world_position("SCREEN_MCDUR"), 0.5)
		main.camera.position = middle + Vector3(0.0, 0.52, -0.36)
		main.camera.look_at(middle + Vector3(0.0, -0.03, -0.02), Vector3.UP)
		main.camera.fov = 44.0
		return
	var place: Array = PLACES[name]
	main.camera.position = place[0]
	main.camera.look_at(place[1], Vector3.UP)
	main.camera.fov = place[2]


func _place_efb(side: String) -> void:
	main.views.take_over()
	_efb_side = side
	var screen := "SCREEN_EFB_" + side
	var centre: Vector3 = main.cockpit.world_position(screen)
	main.camera.position = centre + main.cockpit.screen_normal(screen) * 0.34
	main.camera.look_at(centre, Vector3.UP)
	main.camera.fov = 44.0


## Rain, the wiper selectors and the aircraft's outside lights, worked as the pilot works them.
func _weather() -> void:
	var bridge: Node = main.bridge
	if OS.has_environment("VIEWS_FAST"):
		main.world.set_quality(2)
		main.get_viewport().scaling_3d_scale = float(OS.get_environment("VIEWS_FAST"))
	await _wait(8.0)
	var failed := [0]
	var check := func(what: String, good: bool, seen: String) -> void:
		_note("%s  %s (%s)" % ["ok  " if good else "FAIL", what, seen])
		if not good:
			failed[0] += 1
	# the list of running sounds gives each name with its level after it
	var running := func(event: String) -> bool:
		return Array(main.sound.playing()).any(func(s: String) -> bool: return s.begins_with(event + " "))
	# cold and dark: a wiper selector moves, the blade stays
	var left := "HANDLING_Switch_Wiper_left"
	_look_at_part(left, Vector3(0.0, -0.24, -0.2), 40.0)
	await _wait(0.5)
	await _click(left, 0.15, Vector2(5, 0))
	await _wait(1.5)
	check.call("no current, no sweep", main.rain.blades()[0] == 0.0 and not main.sound.started.has("wiper_slowL"),
			"blade %.2f, selector %.0f" % [main.rain.blades()[0], bridge.value("CIRCUIT POWER SETTING:77")])
	await _click(left, 0.15, Vector2(-5, 0))
	await _wait(0.5)
	for n: String in ["PUSH_OVHD_ELEC_BAT1", "PUSH_OVHD_ELEC_BAT2", "PUSH_OVHD_ELEC_EXTPWR"]:
		bridge.act("down", n)
		await _wait(0.3)
		bridge.act("up", n)
		await _wait(0.6)
	await _wait(12.0)
	check.call("no parking thump when current arrives", not main.sound.started.has("wiper_parkL"),
			str(main.sound.started.keys().filter(func(k: String) -> bool: return k.begins_with("wiper"))))
	main.world.set_weather(5)
	main._apply_time()
	await _wait(5.0)
	check.call("rain reaches the systems", absf(bridge.value("AMBIENT PRECIP RATE") - 6.0) < 0.1
			and bridge.value("AMBIENT PRECIP STATE") > 3.5, "rate %.1f state %.0f" % [bridge.value("AMBIENT PRECIP RATE"),
			bridge.value("AMBIENT PRECIP STATE")])
	check.call("rain is heard", running.call("ModerateRainL") and running.call("LightRainR"),
			str(main.sound.playing()))
	for side: Array in [[left, 0, 77, "L"], ["HANDLING_Switch_Wiper_right", 1, 80, "R"]]:
		var node: String = side[0]
		var blade: int = side[1]
		_look_at_part(node, Vector3(0.0, -0.24, -0.2), 40.0)
		await _wait(0.5)
		await _click(node, 0.15, Vector2(5, 0))
		var far := 0.0
		for i in 45:
			await _wait(0.07)
			far = maxf(far, main.rain.blades()[blade])
		check.call("slow sweep " + side[3], far > 0.8 and main.sound.started.has("wiper_slow" + side[3]),
				"reached %.2f, setting %.0f" % [far, bridge.value("CIRCUIT POWER SETTING:%d" % side[2])])
		await _click(node, 0.15, Vector2(5, 0))
		await _wait(1.5)
		check.call("fast sweep " + side[3], bridge.value("CIRCUIT POWER SETTING:%d" % side[2]) > 87.0
				and main.sound.started.has("wiper_fast" + side[3]),
				"setting %.0f" % bridge.value("CIRCUIT POWER SETTING:%d" % side[2]))
		await _click(node, 0.15, Vector2(-5, 0))
		await _click(node, 0.15, Vector2(-5, 0))
		await _wait(2.0)
		# a stroke under way is finished first
		for i in 60:
			if main.rain.blades()[blade] > 0.0:
				await get_tree().process_frame
		check.call("parks " + side[3], main.rain.blades()[blade] == 0.0 and main.sound.started.has("wiper_park" + side[3])
				and not running.call("wiper_slow" + side[3]), "blade %.2f" % main.rain.blades()[blade])
	_place("captain")
	await _shot("rain")
	main.world.set_weather(1)
	main._apply_time()
	await _wait(5.0)
	check.call("dry again", bridge.value("AMBIENT PRECIP RATE") < 0.01 and not running.call("LightRainL"),
			str(main.sound.playing()))
	# outside lights
	var levels := func() -> Dictionary: return main.exterior.levels
	check.call("lights off at the start", levels.call()["nose"] == 0.0 and levels.call()["landing"] == Vector2.ZERO
			and levels.call()["turnoff"] == 0.0 and levels.call()["strobe"] == 0.0, str(levels.call()))
	bridge.act("cw", "SWITCH_OVHD_EXTLT_NOSE")
	await _wait(1.0)
	check.call("taxi light", levels.call()["nose"] == 1.0, str(levels.call()["nose"]))
	bridge.act("cw", "SWITCH_OVHD_EXTLT_NOSE")
	for node: String in ["SWITCH_OVHD_EXTLT_LANDL", "SWITCH_OVHD_EXTLT_LANDR"]:
		bridge.act("cw", node)
		await _wait(0.4)
		bridge.act("cw", node)
	bridge.act("flip", "SWITCH_OVHD_EXTLT_RWY")
	bridge.act("flip", "SWITCH_OVHD_EXTLT_WING")
	bridge.act("flip", "SWITCH_OVHD_EXTLT_BEACON")
	await _wait(1.0)
	var beacon := 0.0
	var started := Time.get_ticks_msec()
	while Time.get_ticks_msec() - started < 3000:    # long enough for at least one flash at any frame rate
		await get_tree().process_frame
		beacon = maxf(beacon, levels.call()["beacon"])
	check.call("take-off, landing, turn-off, wing and beacon", levels.call()["nose"] == 2.0
			and levels.call()["landing"] == Vector2.ONE and levels.call()["turnoff"] == 1.0
			and levels.call()["wing"] == 1.0 and beacon > 0.2, "%s, brightest flash %.2f" % [levels.call(), beacon])
	await _shot("lights")
	_note("weather checks finished, failed: %d" % failed[0])
	get_tree().quit()


## The number keys: each must move (not jump) to its view in under 0.6 s, keep its panel on screen and pass
## through no part of the cockpit on the way. Pictures of every view and of some moments between two views.
func _views() -> void:
	# for a machine that draws in software: smaller 3D picture, same framing
	if OS.has_environment("VIEWS_FAST"):
		main.world.set_quality(2)
		main.get_viewport().scaling_3d_scale = float(OS.get_environment("VIEWS_FAST"))
	await _wait(8.0)
	var camera: Camera3D = main.camera
	var space: PhysicsDirectSpaceState3D = main.cockpit.get_world_3d().direct_space_state
	var keys: Array = main.views.LIST.keys()
	_note("views %d, window %s" % [keys.size(), main.get_viewport().get_visible_rect().size])
	for n: String in ["PUSH_OVHD_ELEC_BAT1", "PUSH_OVHD_ELEC_BAT2", "PUSH_OVHD_ELEC_EXTPWR"]:
		main.bridge.act("down", n)
		await _wait(0.3)
		main.bridge.act("up", n)
		await _wait(0.5)
	await _wait(float(OS.get_environment("VIEWS_SETTLE")) if OS.has_environment("VIEWS_SETTLE") else 40.0)
	for key: int in keys:
		_press_key(key as Key)
		await get_tree().process_frame
		while main.views.moving():
			await get_tree().process_frame
		var to: Dictionary = main.views.pose(key)
		var view: Dictionary = main.views.LIST[key]
		var off: float = camera.position.distance_to(to["eye"])
		var inside := 0
		var points: Array = view.get("points", []).duplicate()
		for part: String in view.get("parts", []):
			points.append_array(main.cockpit.corners(part))
		var picture: Rect2 = main.get_viewport().get_visible_rect()
		for p: Vector3 in points:
			if not camera.is_position_behind(p) and picture.has_point(camera.unproject_position(p)):
				inside += 1
		_note("view %s: arrived within %.4f m, still moving %s, %d of %d corners on screen, fov %.1f" % [view["name"],
				off, main.views.moving(), inside, points.size(), camera.fov])
		await _shot("view-%d" % (keys.find(key) + 1))
	# every journey from one view to another, stepped finely: the eye must not cross anything solid
	var through := 0
	var jumps := 0
	var sharpest := 0.0      # the largest share of a journey covered in a single frame
	for a: int in keys:
		for b: int in keys:
			if a == b:
				continue
			main.set_view(a as Key)
			main.set_view(b as Key, true)
			var before: Vector3 = camera.position
			var steps := 0
			var legs := PackedFloat32Array()
			while main.views.moving() and steps < 200:
				main.views.step(1.0 / 60.0)
				steps += 1
				var query := PhysicsRayQueryParameters3D.create(before, camera.position)
				var hit := space.intersect_ray(query)
				if not hit.is_empty() and (hit["collider"] as Node).get_parent().is_visible_in_tree() \
						and not (hit["collider"] as Node).has_meta("click_only"):
					through += 1
					_note("  %s to %s passes through %s" % [main.views.LIST[a]["name"], main.views.LIST[b]["name"],
							(hit["collider"] as Node).get_parent().name])
				legs.append(before.distance_to(camera.position))
				before = camera.position
			# smooth: it starts and ends gently, and no frame takes a leap out of proportion to the whole way
			var way := 0.0
			for leg in legs:
				way += leg
			if way > 0.05:
				for k in legs.size():
					sharpest = maxf(sharpest, legs[k] / way)
					if legs[k] / way > 0.2 or (k > 0 and absf(legs[k] - legs[k - 1]) / way > 0.09):
						jumps += 1
				if legs[legs.size() - 1] / way > 0.03:
					jumps += 1
			# at 60 frames a second: 0.3 to 0.55 s
			if steps < 17 or steps > 34:
				_note("  %s to %s took %d frames" % [main.views.LIST[a]["name"], main.views.LIST[b]["name"], steps])
	_note("journeys checked %d, passing through parts %d, jumps %d, most of a way in one frame %.0f%%" % [
			keys.size() * (keys.size() - 1), through, jumps, sharpest * 100.0])
	# moments on the way, for the eye to judge
	for pair: Array in [[KEY_1, KEY_2, "seat-to-seat"], [KEY_1, KEY_3, "seat-to-overhead"],
			[KEY_3, KEY_8, "overhead-to-console"], [KEY_9, KEY_0, "efb-to-efb"]]:
		main.set_view(pair[0])
		main.set_view(pair[1], true)
		var total := 0
		while main.views.moving():
			main.views.step(1.0 / 60.0)
			total += 1
		main.set_view(pair[0])
		main.set_view(pair[1], true)
		main.set_process(false)
		var done := 0
		for part in [1, 2, 3]:
			while done < total * part / 4:
				main.views.step(1.0 / 60.0)
				done += 1
			await get_tree().process_frame
			await _shot_now("between-%s-%d" % [pair[2], part])
		main.set_process(true)
		while main.views.moving():
			await get_tree().process_frame
	# a second key pressed on the way turns the head from where it is, and a drag takes it over
	main.set_view(KEY_4)
	_press_key(KEY_0)
	await _wait(0.15)
	var midway: Vector3 = camera.position
	_press_key(KEY_7)
	await get_tree().process_frame
	await get_tree().process_frame
	_note("second key on the way: eye moved %.3f m in two frames, heading for %s" % [midway.distance_to(camera.position),
			main.views.LIST[main.views.current]["name"]])
	await _wait(1.0)
	_press_key(KEY_1)
	await _wait(0.15)
	main.look(Vector2(20, 0))
	var held: Vector3 = camera.position
	await _wait(0.6)
	_note("dragging on the way: eye stayed within %.4f m" % held.distance_to(camera.position))
	_note("finished")
	get_tree().quit()


func _look_at_part(node: String, offset: Vector3, fov: float) -> void:
	var centre: Vector3 = main.cockpit.world_position(node)
	main.camera.position = centre + offset
	main.camera.look_at(centre, Vector3.UP)
	main.camera.fov = fov


func _grab_picture(name: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out.path_join(name + ".png"))


## Where the time goes: the same powered cockpit with one thing at a time switched off.
func _bench() -> void:
	await _wait(8.0)
	main._align = 1
	main._align_chosen = true
	_place("overhead")
	await _wait(1.0)
	for node: String in ["PUSH_OVHD_ELEC_BAT1", "PUSH_OVHD_ELEC_BAT2", "PUSH_OVHD_ELEC_EXTPWR"]:
		await _click(node)
	for n in [1, 2, 3]:
		await _click("KNOB_OVHD_ADIRS_%d" % n, 0.1, Vector2(7, 0))
	await _wait(60.0)
	_place("captain")
	var port: Viewport = get_viewport()
	var env: Environment = main.world.environment
	await _measure("as it is")
	await _measure("as it is, again")
	main.screens.hold(true)
	await _measure("helper running, no pictures taken")
	main.screens.hold(false)
	for left_out: String in ["EFB", "EFB,ND_L,ND_R", "EFB,ND_L,ND_R,FMGC", "EFB,ND_L,ND_R,FMGC,PFD_L,PFD_R,ECAM_EWD,ECAM_SD"]:
		main.screens.skip = left_out
		main.screens.restart()
		await _wait(25.0)
		await _measure("without " + left_out)
		main.screens.hold(true)
		await _measure("without " + left_out + ", no pictures taken")
		main.screens.hold(false)
	_note("finished")
	get_tree().quit()


func _measure(label: String) -> void:
	await _wait(3.0)
	var drawn := Engine.get_frames_drawn()
	var from := Time.get_ticks_msec()
	await _wait(7.0)
	var seconds := (Time.get_ticks_msec() - from) / 1000.0
	var counts := PackedStringArray()
	for screen: String in ["PFD_L", "ND_L", "ECAM_EWD", "PFD_R", "EFB"]:
		counts.append("%s %d" % [screen, main.screens.frames[screen]])
	var gpu: Array = []
	OS.execute("/bin/sh", ["-c", "ioreg -r -d 1 -c IOAccelerator | grep -o '\"Device Utilization %\"=[0-9]*' | head -1"], gpu)
	_note("%s: %.1f fps, %s  (%s)" % [label, (Engine.get_frames_drawn() - drawn) / seconds,
			String(gpu[0]).strip_edges() if gpu.size() > 0 else "", ", ".join(counts)])


## A quick look at the thrust levers and the pedestal from the sides, cold and dark.
func _look() -> void:
	await _wait(8.0)
	for v: Array in [["look-levers-left", Vector3(0.42, 1.62, 11.25)], ["look-levers-right", Vector3(-0.42, 1.62, 11.25)],
			["look-pedestal-top", Vector3(0.0, 2.05, 11.2)]]:
		main.camera.position = v[1]
		main.camera.look_at(Vector3(0.0, 1.3, 11.38), Vector3.UP)
		main.camera.fov = 36.0
		await _shot(v[0])
	_vars(["AUTOTHRUST_TLA:1", "AUTOTHRUST_TLA:2", "3D_THROTTLE_LEVER_POSITION_1", "3D_THROTTLE_LEVER_POSITION_2",
			"PAGES_PRINTED"])
	_note("finished")
	get_tree().quit()


## The flight warning computers' tests, seen on the MCDU, the instructor panel and the master lights.
func _fws() -> void:
	await _wait(8.0)
	for n: String in ["TRAINER_MCDU_1_RESULT", "MASTER_WARNING", "TRAINER_FWC_SELF_TEST_REMAINING"]:
		main.bridge.send("sub " + n)
	_place("overhead")
	await _wait(1.0)
	for node: String in ["PUSH_OVHD_ELEC_BAT1", "PUSH_OVHD_ELEC_BAT2", "PUSH_OVHD_ELEC_EXTPWR"]:
		await _click(node)
	var key := InputEventKey.new()
	key.keycode = KEY_I
	key.pressed = true
	get_viewport().push_input(key, true)
	_note("panel open: %s" % main.instructor.visible)
	_place("captain")
	await _shot("fws-1-power-up-test")
	main.instructor.visible = false
	var screen: Vector3 = main.cockpit.world_position("SCREEN_MCDUL")
	main.camera.position = screen + Vector3(0.0, 0.46, -0.34)
	main.camera.look_at(screen + Vector3(0.0, -0.045, -0.04), Vector3.UP)
	main.camera.fov = 34.0
	await _wait(1.0)
	await _shot("fws-2-mcdu-menu")
	await _click("PUSH_MCDUL_MENU")
	var pages := {"L4": "fws-3-cfds", "L5": "fws-4-system-report", "R4": "fws-5-inst", "L1": "fws-6-ecam",
			"L4 ": "fws-7-scanning"}
	for step: String in pages:
		await _click("PUSH_MCDUL_" + step.strip_edges())
		await _shot(pages[step])
	while main.bridge.value("TRAINER_FWC_SELF_TEST_REMAINING") > 0.5:
		await _wait(2.0)
	await _shot("fws-8-no-failure")
	_vars(["FWC_1_HEALTHY", "FWC_2_HEALTHY", "TRAINER_MCDU_1_RESULT"])
	main.instructor.visible = true
	await _wait(0.5)
	# the panel's own buttons, worked with the mouse
	for pick: Array in [[1, "button"], [0, "breaker"]]:
		var button: Button = main.instructor._rows[pick[0]][pick[1]]
		var at := button.get_global_rect().get_center()
		_mouse(at, true, MOUSE_BUTTON_LEFT)
		await _wait(0.15)
		_mouse(at, false, MOUSE_BUTTON_LEFT)
		await _wait(2.5)
		_vars(["TRAINER_FWS_FAULT_FWC_2", "TRAINER_FWC_1_CB_PULLED", "FWC_1_HEALTHY", "FWC_2_HEALTHY",
				"TRAINER_FWS_MSG_FWC", "TRAINER_FWS_MSG_SDAC"])
		await _shot("fws-9-panel-%s" % pick[1])
	main.bridge.set_value("TRAINER_FWC_1_CB_PULLED", 0.0)
	await _wait(53.0)
	main.instructor.visible = false
	# one computer failed: hold the APU fire test and look at the master lights
	main.bridge.act("down", "PUSH_FIRE_APU_TEST")
	var light: Vector3 = main.cockpit.world_position("A32NX_PUSH_WARN_L")
	for side: String in ["L", "R"]:
		light = main.cockpit.world_position("A32NX_PUSH_WARN_" + side)
		main.camera.position = light + Vector3(0.0, 0.1, -0.45)
		main.camera.look_at(light + Vector3(0.0, -0.012, 0.0), Vector3.UP)
		main.camera.fov = 12.0
		await _wait(2.0)
		await _shot("fws-10-master-%s-fwc2-failed" % side)
		_master_state("master lights, second computer failed")
	main.bridge.set_value("TRAINER_FWS_FAULT_FWC_2", 0.0)
	main.bridge.set_value("TRAINER_FWC_2_CB_PULLED", 1.0)
	await _wait(2.0)
	main.bridge.set_value("TRAINER_FWC_2_CB_PULLED", 0.0)
	await _wait(53.0)
	await _shot("fws-11-master-R-both-working")
	_master_state("master lights, both computers working")
	main.bridge.act("up", "PUSH_FIRE_APU_TEST")
	_vars(["FWC_1_HEALTHY", "FWC_2_HEALTHY", "MASTER_WARNING"])
	_note("finished")
	get_tree().quit()


## Steady frame rate, cold and then powered: each view is given time to settle and is then timed.
func _perf() -> void:
	await _wait(12.0)
	await _perf_round("cold")
	_place("overhead")
	await _wait(1.0)
	for node: String in ["PUSH_OVHD_ELEC_BAT1", "PUSH_OVHD_ELEC_BAT2", "PUSH_OVHD_ELEC_EXTPWR"]:
		await _click(node)
	await _wait(70.0)
	await _perf_round("powered")
	await _perf_round("powered again")
	_note("finished")
	get_tree().quit()


func _perf_round(label: String) -> void:
	for v: Array in [["captain", "captain"], ["overhead", "overhead"], ["pedestal", "pedestal"], ["fcu", "fcu"], ["ecam", "ecam"]]:
		_place(v[0])
		await _wait(4.0)
		var times: Array[float] = []
		var last := Time.get_ticks_usec()
		var total := 0.0
		var drawn := Engine.get_frames_drawn()
		while total < 6.0:
			await get_tree().process_frame
			var now := Time.get_ticks_usec()
			var step := (now - last) / 1000000.0
			last = now
			times.append(step)
			total += step
		times.sort()
		var slow: float = times[int(times.size() * 0.99)]
		_note("%s %s: %.0f fps drawn (%.0f loops), 99%% within %.0f ms, window drawable %s" % [label, v[1],
				(Engine.get_frames_drawn() - drawn) / total, times.size() / total, slow * 1000.0,
				DisplayServer.window_can_draw()])
		if v[0] == "ecam":
			await _shot("view-ecam-%s" % label.replace(" ", "-"))


## Both ECAM screens: power-up, the control panel's page keys, a fire test, take-off configuration and the
## sound and lights check.
func _ecam() -> void:
	await _wait(8.0)
	var bridge: Node = main.bridge
	var watched := ["TRAINER_FWS_AVAILABLE", "ECAM_SD_CURRENT_PAGE_INDEX", "ECAM_SD_PAGE_TO_DISPLAY",
			"MASTER_WARNING", "MASTER_CAUTION"]
	for n: String in watched:
		bridge.send("sub " + n)
	await _ecam_shot("ecam-0-cold")
	_place("overhead")
	await _wait(1.0)
	for node: String in ["PUSH_OVHD_ELEC_BAT1", "PUSH_OVHD_ELEC_BAT2", "PUSH_OVHD_ELEC_EXTPWR"]:
		await _click(node)
	await _wait(6.0)
	_vars(watched)
	await _ecam_shot("ecam-1-warning-computer-testing")
	await _wait(62.0)
	_vars(watched)
	await _ecam_shot("ecam-2-powered")
	for page: String in ["ENG", "BLEED", "PRESS", "ELEC", "HYD", "FUEL", "APU", "COND", "DOOR", "WHEEL",
			"FTCL", "STS"]:
		await _ecam_press("PUSH_ECAM_" + page)
		await _wait(1.0)
		_vars(["ECAM_SD_CURRENT_PAGE_INDEX"])
		await _ecam_shot("ecam-3-page-%s" % page)
	await _ecam_press("PUSH_ECAM_STS")
	var test := "PUSH_FIRE_APU_TEST"
	bridge.act("down", test)
	await _wait(3.0)
	_note("APU fire test held:")
	_vars(watched)
	_note("sounding now: %s" % ", ".join(main.sound.playing()))
	await _ecam_shot("ecam-4-apu-fire")
	bridge.act("up", test)
	await _wait(2.0)
	bridge.act("down", "PUSH_ECAM_TOCONFIG")
	await _wait(3.0)
	_note("T.O CONFIG held:")
	_vars(watched)
	_note("sounding now: %s" % ", ".join(main.sound.playing()))
	await _ecam_shot("ecam-5-to-config")
	bridge.act("up", "PUSH_ECAM_TOCONFIG")
	await _wait(3.0)
	_vars(watched)
	var key := InputEventKey.new()
	key.keycode = KEY_I
	key.pressed = true
	get_viewport().push_input(key, true)
	await _wait(0.5)
	var button: Button = main.instructor._check_button
	var at := button.get_global_rect().get_center()
	var before: Dictionary = main.sound.started.duplicate()
	_mouse(at, true, MOUSE_BUTTON_LEFT)
	await _wait(0.15)
	_mouse(at, false, MOUSE_BUTTON_LEFT)
	await _wait(1.0)
	_place("captain")
	await _shot("ecam-6-sound-check")
	var steps := {}
	for i in 120:
		await _wait(0.5)
		steps[main.instructor._check_state.text] = true
		if bridge.value("TRAINER_CHECK_RUN") < 0.5:
			break
	_note("check parts shown:")
	for step: String in steps:
		_note("  " + step)
	var heard := PackedStringArray()
	for event: String in main.sound.started:
		if main.sound.started[event] != before.get(event, 0):
			heard.append(event)
	_note("sounds started by the check: %s" % ", ".join(heard))
	_vars(watched)
	for name: String in ["ECAM_EWD", "ECAM_SD"]:
		_note("screen %s pictures %d" % [name, main.screens.frames[name]])
	_note("finished")
	get_tree().quit()


## The centre instrument panel, both ECAM screens filling the view.
func _ecam_shot(name: String) -> void:
	var upper: Vector3 = main.cockpit.world_position("SCREEN_EICAS1")
	var lower: Vector3 = main.cockpit.world_position("SCREEN_EICAS2")
	var middle := upper.lerp(lower, 0.5)
	main.camera.position = middle + Vector3(0.0, 0.16, -0.62)
	main.camera.look_at(middle, Vector3.UP)
	main.camera.fov = 38.0
	await _shot(name)


func _ecam_press(node: String) -> void:
	main.bridge.act("down", node)
	await _wait(0.2)
	main.bridge.act("up", node)
	await _wait(0.3)


## Leaves the aircraft parked and writes down every sound that starts, to find noises that should not repeat.
func soak(owner_scene: Node3D, folder: String) -> void:
	main = owner_scene
	main.testing = true
	out = folder
	DirAccess.make_dir_recursive_absolute(out)
	await _wait(10.0)
	# listen to the finished mix, silently, so noises can be measured afterwards
	_tap = AudioEffectCapture.new()
	_tap.buffer_length = 2.0
	AudioServer.add_bus_effect(0, _tap)
	var seen: Dictionary = {}
	var phases: Array = [["cold and dark", []], ["batteries on", ["PUSH_OVHD_ELEC_BAT1", "PUSH_OVHD_ELEC_BAT2"]],
			["external power on", ["PUSH_OVHD_ELEC_EXTPWR"]], ["APU start", ["PUSH_OVHD_APU_MASTERSW", "PUSH_OVHD_APU_START"]],
			["APU bleed and fire test", ["PUSH_OVHD_AIRCOND_APUBLEED"]]]
	var cold_only := out.ends_with("cold")
	if cold_only:
		phases = phases.slice(0, 1)
	for phase: Array in phases:
		_place("overhead")
		await _wait(1.0)
		for node: String in phase[1]:
			await _click(node, 1.3 if node == "PUSH_OVHD_APU_START" else 0.15)
		_note("== %s (recording at %.0f s)" % [phase[0], _heard.size() / 2.0 / AudioServer.get_mix_rate()])
		if (phase[0] as String).ends_with("fire test"):
			await _fire_test("APU", "")
			_place("overhead")
		for second in (420 if cold_only else 90):
			await _wait(1.0)
			for event: String in main.sound.started:
				if main.sound.started[event] != seen.get(event, 0):
					_note("  %3d s started %s (%d)" % [second, event, main.sound.started[event]])
					seen[event] = main.sound.started[event]
			if second % 45 == 30:
				_note("  sounding: %s" % ", ".join(main.sound.playing()))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = int(AudioServer.get_mix_rate())
	wav.data = _heard
	wav.save_to_wav(out.path_join("mix.wav"))
	_note("finished")
	get_tree().quit()


func _process(_delta: float) -> void:
	if _tap == null:
		return
	for v: Vector2 in _tap.get_buffer(_tap.get_frames_available()):
		var at := _heard.size()
		_heard.resize(at + 2)
		_heard.encode_s16(at, clampi(int((v.x + v.y) * 16383.0), -32767, 32767))


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _note(text: String) -> void:
	report.append(text)
	print(text)
	FileAccess.open(out.path_join("report.txt"), FileAccess.WRITE).store_string("\n".join(report))


func _shot(name: String) -> void:
	await _wait(1.2)
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out.path_join(name + ".png"))
	_note("%s fps %d" % [name, Engine.get_frames_per_second()])


## The picture exactly as it stands, with no wait.
func _shot_now(name: String) -> void:
	await _grab_picture(name)
	_note(name)


func _mouse(at: Vector2, pressed: bool, button: int) -> void:
	var event := InputEventMouseButton.new()
	event.position = at
	event.global_position = at
	event.button_index = button
	event.pressed = pressed
	get_viewport().push_input(event, true)


func _click(node: String, hold := 0.15, offset := Vector2.ZERO, button := MOUSE_BUTTON_LEFT) -> void:
	var at: Vector2 = main.camera.unproject_position(main.cockpit.world_position(node)) + offset
	var hit: String = main.cockpit.pick(main.camera, at)
	if hit != node:
		_note("pick at %s found '%s'" % [node, hit])
	_mouse(at, true, button)
	await _wait(hold)
	_mouse(at, false, button)
	await _wait(0.6)


func _vars(names: Array) -> void:
	for n: String in names:
		_note("  %s = %s" % [n, main.bridge.value(n)])


func _run() -> void:
	var bridge: Node = main.bridge
	await _wait(8.0)
	_note("cockpit loaded: %s, controls %d, not in model %s" % [main.cockpit.ok, main.cockpit.controls.size(), main.cockpit.missing])
	_note("systems connected: %s" % bridge.connected)
	bridge.send("\n".join(["sub OVHD_APU_START_PB_IS_ON", "sub LIGHTING_LANDING_1", "sub FIRE_BUTTON_APU"]))
	for v: Array in [["captain", "cold-captain"], ["overhead", "cold-overhead"], ["pedestal", "cold-pedestal"]]:
		_place(v[0])
		await _shot(v[1])
	_place("fcu")
	await _shot("cold-fcu")
	main.camera.position = Vector3(0.2, 2.1, 11.35)
	main.camera.rotation = Vector3(-0.12, 0.0, 0.0)
	main.camera.fov = 78.0
	await _shot("cold-looking-back")
	await _batteries_only()
	main._align = 1
	main._align_chosen = true
	_place("overhead")
	await _wait(0.5)
	await _click("PUSH_OVHD_ELEC_EXTPWR")
	await _wait(3.0)
	_note("just after external power:")
	_vars(["TRAINER_FWC_SELF_TEST_REMAINING", "TRAINER_FWS_AVAILABLE"])
	await _fire_test("APU", "")
	_place("overhead")
	await get_tree().physics_frame
	for n in [1, 2, 3]:
		await _click("KNOB_OVHD_ADIRS_%d" % n, 0.1, Vector2(7, 0))
	await _click("PUSH_OVHD_APU_MASTERSW")
	await _wait(4.0)
	await _click("PUSH_OVHD_APU_START", 0.25)
	_note("after a short tap on APU START:")
	_vars(["OVHD_APU_START_PB_IS_ON"])
	await _click("PUSH_OVHD_APU_START", 1.3)
	_note("after holding APU START:")
	_vars(["OVHD_APU_START_PB_IS_ON"])
	await _shot("apu-starting-overhead")
	_vars(["ELEC_DC_BAT_BUS_IS_POWERED", "ELEC_AC_ESS_BUS_IS_POWERED", "ELEC_BAT_1_POTENTIAL",
			"OVHD_ADIRS_IR_1_MODE_SELECTOR_KNOB", "OVHD_ADIRS_IR_3_MODE_SELECTOR_KNOB", "APU_N_RAW"])
	await _wait(55.0)
	_vars(["OVHD_APU_START_PB_IS_AVAILABLE", "APU_N_RAW"])
	_note("sounding now: %s" % ", ".join(main.sound.playing()))
	await _shot("apu-available-overhead")
	for v: Array in [["captain", "powered-captain"], ["pfd", "powered-pfd"], ["fcu", "powered-fcu"],
			["pedestal", "powered-pedestal"], ["first-officer", "powered-first-officer"]]:
		_place(v[0])
		await _shot(v[1])
	main.camera.position = Vector3(0.2, 2.1, 10.75)
	main.camera.rotation = Vector3(-0.28, PI + 0.02, 0)
	main.camera.fov = 70.0
	await _shot("windows-ahead")
	for level in [0, 2, 1]:
		main.world.set_quality(level)
		_place("captain")
		await _wait(3.0)
		await _shot("quality-%s" % main.world.QUALITY[level])
	_note("sounds started: %s" % main.sound.started)
	_place("overhead")
	await get_tree().physics_frame
	await _click("PUSH_OVHD_AIRCOND_APUBLEED")
	await _wait(8.0)
	_note("with APU bleed:")
	_vars(["COND_PACK_FLOW_VALVE_1_IS_OPEN"])
	_note("sounding now: %s" % ", ".join(main.sound.playing()))
	await _apu_cooldown()
	await _guards()
	await _gear_crank()
	for name: String in main.screens.frames:
		_note("screen %s pictures %d" % [name, main.screens.frames[name]])
	await _audit()
	_note("finished")
	get_tree().quit()


## Batteries alone: both voltages, the thrust levers, and the three fire tests with no warning computer.
func _batteries_only() -> void:
	main.bridge.send("\n".join(["sub ELEC_BAT_1_POTENTIAL", "sub ELEC_BAT_2_POTENTIAL", "sub AUTOTHRUST_TLA:1",
			"sub 3D_THROTTLE_LEVER_POSITION_1", "sub MASTER_WARNING", "sub TRAINER_FWS_AVAILABLE",
			"sub TRAINER_FWC_SELF_TEST_REMAINING", "sub ELEC_DC_GND_FLT_SVC_BUS_IS_POWERED"]))
	await _wait(1.0)
	_note("cold and dark:")
	_vars(["ELEC_BAT_1_POTENTIAL", "ELEC_BAT_2_POTENTIAL", "AUTOTHRUST_TLA:1", "3D_THROTTLE_LEVER_POSITION_1",
			"ELEC_DC_GND_FLT_SVC_BUS_IS_POWERED"])
	_place("overhead")
	await get_tree().physics_frame
	for n: String in ["PUSH_OVHD_ELEC_BAT1", "PUSH_OVHD_ELEC_BAT2"]:
		await _click(n)
	await _wait(8.0)
	_note("batteries only:")
	_vars(["ELEC_BAT_1_POTENTIAL", "ELEC_BAT_2_POTENTIAL"])
	await _shot("bat-overhead")
	_place("captain")
	await _shot("bat-captain")
	for which: String in ["APU", "ENG1", "ENG2"]:
		await _fire_test(which, "bat-fire-%s" % which)


## Holds one fire test button, reports the warning state and optionally photographs that fire handle.
func _fire_test(which: String, picture: String) -> void:
	var test := "PUSH_FIRE_%s_TEST" % which
	_place("overhead")
	main.camera.look_at(main.cockpit.world_position(test), Vector3.UP)
	await get_tree().physics_frame
	var at: Vector2 = main.camera.unproject_position(main.cockpit.world_position(test))
	_mouse(at, true, MOUSE_BUTTON_LEFT)
	await _wait(1.2)
	_note("%s fire test held:" % which)
	_vars(["MASTER_WARNING"])
	_note("sounding now: %s" % ", ".join(main.sound.playing()))
	if picture != "":
		main.camera.position = Vector3(0.05, 2.2, 10.7)
		main.camera.look_at(main.cockpit.world_position("PUSH_OVHD_FIRE_%s" % which), Vector3.UP)
		main.camera.fov = 24.0
		await _shot(picture)
	_mouse(at, false, MOUSE_BUTTON_LEFT)
	await _wait(1.0)


## With bleed air in use, the APU runs on for a while after its master switch goes off.
func _apu_cooldown() -> void:
	await _click("PUSH_OVHD_APU_MASTERSW")
	await _wait(12.0)
	_note("12 s after APU MASTER off:")
	_vars(["OVHD_APU_START_PB_IS_AVAILABLE", "APU_N_RAW"])


## The red handle of the gravity gear extension lifts out into a crank.
func _gear_crank() -> void:
	var lever := "LEVER_GRAVITYGEAR_ACTIVATE_CLICKZONE"
	main.bridge.send("sub GRAVITYGEAR_TURNED")
	_place("pedestal")
	main.camera.look_at(main.cockpit.world_position(lever), Vector3.UP)
	main.camera.fov = 40.0
	await get_tree().physics_frame
	await _click(lever)
	await _wait(1.5)
	_note("gear handle lifted:")
	_vars(["GRAVITYGEAR_TURNED"])
	await _shot("gear-crank")


## Safety guards open by clicking them, and the button underneath then works. The fire test warns.
func _guards() -> void:
	var bridge: Node = main.bridge
	bridge.send("\n".join(["sub FIRE_GUARD_APU", "sub FIRE_BUTTON_APU", "sub GUARD_LOCK_OVHD_HYD_B", "sub MASTER_WARNING", "sub OVHD_HYD_LEAK_MEASUREMENT_B_PB_IS_AUTO_LOCK"]))
	main.camera.position = Vector3(0.0, 2.05, 10.55)
	main.camera.look_at(main.cockpit.world_position("PUSH_OVHD_FIRE_APU"), Vector3.UP)
	main.camera.fov = 30.0
	await _shot("guard-closed")
	await _click("LOCK_OVHD_APU")
	await _wait(1.0)
	_vars(["FIRE_GUARD_APU"])
	await _shot("guard-open")
	await _click("PUSH_OVHD_FIRE_APU")
	_vars(["FIRE_BUTTON_APU"])
	await _click("PUSH_OVHD_FIRE_APU")
	main.camera.position = Vector3(0.0, 2.05, 10.55)
	main.camera.look_at(main.cockpit.world_position("PUSH_OVHD_HYD_B"), Vector3.UP)
	await _click("LOCK_OVHD_HYD_B")
	await _wait(1.0)
	_vars(["OVHD_HYD_LEAK_MEASUREMENT_B_PB_IS_AUTO_LOCK"])
	await _shot("guard-hyd-open")
	_place("overhead")
	var at: Vector2 = main.camera.unproject_position(main.cockpit.world_position("PUSH_FIRE_APU_TEST"))
	main.camera.look_at(main.cockpit.world_position("PUSH_FIRE_APU_TEST"), Vector3.UP)
	at = main.camera.unproject_position(main.cockpit.world_position("PUSH_FIRE_APU_TEST"))
	await get_tree().physics_frame
	_mouse(at, true, MOUSE_BUTTON_LEFT)
	await _wait(1.5)
	_note("fire test held:")
	_vars(["MASTER_WARNING"])
	_note("sounding now: %s" % ", ".join(main.sound.playing()))
	await _shot("fire-test")
	main.camera.position = Vector3(0.05, 2.2, 10.7)
	main.camera.look_at(main.cockpit.world_position("PUSH_OVHD_FIRE_APU"), Vector3.UP)
	main.camera.fov = 22.0
	await _shot("fire-test-close")
	_mouse(at, false, MOUSE_BUTTON_LEFT)
	await _wait(1.0)


## Which controls can be hit with the pointer from somewhere sensible?
func _audit() -> void:
	var eye := Vector3(0.2, 2.05, 10.85)
	var targets: Dictionary = main.cockpit.controls
	var found := {}
	var camera: Camera3D = main.camera
	var size := get_viewport().get_visible_rect().size
	for node: String in targets:
		var point: Vector3 = main.cockpit.world_position(node)
		# look at the part from a seated head position on either side, then from closer up
		var eyes: Array[Vector3] = [eye, Vector3(-0.2, 2.05, 10.85), Vector3(0.55, 2.12, 11.0),
				Vector3(-0.55, 2.12, 11.0), point.lerp(Vector3(0.0, 2.0, 10.9), 0.45)]
		for from in eyes:
			camera.position = from
			camera.look_at(point, Vector3.UP if absf((point - from).normalized().y) < 0.98 else Vector3.BACK)
			camera.fov = 30.0
			await get_tree().physics_frame
			var centre: Vector2 = camera.unproject_position(point)
			var hit: String = main.cockpit.pick(camera, centre)
			var reach: float = camera.unproject_position(point + camera.global_basis.x
					* main.cockpit.half_width(node)).distance_to(centre)
			for k in 24:
				if hit == node:
					break
				var ring: float = [0.9, 0.65, 0.4][k / 8]
				var around: Vector2 = Vector2.from_angle(TAU * (k % 8) / 8.0) * reach * ring
				if main.cockpit.pick(camera, centre + around) == node:
					hit = node
			if hit == node or (hit != "" and (targets[node].get("alias", "") == hit or targets[hit].get("alias", "") == node)):
				found[node] = true
				break
			if not found.has(node):
				found[node] = hit
	var missed := PackedStringArray()
	for node: String in found:
		if found[node] is String:
			missed.append("%s (got '%s')" % [node, found[node]])
	_note("pointer reaches %d of %d controls" % [found.size() - missed.size(), found.size()])
	for line in missed:
		_note("  not reached: " + line)


## Holds each arrow key for a second from the captain's seat and reports how far the head went.
func _walk() -> void:
	await _wait(6.0)
	var camera: Camera3D = main.camera
	if OS.has_environment("STUCK_CMD"):
		# Command pressed, its release lost (as after switching apps)
		var cmd := InputEventKey.new()
		cmd.keycode = KEY_META
		cmd.pressed = true
		Input.parse_input_event(cmd)
		await _wait(0.2)
	for key: int in [KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT]:
		main.set_view(KEY_1)
		while main.views.moving():
			await get_tree().process_frame
		var before: Vector3 = camera.position
		var press := InputEventKey.new()
		press.keycode = key as Key
		press.physical_keycode = key as Key
		press.pressed = true
		Input.parse_input_event(press)
		await _wait(1.0)
		var held := Input.is_key_pressed(key as Key)
		var release := press.duplicate()
		release.pressed = false
		Input.parse_input_event(release)
		await _wait(0.5)
		_note("key %s: held %s, moved %.3f m, from %s to %s" % [OS.get_keycode_string(key), held,
				before.distance_to(camera.position), before, camera.position])
	get_tree().quit()


func _fcu_and_sound() -> void:
	await _wait(6.0)
	for n: String in ["PUSH_OVHD_ELEC_BAT1", "PUSH_OVHD_ELEC_BAT2", "PUSH_OVHD_ELEC_EXTPWR"]:
		main.bridge.act("down", n)
		await _wait(0.3)
		main.bridge.act("up", n)
		await _wait(0.5)
	await _wait(8.0)
	for node: String in ["A32NX_KNOB_AUTOPILOT_HDG", "A32NX_KNOB_AUTOPILOT_SPD", "A32NX_KNOB_AUTOPILOT_KNOB_ALT", "A32NX_KNOB_AUTOPILOT_UPDN", "A32NX_KNOB_AUTOPILOT_BARO_L"]:
		var anim: String = main.cockpit.controls[node]["anim"]
		var knob: Node3D = main.cockpit._nodes.get(node)
		var before: Quaternion = knob.quaternion
		_note("%s shaft axis (local +Y) in the cockpit: %s" % [node, knob.global_transform.basis.y.normalized()])
		for i in 4:
			main.turn(node, true)
			await _wait(0.05)
		await _wait(0.4)
		var after: Quaternion = knob.quaternion
		var cw := rad_to_deg(before.angle_to(after))
		for i in 4:
			main.turn(node, false)
			await _wait(0.05)
		await _wait(0.4)
		_note("%s: 4 detents turned it %.1f deg, back again %.1f deg from the start" % [node, cw, rad_to_deg(before.angle_to(knob.quaternion))])
	var amb: Node = main.sound.ambience
	_note("speaker layout %s; ambience ok %s, outside bus %d, cockpit bus %d" % [main.sound.layout(), amb.ok,
			AudioServer.get_bus_index("Outside"), AudioServer.get_bus_index("Cockpit")])
	await _wait(40.0)
	_note("ambience started %s; gpu %.1f dB" % [amb.started, amb._gpu.volume_db])
	_note("systems sounds now: %s" % ", ".join(main.sound.playing()))
	var placed := 0
	for c in main.cockpit.find_children("*", "AudioStreamPlayer3D", true, false):
		placed += 1
	_note("positional players under the cockpit: %d" % placed)
	get_tree().quit()


## The sliding windows, on both sides: drawn in, slid by the pull bar, held by the pin, closed, locked, then dragged.
func _window() -> void:
	await _wait(6.0)
	var windows: Node = main.cockpit.windows
	var camera: Camera3D = main.camera
	_note("windows ready: %s" % windows.ok)
	for side: Array in [["L", 1.0], ["R", -1.0]]:
		var S: String = side[0]
		var s: float = side[1]
		var handle := "WINDOW_HANDLE_" + S
		var bar := "WINDOW_PULL_" + S
		var pin := "WINDOW_PIN_" + S
		var state := func(what: String) -> void:
			_note("%s %s: drawn in %.2f, travel %.3f, locked %s" % [S, what, windows.drawn_in(S), windows.travelled(S),
					windows.locked(S)])
		get_window().size = Vector2i(1440, 900)
		await _wait(0.3)
		camera.position = Vector3(0.52 * s, 2.17, 10.80)
		camera.look_at(Vector3(1.22 * s, 1.78, 11.14))
		camera.fov = 62.0
		await _wait(0.5)
		await _shot("window-%s-1-shut" % S)
		state.call("shut")
		await _aim_click(bar)
		await _wait(1.0)
		state.call("bar while locked (should stay shut)")
		await _aim_click(handle)
		await _wait(2.0)
		state.call("handle, step one (drawn in, not slid)")
		await _shot("window-%s-2-drawn-in" % S)
		await _aim_click(bar)
		await _wait(3.0)
		state.call("pull bar, step two (open)")
		await _shot("window-%s-3-open" % S)
		var bus := AudioServer.get_bus_index("Outside")
		_note("%s outside low-pass %d Hz, bus %.1f dB; openness %.2f" % [S,
				roundi((AudioServer.get_bus_effect(bus, 0) as AudioEffectLowPassFilter).cutoff_hz),
				AudioServer.get_bus_volume_db(bus), windows.openness()])
		await _aim_click(handle)
		await _wait(1.0)
		state.call("pin forward, told to close (should stay open)")
		await _aim_click(pin)
		_note("%s pin aft: %s" % [S, windows.pin_is_aft(S)])
		await _aim_click(handle)
		await _wait(3.0)
		state.call("closed, step one (forward, not yet locked)")
		await _aim_click(handle)
		await _wait(2.0)
		state.call("closed, step two (locked)")
		# by hand: the handle out of the frame and aft, then the pull bar both ways, then the handle home
		var a := deg_to_rad(12.0)
		var in_aft := Vector3(-s, 0.0, -1.0).normalized()
		var aft := Vector3(s * sin(a), -0.17, -cos(a))
		await _drag_window(handle, in_aft, 0.2)
		await _wait(1.5)
		state.call("handle dragged out of the frame")
		await _drag_window(bar, aft, 0.12)
		await _wait(1.0)
		state.call("bar dragged aft 0.12")
		await _drag_window(bar, aft, 0.6)
		await _wait(1.0)
		state.call("bar dragged aft all the way")
		await _shot("window-%s-4-dragged" % S)
		await _aim_click(pin)
		await _drag_window(bar, -aft, 0.8)
		await _wait(1.0)
		state.call("bar dragged forward (should not lock)")
		await _drag_window(handle, -in_aft, 0.3)
		await _wait(2.0)
		state.call("handle dragged home")
	main.cockpit.windows.reset()
	await _wait(1.0)
	_note("after reset: %.3f %.3f %.2f %.2f" % [windows.travelled("L"), windows.travelled("R"), windows.drawn_in("L"),
			windows.drawn_in("R")])
	_note("done")
	get_tree().quit()


## The captain's tray: the edge in the slot draws it out, the leaf opens and folds, the order rule, a drag, then reset.
func _tray() -> void:
	await _wait(6.0)
	var trays: Node = main.cockpit.trays
	var camera: Camera3D = main.camera
	_note("trays ready: %s" % trays.ok)
	var S := "L"
	for part: Node in trays.sides[S]["edges"]:
		_note("lifted edge %s: %d triangles" % [part.name, part.get_meta("triangles", 0)])
	var handle := "TRAY_HANDLE_" + S
	var flap := "TRAY_FLAP_" + S
	var state := func(what: String) -> void:
		_note("%s: out %.2f, leaf open %.2f, stowed %s" % [what, trays.pulled(S), trays.folded_open(S), trays.stowed(S)])
	state.call("start")
	_note(trays.describe(handle).replace("\n", " | "))
	camera.position = main.cockpit.world_position(handle) + Vector3(-0.05, 0.28, -0.55)
	camera.look_at(main.cockpit.world_position(handle))
	await _wait(0.5)
	await _shot("tray-stowed")
	await _click(handle)                    # the edge in the slot
	await _wait(1.2)
	state.call("edge clicked")
	await _shot("tray-out")
	camera.look_at(main.cockpit.world_position(flap))
	await _wait(0.3)
	await _click(flap)
	await _wait(1.3)
	state.call("leaf clicked")
	await _shot("tray-open")
	trays._click_handle(trays.sides[S])      # the leaf is open: the drawer must refuse to go in
	await _wait(1.0)
	state.call("pushed while the leaf is open (should stay out, open)")
	camera.look_at(main.cockpit.world_position(flap))
	await _wait(0.3)
	await _click(flap)
	await _wait(1.3)
	state.call("leaf folded")
	camera.look_at(main.cockpit.world_position(handle))
	await _wait(0.3)
	await _click(handle)
	await _wait(1.3)
	state.call("pushed home")
	await _shot("tray-home")
	await _drag_window(handle, Vector3(0.0, 0.0, -1.0), 0.18)
	await _wait(1.5)
	state.call("dragged out")
	trays.scroll(flap, 1.0)
	await _wait(1.3)
	state.call("scrolled over leaf")
	trays.reset()
	await _wait(0.5)
	state.call("after reset")
	_note("done")
	get_tree().quit()


func _aim_click(node: String) -> void:
	main.camera.look_at(main.cockpit.world_position(node))
	await _wait(0.2)
	await _click(node)


func _drag_window(node: String, along: Vector3, metres: float) -> void:
	var camera: Camera3D = main.camera
	var from: Vector3 = main.cockpit.world_position(node)
	camera.look_at(from)
	await _wait(0.2)
	var at := camera.unproject_position(from)
	var hit: String = main.cockpit.pick(camera, at)
	if hit != node:
		_note("pick at %s found '%s'" % [node, hit])
	var way := camera.unproject_position(from + along * 0.1) - camera.unproject_position(from)
	_mouse(at, true, MOUSE_BUTTON_LEFT)
	await _wait(0.4)
	var steps := 20
	for i in steps:
		var motion := InputEventMouseMotion.new()
		motion.relative = way * (metres / 0.1) / steps
		at += motion.relative
		motion.position = at
		motion.global_position = at
		motion.button_mask = MOUSE_BUTTON_MASK_LEFT
		get_viewport().push_input(motion, true)
		await get_tree().process_frame
	_mouse(at, false, MOUSE_BUTTON_LEFT)
