extends Node3D
## The pilots' flight controls, moved by hand: both sidesticks with their springs, the rudder pedals with their toe
## brakes, and the two nosewheel steering handwheels. FlyByWire's model carries the motion of every one of them; here
## the pointer drives it. What they do is worked out by the systems process (flight_controls.rs): the surfaces move on
## the aircraft's own hydraulics, and the PFD and the F/CTL page show where they are.
##
## Travel: 16 degrees either way in pitch and 20 in roll (BEA report on A40-EK, figure 4; Airbus figures); handwheel
## 75 degrees (FlyByWire's steering model). The model's stick animation runs to twice the real travel, so only its
## middle half is used.

const PITCH := 16.0
const ROLL := 20.0
const REACH := 130.0                 # pixels of pointer travel for full deflection
const SPRING := 11.0                 # how briskly a released stick returns: provisional, fitted by eye
const STICKS := {"L": ["YOKE_LEFT", "yoke_lever_stick1_l_r", "yoke_lever_stick_fore1_aft", "YOKE_LEFT_ANIM_BONE"],
	"R": ["YOKE_RIGHT", "yoke_lever_stick2_l_r", "yoke_lever_stick_fore2_aft", "YOKE_RIGHT_ANIM_BONE"]}
const WHEELS := {"L": "HANDLE_LEFT_YOKE", "R": "HANDLE_RIGHT_YOKE"}
const PLATES := {"FLIGHT_BRAKE_L": ["PEDALS_BRAKE_1_1", "PEDALS_BRAKE_1_2"], "FLIGHT_BRAKE_R": ["PEDALS_BRAKE_2_1", "PEDALS_BRAKE_2_2"]}
const WHO := {"L": "Captain's", "R": "First officer's"}

## Set by the cockpit's owner: the systems process and the loudspeakers.
var bridge: Node
var sound: Node

var ok := false
var _cockpit: Node3D
var _sticks := {}                    # side -> {bone, mid, at: Vector2(roll, pitch) -1..1, hold, roll/pitch sign}
var _wheels := {}                    # side -> {at, held}
var _pedals := 0.0
var _pedals_held := false
var _pedals_shown := 9.0             # the model rests with the left pair pushed: the first frame centres them
var _brakes := {"FLIGHT_BRAKE_L": 0.0, "FLIGHT_BRAKE_R": 0.0}
var _braking := ""
var _sent := {}
var _calls := -1.0
var _dual := 0.0


static func variables() -> Array[String]:
	return ["TRAINER_DUAL_INPUT", "TRAINER_STICK_CALLS", "TRAINER_STICK_PRIORITY", "HYD_BRAKE_NORM_LEFT_PRESS"]


## Before the click surfaces are made: these parts are controls too.
func build(cockpit: Node3D, nodes: Dictionary, controls: Dictionary) -> void:
	_cockpit = cockpit
	for S: String in STICKS:
		var bone: Node3D = nodes.get(STICKS[S][3])
		if bone == null or not cockpit._anims.has(STICKS[S][1]) or not cockpit._anims.has(STICKS[S][2]):
			continue
		_sticks[S] = {"bone": bone, "mid": _sample(STICKS[S][1], 0.5), "at": Vector2.ZERO, "held": false,
				"home": bone.transform}
	for S: String in WHEELS:
		if nodes.has(WHEELS[S]) and cockpit._anims.has(WHEELS[S]):
			_wheels[S] = {"at": 0.0, "held": false}
			controls[WHEELS[S]] = {"node": WHEELS[S], "anim": "", "kind": "flight"}
	for name: String in PLATES:
		for part: String in PLATES[name]:
			if nodes.has(part):
				controls[part] = {"node": part, "anim": "", "kind": "flight"}
	for part: String in ["PEDALS_LEFT", "PEDALS_RIGHT"]:
		if nodes.has(part):
			controls[part] = {"node": part, "anim": "", "kind": "flight"}
	ok = _sticks.size() == 2
	for S: String in _sticks:
		_place_stick(S)


## Parts whose motion comes from the hand here, not from the systems process.
func owns(node: String) -> bool:
	return node in ["YOKE_LEFT", "YOKE_RIGHT", "HANDLE_LEFT_YOKE", "HANDLE_RIGHT_YOKE"]


func works(node: String) -> bool:
	return owns(node) or node.begins_with("PEDALS_")


## A track's rotation at a share of its length.
func _sample(anim: String, share: float) -> Quaternion:
	var a: Dictionary = _cockpit._anims[anim]
	for track: Dictionary in a["tracks"]:
		if track["path"] != "rotation":
			continue
		var values: Array = track["v"]
		var at := clampf(share, 0.0, 1.0) * (values.size() - 1)
		var i := mini(int(at), values.size() - 2)
		var u: Array = values[i]
		var w: Array = values[i + 1]
		return Quaternion(u[0], u[1], u[2], u[3]).normalized().slerp(Quaternion(w[0], w[1], w[2], w[3]).normalized(), at - i)
	return Quaternion.IDENTITY


## Both axes act on one joint: the roll motion, then the pitch motion measured from the middle.
func _place_stick(S: String) -> void:
	var stick: Dictionary = _sticks[S]
	var at: Vector2 = stick["at"]
	var roll := _sample(STICKS[S][1], 0.5 + 0.25 * at.x)
	var pitch := _sample(STICKS[S][2], 0.5 + 0.25 * at.y * float(stick.get("way", 1.0)))
	var mid: Quaternion = stick["mid"]
	var bone: Node3D = stick["bone"]
	bone.quaternion = (roll * mid.inverse() * pitch).normalized()
	# the boot bends along
	if stick.has("boot") and is_inside_tree():
		var foot: Basis = stick["foot"]
		var turn := (bone.global_basis.orthonormalized() * (stick["rest"] as Basis).inverse())
		var q := (foot.inverse() * turn * foot).get_rotation_quaternion()
		(stick["boot"] as ShaderMaterial).set_shader_parameter("lean_turn", Vector4(q.x, q.y, q.z, q.w))


## Once the worn materials are on: each stick's boot gets one that can bend, foot fixed and top moving with the stick.
func dress(weather: RefCounted) -> void:
	for S: String in _sticks:
		var stick: Dictionary = _sticks[S]
		var mi: MeshInstance3D = _cockpit._nodes.get(STICKS[S][0] + "_LEATHER")
		if mi == null or mi.mesh == null:
			continue
		var worn := mi.get_active_material(0) as ShaderMaterial
		if worn == null:
			continue
		stick["at"] = Vector2.ZERO
		_place_stick(S)
		var bone: Node3D = stick["bone"]
		var foot := mi.global_basis.orthonormalized()
		var up := (mi.global_basis.inverse() * Vector3.UP).normalized()
		var low := INF
		var high := -INF
		for p: Vector3 in mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
			low = minf(low, p.dot(up))
			high = maxf(high, p.dot(up))
		var boot: ShaderMaterial = weather.boot(worn)
		boot.set_shader_parameter("lean_up", up)
		boot.set_shader_parameter("lean_span", Vector2(low, high))
		boot.set_shader_parameter("lean_pivot", mi.global_transform.affine_inverse() * bone.global_position)
		mi.set_surface_override_material(0, boot)
		stick["foot"] = foot
		stick["rest"] = bone.global_basis.orthonormalized()
		stick["boot"] = boot


## The stick's order in degrees: x right, y pulled.
func order(S: String) -> Vector2:
	var at: Vector2 = _sticks[S]["at"]
	return Vector2(at.x * ROLL, at.y * PITCH)


func set_stick(S: String, at: Vector2) -> void:
	_sticks[S]["at"] = Vector2(clampf(at.x, -1.0, 1.0), clampf(at.y, -1.0, 1.0))
	_place_stick(S)
	_tell_stick(S)


func _tell_stick(S: String) -> void:
	var o := order(S)
	_send("TRAINER_STICK_%s_ROLL" % S, o.x)
	_send("TRAINER_STICK_%s_PITCH" % S, o.y)


func _send(name: String, v: float) -> void:
	if bridge != null and not is_equal_approx(_sent.get(name, 1.0e9), v):
		_sent[name] = v
		bridge.set_value(name, v)


func _side(node: String) -> String:
	return "L" if node.contains("LEFT") else "R"


# ---------------------------------------------------------------- the hand

func grab(node: String) -> void:
	if node.begins_with("YOKE_"):
		_sticks[_side(node)]["held"] = true
	elif node.begins_with("HANDLE_"):
		_wheels[_side(node)]["held"] = true
	elif node.begins_with("PEDALS_BRAKE_"):
		_braking = "FLIGHT_BRAKE_L" if node.begins_with("PEDALS_BRAKE_1") else "FLIGHT_BRAKE_R"
		_pedals_held = true
	else:
		_pedals_held = true


func drag(_camera: Camera3D, node: String, relative: Vector2) -> void:
	if node.begins_with("YOKE_"):
		var stick: Dictionary = _sticks[_side(node)]
		var at: Vector2 = stick["at"]
		# away from the pilot is up on the screen: that pushes the stick
		set_stick(_side(node), at + Vector2(relative.x, relative.y) / REACH)
	elif node.begins_with("HANDLE_"):
		var wheel: Dictionary = _wheels[_side(node)]
		wheel["at"] = clampf(wheel["at"] + relative.x / (REACH * 1.6), -1.0, 1.0)
	else:
		_pedals = clampf(_pedals + relative.x / (REACH * 1.2), -1.0, 1.0)


func release(node: String, _clicked: bool) -> void:
	if node.begins_with("YOKE_"):
		_sticks[_side(node)]["held"] = false
	elif node.begins_with("HANDLE_"):
		_wheels[_side(node)]["held"] = false
	else:
		_pedals_held = false
		_braking = ""


func scroll(node: String, steps: float) -> void:
	if node.begins_with("HANDLE_"):
		var wheel: Dictionary = _wheels[_side(node)]
		wheel["at"] = clampf(wheel["at"] + steps * 0.04, -1.0, 1.0)
		wheel["wait"] = 0.5


func reset() -> void:
	for S: String in _sticks:
		_sticks[S]["held"] = false
		_sticks[S]["at"] = Vector2.ZERO
		_place_stick(S)
	for S: String in _wheels:
		_wheels[S]["held"] = false
		_wheels[S]["at"] = 0.0
	_pedals = 0.0
	_pedals_held = false
	_braking = ""
	for k: String in _brakes:
		_brakes[k] = 0.0
	_sent.clear()                       # the systems start again from nothing
	_calls = -1.0


func describe(node: String) -> String:
	if node.begins_with("YOKE_"):
		var o := order(_side(node))
		var now := "neutral"
		if o.length() > 0.2:
			now = "%s %.0f°, %s %.0f°" % ["back" if o.y >= 0.0 else "forward", absf(o.y), "right" if o.x >= 0.0 else "left", absf(o.x)]
		return "%s sidestick: %s\nhold and drag: up pushes, down pulls; let go and it springs back" % [WHO[_side(node)], now]
	if node.begins_with("HANDLE_"):
		return "%s nosewheel steering handwheel: %.0f°\nhold and drag left or right" % [WHO[_side(node)], _wheels[_side(node)]["at"] * 75.0]
	if node.begins_with("PEDALS_BRAKE_"):
		return "Rudder pedals and toe brakes\npress and hold for the %s brake; drag left or right for the rudder" \
				% ("left" if node.begins_with("PEDALS_BRAKE_1") else "right")
	return "Rudder pedals: %.0f%%\nhold and drag left or right" % (_pedals * 100.0)


# ---------------------------------------------------------------- every frame

func _process(delta: float) -> void:
	if not ok:
		return
	var step := minf(delta, 0.05)
	for S: String in _sticks:
		var stick: Dictionary = _sticks[S]
		if not stick.has("way") and is_inside_tree():
			_find_way(S)
		if not stick["held"] and stick["at"] != Vector2.ZERO:
			var at: Vector2 = stick["at"]
			at *= exp(-SPRING * step)
			if at.length() < 0.01:
				at = Vector2.ZERO
			set_stick(S, at)
	var steer := 0.0
	for S: String in _wheels:
		var wheel: Dictionary = _wheels[S]
		wheel["wait"] = maxf(wheel.get("wait", 0.0) - step, 0.0)
		if not wheel["held"] and wheel["at"] != 0.0 and wheel["wait"] <= 0.0:
			wheel["at"] *= exp(-6.0 * step)
			if absf(wheel["at"]) < 0.005:
				wheel["at"] = 0.0
		if wheel.get("shown", 9.0) != wheel["at"]:
			wheel["shown"] = wheel["at"]
			_cockpit._pose(WHEELS[S], 50.0 + 50.0 * wheel["at"])
		steer += wheel["at"]
	_send("TILLER_HANDLE_POSITION", clampf(steer, -1.0, 1.0))
	if not _pedals_held and _pedals != 0.0:
		_pedals *= exp(-7.0 * step)
		if absf(_pedals) < 0.005:
			_pedals = 0.0
	if _pedals_shown != _pedals and _cockpit._anims.has("pedals_lever_l_r"):
		_pedals_shown = _pedals
		_cockpit._pose("pedals_lever_l_r", 50.0 + 50.0 * _pedals)       # the right pair goes forward for right rudder
	_send("TRAINER_PEDALS", _pedals)
	for k: String in _brakes:
		var to := 1.0 if _braking == k else 0.0
		if _brakes[k] != to:
			_brakes[k] = move_toward(_brakes[k], to, step * (2.2 if to > 0.0 else 4.0))
			_cockpit._pose("HANDLING_RudderPedals_brake_" + ("l" if k.ends_with("L") else "r"), _brakes[k] * 100.0)
			_send(("LEFT" if k.ends_with("L") else "RIGHT") + "_BRAKE_PEDAL_INPUT", _brakes[k] * 100.0)
	_speak(step)


## Which end of the fore and aft motion is "pulled": pulling brings the top of the stick towards the tail.
func _find_way(S: String) -> void:
	var stick: Dictionary = _sticks[S]
	stick["way"] = 1.0
	var bone: Node3D = stick["bone"]
	var keep: Vector2 = stick["at"]
	var top := func() -> Vector3: return bone.global_transform * (stick["tip"] as Vector3)
	stick["at"] = Vector2.ZERO
	_place_stick(S)
	stick["tip"] = bone.global_transform.affine_inverse() * (bone.global_position + Vector3.UP * 0.1)
	stick["at"] = Vector2(0.0, 1.0)
	_place_stick(S)
	var pulled: Vector3 = top.call()
	stick["at"] = Vector2(0.0, -1.0)
	_place_stick(S)
	var pushed: Vector3 = top.call()
	stick["way"] = 1.0 if pulled.z < pushed.z else -1.0
	stick["at"] = Vector2(1.0, 0.0)
	_place_stick(S)
	# x is the captain's side: moving right on the screen is towards -x
	stick["leans_right"] = (top.call() as Vector3).x < bone.global_position.x
	stick["at"] = keep
	_place_stick(S)


## "DUAL INPUT" while both sticks are moved, "PRIORITY LEFT" or "RIGHT" each time a pilot takes over (FCOM DSC-27-20-30).
func _speak(step: float) -> void:
	if bridge == null or sound == null or not bridge.connected:
		return
	var calls: float = bridge.value("TRAINER_STICK_CALLS")
	if _calls >= 0.0 and calls > _calls:
		sound.announce("priorityleft" if bridge.value("TRAINER_STICK_PRIORITY") < 1.5 else "priorityright")
	_calls = calls
	if bridge.value("TRAINER_DUAL_INPUT") > 0.5:
		_dual -= step
		if _dual <= 0.0:
			_dual = 5.0                 # how often it repeats is provisional
			sound.announce("dualinput")
	else:
		_dual = 0.0
