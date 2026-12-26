extends Node3D
## Every lamp inside the flight deck: where its lens sits on the model, which way it throws its light, its colour
## and strength, whether it casts shadows, and what switches it. The systems process says how bright each one is,
## so power sources, dimmers and failures all show. Also the soft light the displays give off, and the call to
## take the reflections again once the lamps have changed.

## Positions are measured on the lenses of the model (+x captain's side, +y up, +z nose).
## "node": a lens whose brightness the systems process sends. "pot" and "bus": a dimmer and the busbar behind it.
const Cockpit := preload("res://scripts/cockpit.gd")
const DOME := Color(1.0, 0.91, 0.80)          # white, a touch warm
const FLOOD := Color(1.0, 0.80, 0.57)         # the warm flood and table lamps
const READING := Color(1.0, 0.87, 0.70)
const LAMPS := [
	# the two dome lamps: long diffusers in the roof either side of the overhead panel
	{"name": "dome captain", "kind": "area", "node": "LIGHTS_Overhead_L", "at": Vector3(0.549, 2.705, 10.614),
		"out": Vector3(-0.18, -0.95, -0.26), "size": Vector2(0.075, 0.36), "colour": DOME, "energy": 1.25,
		"range": 3.0, "group": "dome"},
	{"name": "dome first officer", "kind": "area", "node": "LIGHTS_Overhead_R", "at": Vector3(-0.549, 2.705, 10.614),
		"out": Vector3(0.18, -0.95, -0.26), "size": Vector2(0.075, 0.36), "colour": DOME, "energy": 1.25,
		"range": 3.0, "group": "dome"},
	# what the curved diffusers throw sideways onto the roof panels around them
	{"name": "dome captain spill", "kind": "omni", "node": "LIGHTS_Overhead_L", "at": Vector3(0.51, 2.60, 10.59),
		"colour": DOME, "energy": 0.22, "range": 0.95, "group": "spill"},
	{"name": "dome first officer spill", "kind": "omni", "node": "LIGHTS_Overhead_R", "at": Vector3(-0.51, 2.60, 10.59),
		"colour": DOME, "energy": 0.22, "range": 0.95, "group": "spill"},
	# main panel flood lamps under the glareshield, washing down the instrument panel
	{"name": "flood left outer", "kind": "spot", "node": "LIGHTS_Glareshield_1", "at": Vector3(0.784, 1.752, 11.820),
		"to": Vector3(0.62, 1.47, 11.84), "colour": FLOOD, "energy": 0.55, "range": 1.1, "angle": 72.0, "group": "flood"},
	{"name": "flood left inner", "kind": "spot", "node": "LIGHTS_Glareshield_2", "at": Vector3(0.189, 1.750, 11.880),
		"to": Vector3(0.14, 1.45, 11.80), "colour": FLOOD, "energy": 0.55, "range": 1.1, "angle": 72.0, "group": "flood"},
	{"name": "flood right inner", "kind": "spot", "node": "LIGHTS_Glareshield_3", "at": Vector3(-0.209, 1.750, 11.880),
		"to": Vector3(-0.16, 1.45, 11.80), "colour": FLOOD, "energy": 0.55, "range": 1.1, "angle": 72.0, "group": "flood"},
	{"name": "flood right outer", "kind": "spot", "node": "LIGHTS_Glareshield_4", "at": Vector3(-0.781, 1.752, 11.818),
		"to": Vector3(-0.62, 1.47, 11.84), "colour": FLOOD, "energy": 0.55, "range": 1.1, "angle": 72.0, "group": "flood"},
	# the table lamps, each over its pilot's sliding table
	{"name": "table captain", "kind": "spot", "node": "LIGHTS_Glareshield_Front_1", "at": Vector3(0.561, 1.802, 11.695),
		"to": Vector3(0.55, 1.28, 11.42), "colour": FLOOD, "energy": 0.75, "range": 1.2, "angle": 50.0, "group": "table"},
	{"name": "table first officer", "kind": "spot", "node": "LIGHTS_Glareshield_Front_2",
		"at": Vector3(-0.561, 1.805, 11.695), "to": Vector3(-0.55, 1.28, 11.42), "colour": FLOOD, "energy": 0.75,
		"range": 1.2, "angle": 50.0, "group": "table"},
	# pedestal flood lamp in the roof
	{"name": "pedestal flood", "kind": "spot", "pot": 76, "bus": "ELEC_DC_1_BUS_IS_POWERED", "lens": "LIGHT_OVHD_TOPEDESTAL",
		"at": Vector3(0.002, 2.575, 10.737), "to": Vector3(0.0, 1.28, 11.30), "colour": READING, "energy": 2.4,
		"range": 2.3, "angle": 25.0, "group": "pedestal"},
	# reading lamps: a tight beam on each pilot's lap
	{"name": "reading captain", "kind": "spot", "node": "LIGHT_OVHD_READINGLLT", "at": Vector3(0.349, 2.695, 10.49),
		"to": Vector3(0.55, 1.40, 11.10), "colour": READING, "energy": 3.2, "range": 2.3, "angle": 17.0, "group": "reading"},
	{"name": "reading first officer", "kind": "spot", "node": "LIGHT_OVHD_READINGLTR", "at": Vector3(-0.287, 2.633, 10.64),
		"to": Vector3(-0.55, 1.40, 11.12), "colour": READING, "energy": 3.2, "range": 2.3, "angle": 17.0, "group": "reading"},
	# console and floor lights, switched BRT, DIM or OFF by each pilot
	{"name": "footwell captain", "kind": "spot", "pot": 8, "bus": "ELEC_DC_1_BUS_IS_POWERED",
		"at": Vector3(0.55, 1.34, 11.66), "to": Vector3(0.55, 0.90, 11.62), "colour": FLOOD, "energy": 0.45,
		"range": 0.9, "angle": 68.0, "group": "console"},
	{"name": "footwell first officer", "kind": "spot", "pot": 9, "bus": "ELEC_DC_2_BUS_IS_POWERED",
		"at": Vector3(-0.55, 1.34, 11.66), "to": Vector3(-0.55, 0.90, 11.62), "colour": FLOOD, "energy": 0.45,
		"range": 0.9, "angle": 68.0, "group": "console"},
	{"name": "console captain", "kind": "spot", "pot": 8, "bus": "ELEC_DC_1_BUS_IS_POWERED",
		"at": Vector3(1.06, 1.72, 10.98), "to": Vector3(0.94, 1.10, 11.02), "colour": FLOOD, "energy": 0.35,
		"range": 1.1, "angle": 62.0, "group": "console"},
	{"name": "console first officer", "kind": "spot", "pot": 9, "bus": "ELEC_DC_2_BUS_IS_POWERED",
		"at": Vector3(-1.06, 1.72, 10.98), "to": Vector3(-0.94, 1.10, 11.02), "colour": FLOOD, "energy": 0.35,
		"range": 1.1, "angle": 62.0, "group": "console"},
]
## The light the displays give off, taken together where they sit side by side: as much, and as coloured, as the
## pictures on them. "gain" turns a picture's average brightness into lamp strength. "range" is how far it reaches:
## a display's faint spill is gone within half a metre, and every further centimetre costs frames.
const GLOWS := [
	{"name": "captain displays", "pictures": ["PFD_L", "ND_L"], "lenses": ["SCREEN_PFD_L", "SCREEN_MFD_L"],
		"at": Vector3(0.495, 1.631, 11.866), "out": Vector3(0.0, 0.28, -0.96), "size": Vector2(0.37, 0.165), "gain": 2.2, "range": 0.5},
	{"name": "first officer displays", "pictures": ["PFD_R", "ND_R"], "lenses": ["SCREEN_PFD_R", "SCREEN_MFD_R"],
		"at": Vector3(-0.495, 1.631, 11.866), "out": Vector3(0.0, 0.28, -0.96), "size": Vector2(0.37, 0.165), "gain": 2.2, "range": 0.5},
	{"name": "ECAM", "pictures": ["ECAM_EWD", "ECAM_SD"], "lenses": ["SCREEN_EICAS1", "SCREEN_EICAS2"],
		"at": Vector3(-0.014, 1.538, 11.846), "out": Vector3(0.0, 0.28, -0.96), "size": Vector2(0.18, 0.36), "gain": 2.2, "range": 0.5},
	{"name": "FCU windows", "pictures": ["FCU"], "lenses": ["SCREEN_AUTOPILOT"], "at": Vector3(0.0, 1.916, 11.690),
		"out": Vector3(0.0, 0.29, -0.96), "size": Vector2(0.56, 0.028), "gain": 0.9, "range": 0.35},
	{"name": "captain MCDU", "pictures": ["MCDU_L"], "lenses": ["SCREEN_MCDUL"], "at": Vector3(0.203, 1.335, 11.716),
		"out": Vector3(0.0, 0.98, -0.21), "size": Vector2(0.11, 0.095), "gain": 1.0, "range": 0.4},
	{"name": "first officer MCDU", "pictures": ["MCDU_R"], "lenses": ["SCREEN_MCDUR"], "at": Vector3(-0.203, 1.335, 11.716),
		"out": Vector3(0.0, 0.98, -0.21), "size": Vector2(0.11, 0.095), "gain": 1.0, "range": 0.4},
]
const EFB_GLOW := {"pictures": ["EFB"], "size": Vector2(0.20, 0.14), "gain": 0.45, "range": 0.35}
const GLOW_MOST := 0.18

## How strongly the flight deck is lit by its own lamps, 0 to 1: the eye adapts to it.
var brightness := 0.0
var _cockpit: Node3D
var _bridge: Node
var _screens: Node
var _lamps: Array = []        # {"light", "def", "level"}
var _glows: Array = []
var _quality := 0
var _dark := false            # dusk or night: only then do the soft glows and the finer shadows show
var _taken := PackedInt32Array()
var _seen := PackedInt32Array()
var _still := 0.0
var _taken_at := -10000
## Called when the lamps or displays have changed enough for the reflections to be wrong.
var reflections_stale: Callable


## How far in front of its screen a glow is lit from: any nearer and it burns hot patches into what stands next to it.
const GLOW_OUT := 0.11

func setup(cockpit: Node3D, bridge: Node, screens: Node) -> void:
	_cockpit = cockpit
	_bridge = bridge
	_screens = screens
	for def: Dictionary in LAMPS:
		_lamps.append({"light": _make(def), "def": def, "level": 0.0})
	var glows: Array = GLOWS.duplicate()
	for side: String in ["L", "R"]:
		var screen := "SCREEN_EFB_" + side
		if cockpit.world_position(screen) != Vector3.ZERO:
			var def := EFB_GLOW.duplicate()
			def.merge({"name": "EFB " + side, "lenses": [screen], "at": cockpit.world_position(screen),
					"out": cockpit.screen_normal(screen)})
			glows.append(def)
	for def: Dictionary in glows:
		# a very wide soft spot for the same reason as the dome lamps: no area lights anywhere in the cockpit
		var light := SpotLight3D.new()
		light.spot_range = def["range"]
		light.spot_angle = 87.0
		light.spot_angle_attenuation = 0.8
		light.spot_attenuation = 1.0
		var size: Vector2 = def["size"]
		light.light_size = minf(size.x, size.y) * 0.5
		var out: Vector3 = (def["out"] as Vector3).normalized()
		light.transform = Transform3D(_facing(out), (def["at"] as Vector3) + out * GLOW_OUT)
		light.light_energy = 0.0
		light.light_specular = 0.25
		light.light_bake_mode = Light3D.BAKE_DISABLED
		light.light_cull_mask &= ~Cockpit.WINDOW_LAYER
		light.visible = false
		add_child(light)
		_glows.append({"light": light, "def": def, "shine": Vector3.ZERO})


## A glow that rides on a sliding window (the tablets on their mounts) has moved by "offset".
func carry(name: String, offset: Vector3) -> void:
	for glow: Dictionary in _glows:
		var def: Dictionary = glow["def"]
		if def["name"] == name:
			var out: Vector3 = (def["out"] as Vector3).normalized()
			(glow["light"] as Node3D).position = (def["at"] as Vector3) + out * GLOW_OUT + offset


## A basis whose -z points the given way, with y as close to the nose-to-tail or upright direction as it can be.
func _facing(out: Vector3) -> Basis:
	var along := Vector3(0.0, 0.0, 1.0) if absf(out.y) > 0.6 else Vector3.UP
	along = (along - out * along.dot(out)).normalized()
	var z := -out
	return Basis(along.cross(z), along, z)


func _make(def: Dictionary) -> Light3D:
	var light: Light3D
	var at: Vector3 = def["at"]
	match def["kind"]:
		"area":
			# a long diffuser in the roof, worked as a very wide soft spot: Godot's area light breaks down in the
			# snapshot taken for reflections and spreads black patches over the whole cockpit
			var dome := SpotLight3D.new()
			var out: Vector3 = (def["out"] as Vector3).normalized()
			dome.spot_range = def["range"]
			dome.spot_angle = 87.0
			dome.spot_angle_attenuation = 0.8
			dome.spot_attenuation = 1.3
			dome.light_size = 0.08
			dome.transform = Transform3D(_facing(out), at + out * 0.04)
			dome.shadow_bias = 0.025
			dome.shadow_normal_bias = 0.8
			light = dome
		"omni":
			var omni := OmniLight3D.new()
			omni.position = at
			omni.omni_range = def["range"]
			omni.omni_attenuation = 1.6
			omni.light_specular = 0.0
			omni.light_bake_mode = Light3D.BAKE_DISABLED
			light = omni
		_:
			var spot := SpotLight3D.new()
			spot.spot_range = def["range"]
			spot.spot_angle = def["angle"]
			spot.spot_angle_attenuation = 1.4
			spot.spot_attenuation = 1.2
			spot.basis = _facing(((def["to"] as Vector3) - at).normalized())
			spot.position = at
			spot.shadow_bias = 0.025
			spot.shadow_normal_bias = 0.7
			light = spot
	light.light_color = def["colour"]
	# the panes are left to the sun, the sky and their reflections: every lamp worked out on them again costs
	# frames and adds nothing one can see
	light.light_cull_mask &= ~Cockpit.WINDOW_LAYER
	light.light_energy = 0.0
	light.shadow_blur = 1.0
	# the breakers' shadows are only worth drawing for the lamps that reach their panels
	if def["group"] != "dome":
		light.shadow_caster_mask &= ~Cockpit.SMALL_PARTS_LAYER
	# the small lamps add too little bounce light to be worth working it out
	if def["group"] in ["console", "reading"]:
		light.light_bake_mode = Light3D.BAKE_DISABLED
	light.visible = false
	add_child(light)
	return light


## What is drawn for each quality level and time of day. By daylight the sun outshines the lamps' finer shadows
## and the glow of the displays, so these are left out and the frames kept; the dome and reading lamps, which a
## pilot switches on to see by, cast theirs at any hour. The displays' glow costs about a fifth of each frame, so
## only the High level draws it.
func set_quality(level: int) -> void:
	_quality = level
	_apply_detail()


func set_night(night: float) -> void:
	_dark = night > 0.2
	_apply_detail()


func _apply_detail() -> void:
	for lamp: Dictionary in _lamps:
		var group: String = lamp["def"]["group"]
		var shadows := group in ["dome", "reading"]
		# after dark the panel floods and the pedestal lamp throw shadows worth having too; the faint table,
		# footwell and console lamps light small patches where theirs would hardly show
		if _dark and _quality == 0:
			shadows = group in ["dome", "reading", "flood", "pedestal"]
		(lamp["light"] as Light3D).shadow_enabled = shadows and _quality < 2
	_seen.clear()


## How bright the systems process says a lamp is, 0 to 1.
func _target(def: Dictionary) -> float:
	if def.has("node"):
		return clampf(_cockpit.light_level(def["node"]), 0.0, 1.0)
	var powered: bool = _bridge.value(def["bus"]) > 0.5
	return clampf(_bridge.value("LIGHT POTENTIOMETER:%d" % def["pot"]) / 100.0, 0.0, 1.0) if powered else 0.0


func _process(delta: float) -> void:
	if _cockpit == null:
		return
	var now := PackedInt32Array()
	var lit := {}
	for lamp: Dictionary in _lamps:
		var def: Dictionary = lamp["def"]
		var target := _target(def)
		var before: float = lamp["level"]
		var level: float = lerpf(before, target, 1.0 - exp(-delta * 28.0))
		if absf(level - target) < 0.004:
			level = target
		lamp["level"] = level
		var light: Light3D = lamp["light"]
		light.light_energy = level * float(def["energy"])
		light.visible = level > 0.003 and not (def["group"] == "spill" and _quality > 1)
		if def.has("lens") and level != before:
			_cockpit.set_light(def["lens"], level)
		now.append(roundi(target * 20.0))
		var group: String = def["group"]
		lit[group] = maxf(lit.get(group, 0.0), level)
	for glow: Dictionary in _glows:
		var def: Dictionary = glow["def"]
		var sum := Vector3.ZERO
		var lenses: Array = def["lenses"]
		for i in (def["pictures"] as Array).size():
			sum += (_screens.light.get(_cockpit.picture_on(def["pictures"][i]), Vector3.ZERO) as Vector3) \
					* float(_cockpit.screen_power(lenses[mini(i, lenses.size() - 1)]))
		sum /= (def["pictures"] as Array).size()
		var shine: Vector3 = (glow["shine"] as Vector3).lerp(sum, 1.0 - exp(-delta * 12.0))
		glow["shine"] = shine
		var light: Light3D = glow["light"]
		var peak := maxf(maxf(shine.x, shine.y), maxf(shine.z, 0.000001))
		var strength := minf(peak * float(def["gain"]), GLOW_MOST)
		light.light_energy = strength
		light.light_color = Color(shine.x / peak, shine.y / peak, shine.z / peak).linear_to_srgb().lerp(Color.WHITE, 0.25)
		light.visible = strength > 0.002 and _quality == 0 and _dark
		now.append(roundi(clampf(sum.length() * 14.0, 0.0, 4.0)))
	brightness = clampf(lit.get("dome", 0.0) + 0.35 * lit.get("flood", 0.0) + 0.2 * lit.get("pedestal", 0.0)
			+ 0.15 * lit.get("reading", 0.0) + 0.15 * lit.get("table", 0.0), 0.0, 1.0)
	# wait until a knob being turned has come to rest before looking at the reflections again
	if now != _seen:
		_seen = now
		_still = 0.0
	elif now != _taken:
		_still += delta
		# and never in quick succession: a display that blinks must not keep the cockpit being measured again
		if _still > 0.35 and Time.get_ticks_msec() - _taken_at > 2000:
			_taken_at = Time.get_ticks_msec()
			_taken = now.duplicate()
			if reflections_stale.is_valid():
				reflections_stale.call()
