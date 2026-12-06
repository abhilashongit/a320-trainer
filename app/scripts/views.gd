extends RefCounted
## The two seat views and eight panel views (keys 1 to 9 and 0) and the quick move of the pilot's head from one to
## the next.

# model space: +x is the captain's side, +y up, +z the nose.
# Each view is an eye position and the corners of what has to be on screen: fixed points, whole parts of
# the model, or both. Aim and zoom are worked out from these, so a view fits any window shape.
const LIST := {
	# the seats: where a pilot's eyes are when sitting properly, looking ahead over the glareshield
	KEY_1: {"name": "Captain's seat", "eye": Vector3(0.52, 2.17, 10.80), "look": Vector3(0.40, 1.82, 11.80),
		"fov": 66.0, "wide": 94.0},
	KEY_2: {"name": "First officer's seat", "eye": Vector3(-0.52, 2.17, 10.80), "look": Vector3(-0.40, 1.82, 11.80),
		"fov": 66.0, "wide": 94.0},
	KEY_3: {"name": "Overhead panel", "eye": Vector3(0.0, 1.72, 10.43), "margin": 1.04,
		"points": [Vector3(0.41, 2.34, 11.40), Vector3(-0.41, 2.34, 11.40),
			Vector3(0.41, 2.84, 10.24), Vector3(-0.41, 2.84, 10.24)]},
	KEY_4: {"name": "Captain PFD and ND", "eye": Vector3(0.50, 1.97, 11.23), "margin": 1.12,
		"parts": ["SCREEN_PFD_L", "SCREEN_MFD_L"]},
	KEY_5: {"name": "First officer PFD and ND", "eye": Vector3(-0.50, 1.97, 11.23), "margin": 1.12,
		"parts": ["SCREEN_PFD_R", "SCREEN_MFD_R"]},
	KEY_6: {"name": "Flight control unit", "eye": Vector3(0.0, 2.06, 11.17), "margin": 1.12,
		"points": [Vector3(0.31, 1.84, 11.67), Vector3(-0.31, 1.84, 11.67),
			Vector3(0.31, 1.935, 11.70), Vector3(-0.31, 1.935, 11.70)]},
	KEY_7: {"name": "ECAM displays", "eye": Vector3(0.0, 1.76, 11.17), "margin": 1.08,
		"parts": ["SCREEN_EICAS1", "SCREEN_EICAS2"]},
	KEY_8: {"name": "Lower central console", "eye": Vector3(0.0, 2.10, 11.07), "margin": 1.04,
		"points": [Vector3(0.29, 1.345, 11.79), Vector3(-0.29, 1.345, 11.79),
			Vector3(0.29, 1.21, 10.98), Vector3(-0.29, 1.21, 10.98),
			Vector3(0.05, 1.465, 11.35), Vector3(-0.05, 1.465, 11.35)]},
	KEY_9: {"name": "EFB, captain", "facing": "SCREEN_EFB_L", "distance": 0.34, "margin": 1.14,
		"parts": ["SCREEN_EFB_L"]},
	KEY_0: {"name": "EFB, first officer", "facing": "SCREEN_EFB_R", "distance": 0.34, "margin": 1.14,
		"parts": ["SCREEN_EFB_R"]},
}
const NONE := 0
# every move takes between these two, in seconds, however far the head has to go
const SHORTEST := 0.30
const LONGEST := 0.55
# the pace of a move: a cubic Bezier from (0, 0) to (1, 1) through these two points, quick off the mark
# and settling softly
const EASE_A := Vector2(0.40, 0.0)
const EASE_B := Vector2(0.16, 1.0)

var camera: Camera3D
var cockpit: Node3D
## The view being shown or glided to; NONE once the pilot has turned or zoomed by hand.
var current := NONE
var _from := {}
var _to := {}
var _time := 0.0
var _length := 0.0
var _wide := 0.0
var _path: Array[Vector3] = []      # the four control points of the curve the head follows


func setup(eye: Camera3D, model: Node3D) -> void:
	camera = eye
	cockpit = model


func moving() -> bool:
	return _length > 0.0


## Eye, pitch, yaw and vertical field of view for one of the views.
func pose(key: int) -> Dictionary:
	var view: Dictionary = LIST[key]
	if view.has("look"):
		return _seat(view)
	var points: Array = view.get("points", []).duplicate()
	for part: String in view.get("parts", []):
		points.append_array(cockpit.corners(part))
	if points.is_empty():
		return {}
	var low: Vector3 = points[0]
	var high: Vector3 = points[0]
	for p: Vector3 in points:
		low = low.min(p)
		high = high.max(p)
	var centre := (low + high) / 2.0
	var eye: Vector3
	if view.has("facing"):
		eye = cockpit.world_position(view["facing"]) + cockpit.screen_normal(view["facing"]) * float(view["distance"])
	else:
		eye = view["eye"]
	var d := (centre - eye).normalized()
	var pitch := asin(d.y)
	var yaw := atan2(-d.x, -d.z)
	# turn until the outline sits in the middle of the picture, then zoom until all of it fits
	var half := Vector2.ZERO
	for i in 4:
		var turned := Basis.from_euler(Vector3(pitch, yaw, 0.0)).transposed()
		var least := Vector2(INF, INF)
		var most := Vector2(-INF, -INF)
		for p: Vector3 in points:
			var q: Vector3 = turned * (p - eye)
			var at := Vector2(q.x, q.y) / maxf(-q.z, 0.01)
			least = least.min(at)
			most = most.max(at)
		half = (most - least) / 2.0
		var middle := (most + least) / 2.0
		if i < 3:
			yaw -= atan(middle.x) / maxf(cos(pitch), 0.3)
			pitch += atan(middle.y)
		else:
			half += middle.abs()
	var size := camera.get_viewport().get_visible_rect().size
	var tall := maxf(half.y, half.x * size.y / maxf(size.x, 1.0)) * float(view["margin"])
	return {"eye": eye, "pitch": pitch, "yaw": yaw, "fov": clampf(rad_to_deg(atan(tall)) * 2.0, 18.0, 82.0)}


## A seat view has a fixed eye and aim. A narrow window opens the view up so that the same width stays in it.
func _seat(view: Dictionary) -> Dictionary:
	var eye: Vector3 = view["eye"]
	var d: Vector3 = ((view["look"] as Vector3) - eye).normalized()
	var size := camera.get_viewport().get_visible_rect().size
	var across := tan(deg_to_rad(float(view["wide"])) / 2.0) * size.y / maxf(size.x, 1.0)
	var fov := clampf(maxf(float(view["fov"]), rad_to_deg(atan(across)) * 2.0), 18.0, 82.0)
	return {"eye": eye, "pitch": asin(d.y), "yaw": atan2(-d.x, -d.z), "fov": fov}


## Show a view: at once, or by moving there from wherever the head is now.
func go(key: int, glide := true) -> void:
	if not LIST.has(key):
		return
	var to := pose(key)
	if to.is_empty():
		return
	current = key
	_to = to
	_length = 0.0
	if not glide:
		_apply(_to)
		return
	_from = {"eye": camera.position, "pitch": camera.rotation.x, "yaw": camera.rotation.y, "fov": camera.fov}
	var travel: float = (_from["eye"] as Vector3).distance_to(to["eye"])
	var turn := absf(angle_difference(_from["yaw"], to["yaw"])) + absf(float(to["pitch"]) - float(_from["pitch"]))
	if travel < 0.002 and turn < 0.002 and absf(float(to["fov"]) - float(_from["fov"])) < 0.1:
		_apply(_to)
		return
	_length = clampf(SHORTEST + travel * 0.13 + turn * 0.05, SHORTEST, LONGEST)
	_path = _curve(_from["eye"], to["eye"])
	# the view opens a little on the way, so the eye can see where it is going
	_wide = clampf((travel * 0.6 + turn * 0.25) * 8.0 - 2.0, 0.0, 10.0)
	_time = 0.0


## The head's way from one eye position to another, as a cubic Bezier. Between the seats and the panel it
## stays in the aisle: going forward it moves sideways last, going back it moves sideways first, so that it
## does not pass through a seat. On the way it draws back a little, as a person would.
func _curve(a: Vector3, b: Vector3) -> Array[Vector3]:
	var one := a.lerp(b, 1.0 / 3.0)
	var two := a.lerp(b, 2.0 / 3.0)
	var along := b.z - a.z
	if along > 0.25:
		one.x = a.x
		two.x = a.x
	elif along < -0.25:
		one.x = b.x
		two.x = b.x
	var back := minf(a.distance_to(b) * 0.10, 0.08)
	one.z -= back
	two.z -= back
	return [a, one, two, b]


## How far along the way the head is when the given part of the time has passed.
static func ease_at(t: float) -> float:
	# find the point of the timing curve whose time is t (it only ever runs forwards, so halving finds it)
	var low := 0.0
	var high := 1.0
	var u := t
	for i in 20:
		u = (low + high) / 2.0
		if _bezier(0.0, EASE_A.x, EASE_B.x, 1.0, u) < t:
			low = u
		else:
			high = u
	return _bezier(0.0, EASE_A.y, EASE_B.y, 1.0, u)


static func _bezier(p0: float, p1: float, p2: float, p3: float, u: float) -> float:
	var v := 1.0 - u
	return v * v * v * p0 + 3.0 * v * v * u * p1 + 3.0 * v * u * u * p2 + u * u * u * p3


## How long the move now under way takes, in seconds.
func duration() -> float:
	return _length


func step(delta: float) -> void:
	if _length <= 0.0:
		return
	# a slow frame must not turn the movement into a jump
	_time = minf(_time + minf(delta, 0.05), _length)
	if _time >= _length:
		_length = 0.0
		_apply(_to)
		return
	var s := ease_at(_time / _length)
	var eye := _path[0].bezier_interpolate(_path[1], _path[2], _path[3], s)
	_apply({"eye": eye,
			"pitch": lerpf(_from["pitch"], _to["pitch"], s), "yaw": lerp_angle(_from["yaw"], _to["yaw"], s),
			"fov": minf(lerpf(_from["fov"], _to["fov"], s) + _wide * sin(PI * s), 82.0)})


## The pilot looks or zooms by hand: stop where the head is and leave it to them.
func take_over() -> void:
	_length = 0.0
	current = NONE


## The window changed shape: fit the view again.
func refit() -> void:
	if current != NONE and _length <= 0.0:
		go(current, false)
	elif current != NONE:
		_to = pose(current)


func _apply(p: Dictionary) -> void:
	camera.position = p["eye"]
	camera.rotation = Vector3(p["pitch"], p["yaw"], 0.0)
	camera.fov = p["fov"]
