extends Node3D
## The two sliding windows of the flight deck (FCOM DSC-56-30). They move in two steps, each way:
##   - click the handle: its button is pressed, the handle comes back and the window is drawn straight in;
##   - click again, or click or drag the pull bar: the window slides aft along its track;
##   - past one third open the locking pin holds it: move the pin aft before the window can be closed;
##   - slide it forward, then click the handle once more to push it out into its frame and lock it.
## A red mark shows whenever the window is not locked. The handle and the pull bar can also be dragged or scrolled.
## The window's own panels and pane are lifted out of the model's side wall when the cockpit loads; the model's
## files are not changed. The parts the model lacks (sill, rail, pin, frame and button) are in data/window.
## The travel, the path and the sizes are fitted to the model, not taken from a drawing.

const Hearing := preload("res://scripts/hearing.gd")
const DATA := "res://data/window/"
const TURN := -28.0              # degrees the handle comes back to unlatch
const SPEED := 0.48              # metres a second, at most, when it slides by itself
const POP_SECONDS := 0.45        # to be drawn in from the frame, or pushed back into it
## Where along the track the rollers click, as parts of the travel: the spacing heard in the reference video.
const TICKS: Array[float] = [0.004, 0.059, 0.089, 0.123, 0.157, 0.195, 0.237, 0.28, 0.322, 0.373, 0.428, 0.487,
		0.547, 0.61, 0.674, 0.737, 0.797, 0.852, 0.915, 0.996]
## The pull bar on the sash and the dark grip below it, on the captain's side (the other is its mirror image).
const PULL_AT := Vector3(0.921, 1.782, 11.535)
const GRIP_TOP := Vector3(0.854, 1.775, 11.612)
const GRIP_FOOT := Vector3(0.975, 1.638, 11.577)
const NAMES := {"L": "Captain's", "R": "First officer's"}

## Set by the cockpit's owner.
var say: Callable
var rain: Node
var lamps: Node
signal settled                   # a window has come to rest somewhere new: reflections want taking again

var ok := false
var travel := 0.56
var sides := {}                  # "L" / "R" -> state and parts
var _spec: Dictionary
var _sounds := {}
var _open := 0.0


## Called once the model is in place and before its materials and click surfaces are prepared.
func build(model: Node3D, nodes: Dictionary) -> void:
	var text := FileAccess.get_file_as_string(DATA + "window.json")
	if text.is_empty():
		push_warning("sliding windows: data/window/window.json is missing; the windows stay shut")
		return
	_spec = JSON.parse_string(text)
	travel = _spec["travel"]
	var paint := _paint()
	for S: String in ["L", "R"]:
		var d: Dictionary = _spec["sides"][S]
		var sign_ := 1.0 if S == "L" else -1.0
		var pivot := Node3D.new()
		pivot.name = "WindowSlide_" + S
		model.add_child(pivot)
		var rig := Node3D.new()
		rig.name = "WindowHandle_" + S
		pivot.add_child(rig)
		var glass: MeshInstance3D = null
		for node_name: String in d["split"]:
			var mi := nodes.get(node_name) as MeshInstance3D
			if mi == null:
				push_warning("sliding windows: %s is not in the model" % node_name)
				continue
			var part := _split(mi, d["split"][node_name], model)
			if part == null:
				continue
			part.name = "%s_SLIDE_%s" % [node_name, S]
			pivot.add_child(part)
			part.global_transform = mi.global_transform
			if node_name.contains("WINDSHIELD"):
				part.set_meta("slide", sign_)
				glass = part
		for node_name: String in d["whole"]:
			var node := nodes.get(node_name) as Node3D
			if node != null:
				node.reparent(rig if node_name.begins_with("HANDLE_") else pivot)
		var made := _load(S, paint)
		if made.size() < 4:
			push_warning("sliding windows: window_%s.glb is incomplete" % S)
			continue
		for key: String in made:
			(made[key] as Node).name = "WINDOW_%s_%s" % [key, S]
		model.add_child(made["FIXED"])
		model.add_child(made["PIN"])
		pivot.add_child(made["FRAME"])
		rig.add_child(made["BUTTON"])
		var marker := _marker(_v(d["marker"]), _v(d["marker_normal"]))
		marker.name = "WINDOW_MARKER_" + S
		pivot.add_child(marker)
		var side := {"S": S, "s": sign_, "bar": null, "pivot": pivot, "rig": rig, "fixed": made["FIXED"], "pin": made["PIN"],
				"button": made["BUTTON"], "marker": marker, "hinge": _v(d["hinge"]), "top": _v(d["handle_top"]),
				"pin_at": _v(d["pin"]), "pin_dir": _v(d["pin_dir"]), "glass": glass}
		_shut(side)
		sides[S] = side
		nodes["WINDOW_HANDLE_" + S] = made["BUTTON"]
		nodes["WINDOW_PIN_" + S] = made["PIN"]
		var pull := _pull_bar(S, sign_)
		pivot.add_child(pull)
		side["bar"] = pull
		nodes["WINDOW_PULL_" + S] = pull
	ok = sides.size() == 2


## What the pointer finds on the pull bar and the grip under it. Both ride with the window.
func _pull_bar(S: String, sign_: float) -> MeshInstance3D:
	var mirror := Vector3(sign_, 1.0, 1.0)
	var knob := SphereMesh.new()
	knob.radius = 0.02
	knob.height = 0.04
	var holder := MeshInstance3D.new()
	holder.name = "WINDOW_PULL_AREA_" + S
	var mesh := ArrayMesh.new()
	var arrays := knob.get_mesh_arrays()
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	for i in points.size():
		points[i] += PULL_AT * mirror
	arrays[Mesh.ARRAY_VERTEX] = points
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	holder.mesh = mesh
	var unseen := StandardMaterial3D.new()       # never drawn: the model's own bar is what is seen
	unseen.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	unseen.albedo_color = Color(0, 0, 0, 0)
	mesh.surface_set_material(0, unseen)
	holder.layers = 0
	holder.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return holder


## Called after the cockpit has made its click surfaces: the handle, its button and the pin answer to the pointer.
func tag() -> void:
	for S: String in sides:
		var side: Dictionary = sides[S]
		for body: Node in (side["rig"] as Node).find_children("*", "StaticBody3D", true, false):
			body.set_meta("control", "WINDOW_HANDLE_" + S)
		var pin: MeshInstance3D = side["pin"]
		for body: Node in pin.find_children("*", "StaticBody3D", true, false):
			body.set_meta("control", "WINDOW_PIN_" + S)
		# the knob is very small: give the pointer something a little larger to find
		var body := StaticBody3D.new()
		body.collision_layer = 1
		body.collision_mask = 0
		body.set_meta("control", "WINDOW_PIN_" + S)
		var ball := SphereShape3D.new()
		ball.radius = 0.018
		var shape := CollisionShape3D.new()
		shape.shape = ball
		shape.position = side["pin_at"]
		body.add_child(shape)
		pin.add_child(body)
		var bar := StaticBody3D.new()
		bar.collision_layer = 1
		bar.collision_mask = 0
		bar.set_meta("control", "WINDOW_PULL_" + S)
		var mirror := Vector3(side["s"], 1.0, 1.0)
		var round_ := SphereShape3D.new()
		round_.radius = 0.042
		var at_bar := CollisionShape3D.new()
		at_bar.shape = round_
		at_bar.position = PULL_AT * mirror
		bar.add_child(at_bar)
		var top := GRIP_TOP * mirror
		var foot := GRIP_FOOT * mirror
		var long := CapsuleShape3D.new()
		long.radius = 0.024
		long.height = top.distance_to(foot) + 0.048
		var along := CollisionShape3D.new()
		along.shape = long
		var up := (top - foot).normalized()
		var across := up.cross(Vector3.BACK).normalized()
		along.transform = Transform3D(Basis(across, up, across.cross(up)), (top + foot) * 0.5)
		bar.add_child(along)
		(side["bar"] as Node).add_child(bar)


func _ready() -> void:
	if not ok:
		return
	var names := ["unlock", "stop", "lock", "pin"]
	for i in TICKS.size():
		names.append("tick%02d" % i)
	for name: String in names:
		var wave := AudioStreamWAV.load_from_file(DATA + "snd_%s.wav" % name)
		if wave == null:
			push_warning("sliding windows: data/window/snd_%s.wav is missing" % name)
		_sounds[name] = wave
	for S: String in sides:
		var side: Dictionary = sides[S]
		var one := _player()
		var rollers: Array[AudioStreamPlayer3D] = []
		for i in 4:                 # the clicks overlap as they die away
			rollers.append(_player())
		side["one"] = one
		side["rollers"] = rollers
		side["next"] = 0
		_place(side)


func _player() -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
	p.attenuation_filter_db = 0.0
	p.bus = "Cockpit"          # made by sound.gd a moment later; looked up when a sound plays
	add_child(p)
	return p


static func _v(a: Array) -> Vector3:
	return Vector3(a[0], a[1], a[2])


# ---------------------------------------------------------------- building

## Takes the listed triangles (by their middles, in the cockpit's space) out of "mi" and returns them as a part of
## their own, or null if none were found.
func _split(mi: MeshInstance3D, middles: Array, model: Node3D) -> MeshInstance3D:
	var wanted := {}
	for i in range(0, middles.size(), 3):
		wanted[Vector3i((Vector3(middles[i], middles[i + 1], middles[i + 2]) * 1000.0).round())] = true
	var to_model := model.global_transform.affine_inverse() * mi.global_transform
	var rest := ArrayMesh.new()
	var taken := ArrayMesh.new()
	var found := 0
	for s in mi.mesh.get_surface_count():
		var arrays := mi.mesh.surface_get_arrays(s)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var order: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var keep := PackedInt32Array()
		var move := PackedInt32Array()
		for t in range(0, order.size(), 3):
			var middle: Vector3 = to_model * ((points[order[t]] + points[order[t + 1]] + points[order[t + 2]]) / 3.0)
			if _near(wanted, middle):
				move.append(order[t])
				move.append(order[t + 1])
				move.append(order[t + 2])
			else:
				keep.append(order[t])
				keep.append(order[t + 1])
				keep.append(order[t + 2])
		found += move.size() / 3
		var material := mi.mesh.surface_get_material(s)
		_add(rest, arrays, keep, material)
		_add(taken, arrays, move, material)
	if found == 0:
		push_warning("sliding windows: nothing to lift out of %s" % mi.name)
		return null
	mi.mesh = rest
	var part := MeshInstance3D.new()
	part.mesh = taken
	part.set_meta("triangles", found)
	return part


static func _near(wanted: Dictionary, middle: Vector3) -> bool:
	var at := middle * 1000.0
	var key := Vector3i(at.round())
	if wanted.has(key):
		return true
	# rounding can fall either side of a half millimetre
	for x in [-1, 0, 1]:
		for y in [-1, 0, 1]:
			for z in [-1, 0, 1]:
				if wanted.has(key + Vector3i(x, y, z)):
					return true
	return false


## Adds the triangles "order" of a surface to "mesh", with only the corners they use.
static func _add(mesh: ArrayMesh, arrays: Array, order: PackedInt32Array, material: Material) -> void:
	if order.is_empty():
		return
	var count: int = (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	var renumber := PackedInt32Array()
	renumber.resize(count)
	renumber.fill(-1)
	var used := PackedInt32Array()
	var fresh := PackedInt32Array()
	fresh.resize(order.size())
	for i in order.size():
		var old := order[i]
		if renumber[old] < 0:
			renumber[old] = used.size()
			used.append(old)
		fresh[i] = renumber[old]
	var made := []
	made.resize(Mesh.ARRAY_MAX)
	for k in Mesh.ARRAY_MAX:
		if arrays[k] == null or k == Mesh.ARRAY_INDEX:
			continue
		var from: Variant = arrays[k]
		var each: int = from.size() / count
		if each < 1:
			continue
		var to: Variant = from.duplicate()
		to.resize(used.size() * each)
		for n in used.size():
			for j in each:
				to[n * each + j] = from[used[n] * each + j]
		made[k] = to
	made[Mesh.ARRAY_INDEX] = fresh
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, made)
	mesh.surface_set_material(mesh.get_surface_count() - 1, material)


## The baked paint of the added parts.
func _paint() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.resource_name = "window_paint"
	m.albedo_texture = _picture("window_albedo.png", false)
	var packed := _picture("window_orm.png", false)
	m.roughness = 1.0
	m.roughness_texture = packed
	m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	m.metallic = 1.0
	m.metallic_texture = packed
	m.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_BLUE
	m.ao_enabled = true
	m.ao_texture = packed
	m.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	m.normal_enabled = true
	m.normal_texture = _picture("window_normal.png", true)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m


static func _picture(file: String, normals: bool) -> ImageTexture:
	var image := Image.new()
	if image.load_png_from_buffer(FileAccess.get_file_as_bytes(DATA + file)) != OK:
		push_error("sliding windows: picture missing: " + file)
		image = Image.create_empty(4, 4, false, Image.FORMAT_RGB8)
		image.fill(Color(0.5, 0.5, 1.0) if normals else Color(0.4, 0.45, 0.5))
	image.generate_mipmaps(normals)
	return ImageTexture.create_from_image(image)


## FIXED, PIN, FRAME and BUTTON, all modelled in the cockpit's own space.
func _load(S: String, paint: StandardMaterial3D) -> Dictionary:
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	var made := {}
	if document.append_from_file(DATA + "window_%s.glb" % S, state) != OK:
		return made
	var scene := document.generate_scene(state)
	for mi: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
		var key := String(mi.name).get_slice("_", 0)
		var part := MeshInstance3D.new()
		part.mesh = mi.mesh
		for i in part.mesh.get_surface_count():
			part.mesh.surface_set_material(i, paint)
		made[key] = part
	scene.free()
	return made


## The red mark beside the handle: in sight whenever the window is not locked.
func _marker(at: Vector3, normal: Vector3) -> MeshInstance3D:
	var red := StandardMaterial3D.new()
	red.resource_name = "window_marker"
	red.albedo_color = Color(0.62, 0.05, 0.05)
	red.roughness = 0.45
	var box := BoxMesh.new()
	box.size = Vector3(0.008, 0.0016, 0.018)
	var arrays := box.get_mesh_arrays()
	var up := normal.normalized()
	var along := Vector3.BACK - up * up.dot(Vector3.BACK)
	along = along.normalized()
	var place := Transform3D(Basis(up.cross(along), up, along), at + up * 0.0009)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	for i in points.size():
		points[i] = place * points[i]
		normals[i] = place.basis * normals[i]
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TANGENT] = null
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, red)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	return mi


# ---------------------------------------------------------------- behaviour

func _shut(side: Dictionary) -> void:
	side.merge({"pop": 0.0, "pop_to": 0.0, "closing": false, "at": 0.0, "target": 0.0, "turn": 0.0, "turn_to": 0.0, "pin_back": 0.0, "pin_to": 0.0,
			"press": 0.0, "speed": 0.0, "held": false, "moving": false, "told": false, "warned": 0.0,
			"shown": Vector3.INF, "was": 0.0, "popped_was": 0.0}, true)


## Every window shut and locked at once: cold and dark.
func reset() -> void:
	for S: String in sides:
		_shut(sides[S])
		if sides[S].has("one"):
			_place(sides[S])
	_outside()
	settled.emit()


func travelled(S: String) -> float:
	return sides[S]["at"] if sides.has(S) else 0.0


func drawn_in(S: String) -> float:
	return sides[S]["pop"] if sides.has(S) else 0.0


func locked(S: String) -> bool:
	return sides.has(S) and sides[S]["at"] <= 0.0 and sides[S]["pop"] <= 0.0 and sides[S]["turn_to"] < 0.5


func pin_is_aft(S: String) -> bool:
	return sides.has(S) and sides[S]["pin_to"] > 0.5


## Where a window has got to, from where it sits when shut: first straight in from the fuselage ("pop", 0 to 1),
## then aft and a little down ("at", in metres).
func offset(sign_: float, at: float, pop: float) -> Vector3:
	var a := deg_to_rad(float(_spec["slant_deg"]))
	var k := smoothstep(0.0, 1.0, pop)
	return Vector3(sign_ * (-float(_spec["inset"]) * k + sin(a) * at), -float(_spec["drop"]) * at, -cos(a) * at)


func _where(side: Dictionary) -> Vector3:
	return offset(side["s"], side["at"], side["pop"])


## Past one third open with the pin forward, the window cannot move forward.
func _held_by_pin(side: Dictionary) -> bool:
	return side["pin_to"] < 0.5 and side["at"] > float(_spec["pin_stop"]) + 0.001


func _tell(text: String) -> void:
	if say.is_valid():
		say.call(text)


func _sound(side: Dictionary, name: String) -> void:
	var p := side.get("one") as AudioStreamPlayer3D
	if p == null:
		return
	p.stream = Hearing.fit(_sounds[name])
	p.position = (side["top"] as Vector3) + _where(side)
	p.play()


func _unlatch(side: Dictionary) -> void:
	if side["turn_to"] > 0.5:
		return
	side["press"] = 1.0
	side["turn_to"] = 1.0
	side["closing"] = false
	_sound(side, "unlock")


func _blocked(side: Dictionary) -> void:
	if side["warned"] > 0.0:
		return
	side["warned"] = 1.5
	side["turn"] = 0.8             # the handle gives a little and comes back
	_sound(side, "stop")
	_tell("The locking pin is holding the window open\nClick the pin to move it aft, then close")


func _slide_open(side: Dictionary) -> void:
	side["closing"] = false
	side["pop_to"] = 1.0
	side["target"] = travel


func _slide_shut(side: Dictionary) -> void:
	if _held_by_pin(side):
		_blocked(side)
		return
	side["closing"] = true
	side["target"] = 0.0


## The last step home: out into the frame, and the handle latches.
func _seat(side: Dictionary) -> void:
	side["pop_to"] = 0.0
	side["target"] = 0.0


## The handle: one click, one step.
func _click_handle(side: Dictionary) -> void:
	if side["at"] <= 0.0:
		if side["turn_to"] < 0.5:                        # shut and locked: draw it in
			_unlatch(side)
			side["pop_to"] = 1.0
			_tell("Window unlocked and drawn in\nClick again, or use the pull bar, to slide it aft")
		elif side["target"] > 0.0:                       # just set off: turn back
			_slide_shut(side)
		elif side["closing"] or side["pop_to"] < 0.5:    # back at the front: lock it
			if side["pop_to"] < 0.5:
				side["pop_to"] = 1.0
			else:
				_seat(side)
		else:                                            # drawn in: slide it open
			_slide_open(side)
	elif side["target"] < side["at"] - 0.002:            # on its way shut: open again
		_slide_open(side)
	else:
		_slide_shut(side)


## The pull bar slides an unlocked window: aft, or forward again from fully open.
func _click_bar(side: Dictionary) -> void:
	if side["turn_to"] < 0.5 or side["pop_to"] < 0.5:
		_tell("The window is locked\nUnlock it with the handle first")
		return
	var at: float = side["at"]
	var goal: float = side["target"]
	if goal > at + 0.002:                                # sliding open: stop there
		side["target"] = at
	elif at >= travel - 0.002:
		_slide_shut(side)
	else:
		_slide_open(side)


func _click_pin(side: Dictionary) -> void:
	if side["at"] <= 0.0 and side["pop"] <= 0.02:
		return
	side["pin_to"] = 0.0 if side["pin_to"] > 0.5 else 1.0
	_sound(side, "pin")
	_tell("Locking pin aft: the window can be closed" if side["pin_to"] > 0.5
			else "Locking pin forward: it will hold the window open")


func _side_of(node: String) -> Dictionary:
	return sides.get(node.right(1), {})


func _holds(node: String) -> bool:
	return node.begins_with("WINDOW_HANDLE") or node.begins_with("WINDOW_PULL")


## The mouse has taken hold of the handle, the pull bar or the pin.
func grab(node: String) -> void:
	var side := _side_of(node)
	if not side.is_empty() and _holds(node):
		side["held"] = true
		side["target"] = side["at"]
		side["pop_to"] = side["pop"]


## The mouse, holding the handle or the bar, has moved: the window follows it.
func drag(camera: Camera3D, node: String, relative: Vector2) -> void:
	var side := _side_of(node)
	if side.is_empty() or not side["held"]:
		return
	var from := (side["top"] as Vector3) if node.begins_with("WINDOW_HANDLE") else PULL_AT * Vector3(side["s"], 1.0, 1.0)
	var here: Vector3 = from + _where(side)
	var a := deg_to_rad(float(_spec["slant_deg"]))
	var along := Vector3(side["s"] * sin(a), -float(_spec["drop"]), -cos(a))
	if side["pop"] < 0.999:                             # still in the frame: inward and rearward
		along = Vector3(-side["s"], 0.0, -1.0).normalized()
	if camera.is_position_behind(here) or camera.is_position_behind(here + along * 0.1):
		return
	var way := camera.unproject_position(here + along * 0.1) - camera.unproject_position(here)
	if way.length() < 4.0:
		return
	_push(side, relative.dot(way) / way.length_squared() * 0.1, node.begins_with("WINDOW_PULL"))


## Moves a window by hand: positive is aft, opening. Drawing it out of the frame comes first; the last push home
## is the handle's alone.
func _push(side: Dictionary, by: float, bar: bool) -> void:
	if by > 0.0:
		if bar and side["turn_to"] < 0.5:
			if side["warned"] <= 0.0:
				side["warned"] = 1.5
				_tell("The window is locked\nUnlock it with the handle first")
			return
		_unlatch(side)
		side["closing"] = false
		if side["pop"] < 1.0:
			side["pop"] = minf(side["pop"] + by / float(_spec["inset"]), 1.0)
			side["pop_to"] = side["pop"]
			return
	if side["turn_to"] < 0.5:
		return
	if by < 0.0 and side["at"] <= 0.0:
		if not bar:
			side["pop"] = maxf(side["pop"] + by / float(_spec["inset"]), 0.0)
			side["pop_to"] = side["pop"]
		return
	if by < 0.0 and _held_by_pin(side):
		if by < -0.004:
			_blocked(side)
		return
	var to := clampf(side["at"] + by, 0.0, travel)
	if to <= 0.0 and side["at"] > 0.0:
		side["closing"] = true
		_sound(side, "stop")
	elif to >= travel and side["at"] < travel:
		_sound(side, "stop")
	side["at"] = to
	side["target"] = to


func release(node: String, clicked: bool) -> void:
	var side := _side_of(node)
	if side.is_empty():
		return
	side["held"] = false
	if node.begins_with("WINDOW_PIN"):
		if clicked:
			_click_pin(side)
		return
	if clicked:
		if node.begins_with("WINDOW_PULL"):
			_click_bar(side)
		else:
			_click_handle(side)
		return
	side["target"] = side["at"]
	if side["at"] < 0.006:
		side["target"] = 0.0
	if side["turn_to"] > 0.5 and side["at"] <= 0.0:     # let go part way out of the frame: settle one way
		side["pop_to"] = 1.0 if side["pop"] >= 0.5 else 0.0


func scroll(node: String, steps: float) -> void:
	var side := _side_of(node)
	if side.is_empty() or not _holds(node):
		return
	var bar := node.begins_with("WINDOW_PULL")
	if side["at"] <= 0.0:                               # the first and last steps go in one notch
		if steps > 0.0 and side["pop_to"] < 0.5:
			if bar and side["turn_to"] < 0.5:
				_click_bar(side)
				return
			_unlatch(side)
			side["pop_to"] = 1.0
			return
		if steps < 0.0:
			if not bar and side["turn_to"] > 0.5:
				_seat(side)
			return
	if side["pop"] >= 0.999:
		_push(side, steps * 0.04, bar)


func describe(node: String) -> String:
	var side := _side_of(node)
	if side.is_empty():
		return ""
	var who: String = NAMES[side["S"]]
	if node.begins_with("WINDOW_PIN"):
		return "%s window locking pin (%s)\nclick to move it %s" % [who, "aft" if side["pin_to"] > 0.5 else "forward",
				"forward" if side["pin_to"] > 0.5 else "aft"]
	var state := "%d%% open" % roundi(side["at"] / travel * 100.0)
	if locked(side["S"]):
		state = "shut and locked"
	elif side["at"] <= 0.0:
		state = "unlocked, drawn in" if side["pop"] >= 0.5 else "unlocked"
	if node.begins_with("WINDOW_PULL"):
		return "%s window pull bar: %s\nclick or drag to slide the window" % [who, state]
	return "%s window handle: %s\nclick for the next step, or drag it" % [who, state]


func _process(delta: float) -> void:
	if not ok:
		return
	var step := minf(delta, 0.05)
	var changed := false
	for S: String in sides:
		var side: Dictionary = sides[S]
		side["press"] = move_toward(side["press"], 0.0, step / 0.3)
		side["turn"] = move_toward(side["turn"], side["turn_to"], step / 0.22)
		side["pin_back"] = move_toward(side["pin_back"], side["pin_to"], step / 0.15)
		side["warned"] = maxf(side["warned"] - step, 0.0)
		# step one: out of the frame, or back into it (only ever with the window fully forward)
		if not side["held"] and side["at"] <= 0.0 and side["pop"] != side["pop_to"] \
				and (side["turn"] >= 0.95 or side["pop"] > 0.0):
			side["pop"] = move_toward(side["pop"], side["pop_to"], step / POP_SECONDS)
		# step two: along the track
		var at: float = side["at"]
		var goal: float = side["target"]
		if not side["held"] and absf(goal - at) > 0.00001 and side["pop"] >= 0.999:
			var want := minf(SPEED, sqrt(2.4 * absf(goal - at)) + 0.03)
			side["speed"] = move_toward(side["speed"], want, step * 1.8)
			side["at"] = move_toward(at, goal, side["speed"] * step)
			if side["at"] == goal:
				side["speed"] = 0.0
				if goal >= travel or goal <= 0.0:
					_sound(side, "stop")
		else:
			side["speed"] = 0.0
		at = side["at"]
		# shut, and the hand is off it: the handle goes forward and the latch takes
		if at <= 0.0 and side["pop"] <= 0.0 and side["pop_to"] <= 0.0 and side["turn_to"] > 0.5 and not side["held"]:
			side["turn_to"] = 0.0
			_sound(side, "lock")
			side["pin_to"] = 0.0          # the pin springs forward again, ready for the next time
			side["told"] = false
			side["closing"] = false
			_tell("%s window shut and locked" % NAMES[S])
			changed = true
		if at > float(_spec["pin_stop"]) and side["pin_to"] < 0.5 and not side["told"] and side["target"] <= at + 0.001:
			side["told"] = true
			_tell("%s window open: the locking pin holds it" % NAMES[S])
		# the rollers click as the sash passes each place on its track, so their pace follows the window's
		var from: float = side["was"]
		var gone := absf(at - from)
		var drawn := absf(float(side["pop"]) - float(side["popped_was"]))
		side["was"] = at
		side["popped_was"] = side["pop"]
		if gone > 0.00002:
			_rattle(side, from, at)
		if gone > 0.00002 or drawn > 0.0001:
			side["moving"] = true
		elif side["moving"] and not side["held"]:
			side["moving"] = false
			changed = true
		_place(side)
	_outside()
	if changed:
		settled.emit()


func _rattle(side: Dictionary, from: float, to: float) -> void:
	var rollers: Array = side.get("rollers", [])
	if rollers.is_empty():
		return
	var heard := 0
	for i in TICKS.size():
		var x := TICKS[i] * travel
		if x > minf(from, to) and x <= maxf(from, to) and heard < 2:
			heard += 1
			var p := rollers[side["next"]] as AudioStreamPlayer3D
			side["next"] = (int(side["next"]) + 1) % rollers.size()
			p.stream = Hearing.fit(_sounds["tick%02d" % i])
			p.position = (side["top"] as Vector3) + _where(side)
			p.pitch_scale = randf_range(0.97, 1.03)
			p.volume_db = randf_range(-1.5, 0.0)
			p.play()


## Puts every part of a window where its state says.
func _place(side: Dictionary) -> void:
	var at: float = side["at"]
	var move := _where(side)
	var away: bool = at > 0.0015 or side["pop"] > 0.01
	(side["pivot"] as Node3D).position = move
	var turned := Basis(Vector3.RIGHT, deg_to_rad(TURN) * smoothstep(0.0, 1.0, side["turn"]))
	var hinge: Vector3 = side["hinge"]
	(side["rig"] as Node3D).transform = Transform3D(turned, hinge - turned * hinge)
	var axis := ((side["top"] as Vector3) - hinge).normalized()
	(side["button"] as Node3D).position = -axis * 0.004 * sin(PI * minf(side["press"], 1.0))
	(side["pin"] as Node3D).position = (side["pin_dir"] as Vector3) * 0.016 * side["pin_back"]
	(side["fixed"] as Node3D).visible = away
	(side["pin"] as Node3D).visible = away
	(side["marker"] as Node3D).visible = at > 0.0 or side["pop"] > 0.0 or side["turn"] > 0.05
	if side["shown"] != move:
		side["shown"] = move
		var glass := side["glass"] as MeshInstance3D
		if glass != null and glass.get_surface_override_material(0) is ShaderMaterial:
			(glass.get_surface_override_material(0) as ShaderMaterial).set_shader_parameter("slid", move)
		if rain != null:
			rain.slide(side["s"], move)
		if lamps != null:
			lamps.carry("EFB " + String(side["S"]), move)


## How open the flight deck is to the air outside, 0 to 1.
func openness() -> float:
	var most := 0.0
	for S: String in sides:
		var at: float = sides[S]["at"]
		var along := clampf(at / 0.1, 0.0, 1.0) * (0.45 + 0.55 * at / travel)
		most = maxf(most, maxf(along, 0.3 * float(sides[S]["pop"])))
	return most


## Sounds from outside come through the hull muffled; through an open window they come in clear.
func _outside() -> void:
	var open := openness()
	if absf(open - _open) < 0.004 and not (open == 0.0 and _open > 0.0):
		return
	_open = open
	var bus := AudioServer.get_bus_index("Outside")
	if bus < 0:
		return
	AudioServer.set_bus_volume_db(bus, 9.0 * open)
	for i in AudioServer.get_bus_effect_count(bus):
		var hull := AudioServer.get_bus_effect(bus, i) as AudioEffectLowPassFilter
		if hull != null:
			hull.cutoff_hz = 1400.0 * pow(11.0, open)
