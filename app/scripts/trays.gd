extends Node3D
## The pilots' tray tables: the whole module under the lower display units (the blocks, the slot and the folded
## leaf in it) is a drawer. It was cut out of FlyByWire's panel in Blender, rebuilt behind its front and
## retextured; here the panel's own copy of those triangles is removed when the model loads and the module
## from tray_L.glb runs in a dark bay in its place.
##   - click the tray's edge in the slot (or drag it): the drawer runs out toward the pilot;
##   - click the tray once it is out (or scroll over it): leaf B comes up over its hinge, doubling the depth;
##   - fold it back the same way, then push the drawer home.
## The leaf must be folded before the drawer can go in. Travel and the hidden sizes are fitted to the model,
## not taken from a drawing; the sounds are synthesised and provisional.

const Hearing := preload("res://scripts/hearing.gd")
const DATA := "res://data/tray/"
const SLIDE_SECONDS := 0.55
const FLIP_SECONDS := 0.65
const NAMES := {"L": "Captain's", "R": "First officer's"}
const LEAF_Z := 0.170             # depth of a leaf, metres
const MATERIALS := {              # surface name in the model file -> maps, tile in metres lives in the UVs
	"plastic": "plastic", "steel": "steel", "rubber": "rubber", "liner": "liner", "arm": "arm"}
const TILE := 0.10                # the plastic's tile, metres: the lifted edges use it in box mapping

## Set by the cockpit's owner.
var say: Callable
signal settled                    # a tray has come to rest somewhere new: reflections want taking again

var ok := false
var sides := {}
var _spec: Dictionary
var _sounds := {}
var _paints := {}


## Called once the model is in place, before the cockpit makes its materials and click surfaces.
func build(model: Node3D, nodes: Dictionary) -> void:
	var text := FileAccess.get_file_as_string(DATA + "tray.json")
	if text.is_empty():
		push_warning("trays: data/tray/tray.json is missing; the trays stay stowed")
		return
	_spec = JSON.parse_string(text)
	for S: String in _spec["sides"]:
		var d: Dictionary = _spec["sides"][S]
		var root := Node3D.new()
		root.name = "Tray_" + S
		root.position = _v(d["at"])
		if d.get("mirror", false):
			root.scale = Vector3(-1.0, 1.0, 1.0)
		model.add_child(root)
		var parts := _load()
		if parts.size() < 3:
			push_warning("trays: tray_L.glb is incomplete")
			continue
		var housing: MeshInstance3D = parts["HOUSING"]
		housing.name = "TRAY_HOUSING_" + S
		root.add_child(housing)
		var slide := Node3D.new()
		slide.name = "TraySlide_" + S
		root.add_child(slide)
		var drawer: MeshInstance3D = parts["DRAWER"]
		drawer.name = "TRAY_DRAWER_" + S
		slide.add_child(drawer)
		var hinge := Node3D.new()
		hinge.name = "TrayHinge_" + S
		hinge.rotation = Vector3(PI, 0.0, 0.0)      # stowed: leaf B lies folded back over leaf A
		slide.add_child(hinge)
		var flap: MeshInstance3D = parts["FLAP"]
		flap.name = "TRAY_FLAP_" + S
		hinge.add_child(flap)
		# the model's own front edge: leaf A's lip and the knuckles ride the drawer, leaf B's edge rides the hinge
		var edges: Array[MeshInstance3D] = []
		for node_name: String in d.get("split", {}):
			var mi := nodes.get(node_name) as MeshInstance3D
			if mi == null:
				push_warning("trays: %s is not in the model" % node_name)
				continue
			var lists: Dictionary = d["split"][node_name]
			var cut := _split(mi, model, lists)
			if not lists.has("drop") or cut.is_empty() and (lists as Dictionary).size() > 1:
				push_warning("trays: the tray module was not found in %s" % node_name)
			for key: String in cut:
				var part: MeshInstance3D = cut[key]
				part.name = "TRAY_EDGE_%s_%s" % [key, S]
				(slide if key == "A" else hinge).add_child(part)
				part.global_transform = mi.global_transform
				edges.append(part)
		var at_handle := Node3D.new()                # where the pointer finds the drawer and the leaf: for lookups
		at_handle.name = "TRAY_HANDLE_AT_" + S
		at_handle.position = Vector3(0.0, -0.008, 0.001)
		slide.add_child(at_handle)
		var at_leaf := Node3D.new()
		at_leaf.name = "TRAY_FLAP_AT_" + S
		at_leaf.position = Vector3(0.0, -0.0115, -0.10)
		hinge.add_child(at_leaf)
		nodes["TRAY_HANDLE_" + S] = at_handle
		nodes["TRAY_FLAP_" + S] = at_leaf
		sides[S] = {"S": S, "root": root, "slide": slide, "hinge": hinge, "drawer": drawer, "flap": flap,
				"edges": edges, "at_leaf": at_leaf,
				"pull": 0.0, "pull_to": 0.0, "fold": 0.0, "fold_to": 0.0, "held": false, "moving": false,
				"warned": 0.0}
		_place(sides[S])
	ok = sides.size() > 0


## After the cockpit has made its click surfaces: the parts that move answer as the tray, and the
## lifted edges take the tray's own finish instead of the panel's.
func tag() -> void:
	var edge_paint := _edge_paint()
	for S: String in sides:
		var side: Dictionary = sides[S]
		for part: MeshInstance3D in side["edges"]:
			part.material_override = edge_paint
		for pair: Array in [[side["slide"], "TRAY_HANDLE_"], [side["hinge"], "TRAY_FLAP_"]]:
			for body: Node in (pair[0] as Node).find_children("*", "StaticBody3D", true, false):
				var on_flap := (side["hinge"] as Node).is_ancestor_of(body)
				body.set_meta("control", ("TRAY_FLAP_" if on_flap else "TRAY_HANDLE_") + S)


## Splits the triangles named by their middles (model space) out of "mi": one mesh per list; "drop" is discarded.
static func _split(mi: MeshInstance3D, model: Node3D, lists: Dictionary) -> Dictionary:
	var wanted := {}
	for key: String in lists:
		var m: Array = lists[key]
		for i in range(0, m.size(), 3):
			wanted[Vector3i((Vector3(m[i], m[i + 1], m[i + 2]) * 10000.0).round())] = key
	var to_model := model.global_transform.affine_inverse() * mi.global_transform
	var rest := ArrayMesh.new()
	var made := {}
	for key: String in lists:
		made[key] = ArrayMesh.new()
	var found := {}
	for s in mi.mesh.get_surface_count():
		var arrays := mi.mesh.surface_get_arrays(s)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var order: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var keep := PackedInt32Array()
		var marks := PackedStringArray()          # which list each triangle goes to, "" for the panel
		for t in range(0, order.size(), 3):
			var middle: Vector3 = to_model * ((points[order[t]] + points[order[t + 1]] + points[order[t + 2]]) / 3.0)
			var key := _which(wanted, middle)
			marks.append(key)
			if key == "":
				keep.append(order[t])
				keep.append(order[t + 1])
				keep.append(order[t + 2])
			else:
				found[key] = int(found.get(key, 0)) + 1
		var move := {}
		for key: String in lists:
			var picked := PackedInt32Array()
			for n in marks.size():
				if marks[n] == key:
					picked.append(order[n * 3])
					picked.append(order[n * 3 + 1])
					picked.append(order[n * 3 + 2])
			move[key] = picked
		var material := mi.mesh.surface_get_material(s)
		_add(rest, arrays, keep, material)
		for key: String in lists:
			_add(made[key], arrays, move[key], material)
	var out := {}
	if found.is_empty():
		return out
	mi.mesh = rest
	for key: String in lists:
		if key == "drop" or not found.has(key):
			continue
		var part := MeshInstance3D.new()
		part.mesh = made[key]
		part.set_meta("triangles", found[key])
		out[key] = part
	return out


static func _which(wanted: Dictionary, middle: Vector3) -> String:
	var key := Vector3i((middle * 10000.0).round())
	if wanted.has(key):
		return wanted[key]
	for x in [-1, 0, 1]:
		for y in [-1, 0, 1]:
			for z in [-1, 0, 1]:
				var k := key + Vector3i(x, y, z)
				if wanted.has(k):
					return wanted[k]
	return ""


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


func _ready() -> void:
	if not ok:
		return
	for name: String in ["slide_out", "slide_in", "stop", "flip_open", "flip_shut", "flat", "latch", "grab"]:
		var wave := AudioStreamWAV.load_from_file(DATA + "snd_%s.wav" % name)
		if wave == null:
			push_warning("trays: data/tray/snd_%s.wav is missing" % name)
		_sounds[name] = wave
	for S: String in sides:
		var side: Dictionary = sides[S]
		var players: Array[AudioStreamPlayer3D] = []
		for i in 3:
			var p := AudioStreamPlayer3D.new()
			p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
			p.attenuation_filter_db = 0.0
			p.bus = "Cockpit"
			add_child(p)
			players.append(p)
		side["players"] = players
		side["next"] = 0


static func _v(a: Array) -> Vector3:
	return Vector3(a[0], a[1], a[2])


# ---------------------------------------------------------------- building

func _load() -> Dictionary:
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	var made := {}
	if document.append_from_file(DATA + "tray_L.glb", state) != OK:
		return made
	var scene := document.generate_scene(state)
	for mi: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
		var key := String(mi.name).replace("TRAY_", "").get_slice("_", 0).get_slice(".", 0)
		var part := MeshInstance3D.new()
		part.mesh = mi.mesh
		for i in part.mesh.get_surface_count():
			var old := part.mesh.surface_get_material(i)
			var label := String(old.resource_name) if old != null else ""
			part.mesh.surface_set_material(i, _paint(label))
		made[key] = part
	scene.free()
	return made


## One painted surface, from its maps: albedo, packed (occlusion, roughness, metal) and normal.
func _paint(label: String) -> StandardMaterial3D:
	var key := "plastic"
	for k: String in MATERIALS:
		if label.begins_with(k):
			key = k
	if _paints.has(key):
		return _paints[key]
	var shared := "plastic" if key == "arm" else key      # the support arms: the plastic's grain in light grey
	var m := StandardMaterial3D.new()
	m.resource_name = "tray_" + key
	m.albedo_texture = _picture(key + "_a", false)
	var packed := _picture(shared + "_orm", false)
	m.roughness = 1.0
	m.roughness_texture = packed
	m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	m.metallic = 1.0
	m.metallic_texture = packed
	m.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_BLUE
	m.metallic_specular = 0.5
	m.ao_enabled = true
	m.ao_texture = packed
	m.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	m.normal_enabled = true
	m.normal_texture = _picture(shared + "_n", true)
	m.normal_scale = 1.0
	m.vertex_color_use_as_albedo = true         # wear: lighter where an edge turns
	m.vertex_color_is_srgb = true
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_paints[key] = m
	return m


## The tray's finish for the model's own edge pieces: their UVs point into the panel's atlas, so the plastic's
## maps are laid on by box mapping in the part's own space instead. No wear colours: a flat mid tone.
func _edge_paint() -> StandardMaterial3D:
	var m := (_paint("plastic").duplicate() as StandardMaterial3D)
	m.resource_name = "tray_edge"
	m.uv1_triplanar = true
	m.uv1_world_triplanar = false
	m.uv1_triplanar_sharpness = 4.0
	m.uv1_scale = Vector3.ONE / TILE
	m.vertex_color_use_as_albedo = false
	m.albedo_color = Color(0.86, 0.86, 0.86)
	return m


static func _picture(file: String, normals: bool) -> ImageTexture:
	var image := Image.new()
	var bytes := FileAccess.get_file_as_bytes(DATA + file + ".webp")
	if image.load_webp_from_buffer(bytes) != OK:
		push_error("trays: picture missing: " + file)
		image = Image.create_empty(4, 4, false, Image.FORMAT_RGB8)
		image.fill(Color(0.5, 0.5, 1.0) if normals else Color(0.4, 0.45, 0.5))
	image.generate_mipmaps(normals)
	# kept compressed in video memory: a quarter of the size, so the three maps of each surface stay light
	var channels := Image.USED_CHANNELS_RG if normals else Image.USED_CHANNELS_RGB
	if DisplayServer.get_name() != "headless":
		image.compress_from_channels(Image.COMPRESS_S3TC, channels)
	return ImageTexture.create_from_image(image)


# ---------------------------------------------------------------- state

func reset() -> void:
	for S: String in sides:
		var side: Dictionary = sides[S]
		side.merge({"pull": 0.0, "pull_to": 0.0, "fold": 0.0, "fold_to": 0.0, "held": false}, true)
		_place(side)
	settled.emit()


func pulled(S: String) -> float:
	return sides[S]["pull"] if sides.has(S) else 0.0


func folded_open(S: String) -> float:
	return sides[S]["fold"] if sides.has(S) else 0.0


func stowed(S: String) -> bool:
	return sides.has(S) and sides[S]["pull"] <= 0.0 and sides[S]["fold"] <= 0.0


func _tell(text: String) -> void:
	if say.is_valid():
		say.call(text)


func _sound(side: Dictionary, name: String, volume := 0.0) -> void:
	var wave: AudioStream = _sounds.get(name)
	var players: Array = side.get("players", [])
	if wave == null or players.is_empty():
		return
	var p: AudioStreamPlayer3D = players[side["next"] % players.size()]
	side["next"] += 1
	p.stream = Hearing.fit(wave)
	p.volume_db = volume
	p.global_position = (side["root"] as Node3D).global_position + Vector3(0.0, 0.0, -0.1)
	p.play()


func _side_of(node: String) -> Dictionary:
	return sides.get(node.right(1), {})


## The handle: out if it is in, in if it is out (the leaf must be folded first).
func _click_handle(side: Dictionary) -> void:
	_sound(side, "grab", -6.0)
	if side["pull_to"] < 0.5:
		side["pull_to"] = 1.0
		_sound(side, "slide_out")
		return
	if side["fold_to"] > 0.0:
		side["warned"] = 1.5
		_tell("Fold the tray's front leaf back first")
		return
	side["pull_to"] = 0.0
	_sound(side, "slide_in")


## The tray itself: open the front leaf, or fold it back.
func _click_flap(side: Dictionary) -> void:
	if side["pull_to"] < 0.5:
		_click_handle(side)             # stowed, only its edge shows in the slot: a click draws it out
		return
	if side["pull"] < 0.999:
		return
	if side["fold_to"] < 0.5:
		side["fold_to"] = 1.0
		_sound(side, "flip_open")
	else:
		side["fold_to"] = 0.0
		_sound(side, "flip_shut")


func grab(node: String) -> void:
	var side := _side_of(node)
	if not side.is_empty() and _draws(side, node):
		side["held"] = true
		side["pull_to"] = side["pull"]


## The pointer, holding the handle, has moved: the drawer follows. Dragging toward the pilot draws it out.
func drag(camera: Camera3D, node: String, relative: Vector2) -> void:
	var side := _side_of(node)
	if side.is_empty() or not side["held"]:
		return
	var from: Vector3 = (side["slide"] as Node3D).global_position
	var along := Vector3(0.0, 0.0, -1.0)
	if camera.is_position_behind(from) or camera.is_position_behind(from + along * 0.1):
		return
	var way := camera.unproject_position(from + along * 0.1) - camera.unproject_position(from)
	if way.length() < 4.0:
		return
	var by: float = relative.dot(way) / way.length_squared() * 0.1 / float(_spec["travel"])
	if by < 0.0 and side["fold"] > 0.0:
		return                                      # the leaf is open: it will not go in
	side["pull"] = clampf(side["pull"] + by, 0.0, 1.0)
	side["pull_to"] = side["pull"]
	_place(side)


func release(node: String, clicked: bool) -> void:
	var side := _side_of(node)
	if side.is_empty():
		return
	side["held"] = false
	if clicked:
		if node.begins_with("TRAY_HANDLE"):
			_click_handle(side)
		else:
			_click_flap(side)
		return
	if _draws(side, node):
		side["pull_to"] = 1.0 if side["pull"] >= 0.5 else 0.0     # let go part way: it finishes by itself


## Whether pulling on this part moves the drawer: always the drawer itself, and leaf B while it lies folded.
static func _draws(side: Dictionary, node: String) -> bool:
	return node.begins_with("TRAY_HANDLE") or (side["fold"] <= 0.0 and side["fold_to"] <= 0.0)


func scroll(node: String, steps: float) -> void:
	var side := _side_of(node)
	if side.is_empty():
		return
	if node.begins_with("TRAY_HANDLE") or side["pull_to"] < 0.5:
		if (steps > 0.0 and side["pull_to"] < 0.5) or (steps < 0.0 and side["pull_to"] > 0.5):
			_click_handle(side)
	elif (steps > 0.0 and side["fold_to"] < 0.5) or (steps < 0.0 and side["fold_to"] > 0.5):
		_click_flap(side)


func describe(node: String) -> String:
	var side := _side_of(node)
	if side.is_empty():
		return ""
	var who: String = NAMES[side["S"]]
	if node.begins_with("TRAY_HANDLE") or side["pull"] < 0.999:
		var state := "stowed"
		if side["pull"] >= 0.999:
			state = "drawn out"
		elif side["pull"] > 0.0:
			state = "%d%% out" % roundi(side["pull"] * 100.0)
		return "%s tray drawer: %s\nclick or drag to %s" % [who, state, "push it in" if side["pull_to"] > 0.5 else "draw it out"]
	var open := "unfolded" if side["fold"] >= 0.999 else ("folded" if side["fold"] <= 0.0 else "moving")
	return "%s tray: %s\nclick to %s the front leaf" % [who, open, "fold" if side["fold_to"] > 0.5 else "unfold"]


func _process(delta: float) -> void:
	if not ok:
		return
	var step := minf(delta, 0.05)
	var changed := false
	for S: String in sides:
		var side: Dictionary = sides[S]
		side["warned"] = maxf(side["warned"] - step, 0.0)
		var was_pull: float = side["pull"]
		var was_fold: float = side["fold"]
		if not side["held"] and side["pull"] != side["pull_to"]:
			var rate := step / SLIDE_SECONDS
			# eased by the stops at either end
			var near := minf(side["pull"], 1.0 - side["pull"])
			rate *= 0.45 + 0.55 * clampf(near * 6.0, 0.0, 1.0)
			side["pull"] = move_toward(side["pull"], side["pull_to"], maxf(rate, step * 0.12))
			if side["pull"] == side["pull_to"]:
				_sound(side, "stop", -3.0 if side["pull"] > 0.5 else -1.0)
		if side["fold"] != side["fold_to"]:
			side["fold"] = move_toward(side["fold"], side["fold_to"], step / FLIP_SECONDS)
			if side["fold"] == side["fold_to"]:
				if side["fold"] > 0.5:
					_sound(side, "flat")
				else:
					_sound(side, "latch")
		var moving: bool = absf(side["pull"] - was_pull) > 0.0001 or absf(side["fold"] - was_fold) > 0.0001
		if moving:
			_place(side)
			side["moving"] = true
		elif side["moving"] and not side["held"]:
			side["moving"] = false
			changed = true
	if changed:
		settled.emit()


## Smooth, like a drawer on runners.
static func _ease(x: float) -> float:
	return x * x * (3.0 - 2.0 * x)


func _place(side: Dictionary) -> void:
	var out: float = side["pull"]
	var slide: Node3D = side["slide"]
	# it rides up a hair off its seat in the slot, then runs straight out
	var rise: float = float(_spec.get("lift", 0.0)) * _ease(clampf(out * 8.0, 0.0, 1.0))
	slide.position = Vector3(0.0, rise, -float(_spec["travel"]) * out)
	# the leaf comes up and over the hinge, a little quicker at the start then easing down onto the drawer
	var f: float = side["fold"]
	var hinge: Node3D = side["hinge"]
	hinge.rotation = Vector3(PI * (1.0 - _ease(f)), 0.0, 0.0)
	# the lookup point sits on whichever face of leaf B is uppermost
	(side["at_leaf"] as Node3D).position = Vector3(0.0, -0.0115 if f < 0.5 else 0.001, -0.10)
