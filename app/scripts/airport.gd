extends Node3D
## Ljubljana Jože Pučnik Airport round stand 5: the older terminal with its leaning glass front, slanted weathering-
## steel portals and four glazed passenger bridges, the wing opened in 2021, the control tower, floodlight masts, the
## apron's concrete and asphalt, an A320 on the next stand, and vans, carts and ground equipment.
##
## Where things stand comes from OpenStreetMap's survey; how they look, from photographs (source/tools/airport). The
## shapes, their shadows and the floodlighting are worked out beforehand and lie in data/airport; airport_shaders.gd
## draws them. What the glass and the puddles mirror are pictures taken here, again after every change of light or weather.
## Model space: +x the captain's side, +z ahead of the nose; the ground is at y = GROUND.

const Shaders := preload("res://scripts/airport_shaders.gd")
const DATA := "res://data/airport/"
const GROUND := -2.53                  # the cabin floor stands 3.42 m above the ground at the forward door (Airbus)
const SCENERY := 64                    # render layers: the airport,
const OWN := 128                       # our own aircraft from outside: only in the pictures that the terminal mirrors,
const BRIDGE := 256                    # and our own stand's bridge
const APRON := 8
const FULL := 1 << 19                  # left out of those pictures, so that the glass in them does not look itself up
const EYE := Vector3(0.0, 2.1, 10.9)
const FRONT := Vector3(2.0, 2.2, 28.0)
const REVOLUT := "res://models/ad_revolut.jpg"      # used with their permission for this personal trainer
const FACE := 512

var _materials := {}
var _shots: Array = []                 # pictures still to be taken: [cube, face]
var _cubes := {}                       # name -> {at, mask, faces, texture}
var _view: SubViewport
var _eye: Camera3D
var _waiting := 0
var _now := 0.0
var _environment: Environment
var _took := 0
## Set when a round of pictures is finished, for the self-test.
var pictures_ready := false


func build(environment: Environment) -> void:
	_environment = environment
	for name: String in ["solid", "ground", "pane", "tunnel", "trees"]:
		var shader := Shader.new()
		shader.code = Shaders.code(name)
		var m := ShaderMaterial.new()
		m.shader = shader
		_materials[name] = m
	for key: String in ["skin_a", "skin_b"]:
		var skin := load(DATA + key + ".res")
		_materials["solid"].set_shader_parameter(key, skin)
		_materials["ground"].set_shader_parameter(key, skin)
	for key: String in ["apron_a", "apron_b", "ground_a", "ground_b", "far"]:
		_materials["ground"].set_shader_parameter(key, load(DATA + key + ".res"))
	_materials["pane"].set_shader_parameter("rooms", load(DATA + "inside.res"))
	_materials["trees"].set_shader_parameter("leaves", load(DATA + "trees.res"))
	for part: String in ["front", "letters", "wings", "masts", "cars", "next", "jet3", "jet4", "jet6"]:
		_part(part, "solid", SCENERY)
	_part("jet5", "solid", SCENERY | BRIDGE)
	_part("own", "solid", OWN)
	for part: String in ["front_glass", "wings_glass"]:
		_part(part, "pane", SCENERY)
	for part: String in ["jet3_glass", "jet4_glass", "jet6_glass"]:
		_part(part, "tunnel", SCENERY)
	_part("jet5_glass", "tunnel", SCENERY | BRIDGE)
	_ground()
	_trees()
	_advert()
	_cameras()


## The apron's material, which the aircraft's own lights are drawn on.
func apron() -> ShaderMaterial:
	return _materials["ground"]


func _show(mesh: Mesh, material: Material, layer: int) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = material
	mi.layers = layer
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF     # their shadows are already in the surfaces
	mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	add_child(mi)
	return mi


func _part(name: String, material: String, layer: int) -> void:
	var mesh := load(DATA + name + ".res") as Mesh
	if mesh == null:
		push_warning("airport part %s is missing" % name)
		return
	var mi := _show(mesh, _materials[material], layer)
	mi.name = name
	mi.position.y = GROUND
	# far things may lose detail sooner, near ones keep it
	mi.lod_bias = 1.25 if name in ["front", "jet5", "next", "letters"] else 0.9


func _ground() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(5000, 5000)
	var mi := _show(plane, _materials["ground"], APRON)
	mi.position.y = GROUND
	mi.name = "ground"


func _trees() -> void:
	var data := FileAccess.get_file_as_bytes(DATA + "trees.bin").to_float32_array()
	var quad := ArrayMesh.new()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(-0.25, 0, 0), Vector3(0.25, 0, 0), Vector3(0.25, 1, 0), Vector3(-0.25, 1, 0)])
	arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP])
	arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0)])
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 0, 2, 3])
	quad.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var many := MultiMesh.new()
	many.transform_format = MultiMesh.TRANSFORM_3D
	many.use_custom_data = true
	many.mesh = quad
	many.instance_count = data.size() / 5
	for i in many.instance_count:
		var x := data[i * 5]
		var z := data[i * 5 + 1]
		var tall := data[i * 5 + 2]
		var broad := data[i * 5 + 3] > 0.5
		var chance := data[i * 5 + 4]
		# they are only ever seen from the stand: one flat picture each, turned towards it
		var turn := Basis(Vector3.UP, atan2(-x, EYE.z - z) + (chance - 0.5) * 0.5)
		var wide := tall * (1.15 if broad else 0.9 + 0.3 * chance) * (1.0 if fmod(chance * 7.0, 1.0) < 0.5 else -1.0)
		many.set_instance_transform(i, Transform3D(turn.scaled_local(Vector3(wide, tall, 1.0)), Vector3(x, GROUND - 0.3, z)))
		many.set_instance_custom_data(i, Color(3.0 if broad else floorf(chance * 2.99), fmod(chance * 13.0, 1.0), 0, 0))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = many
	mmi.material_override = _materials["trees"]
	mmi.layers = SCENERY
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	mmi.name = "trees"
	add_child(mmi)


## The advertisement on our own bridge's outer tunnel, as a printed film on its glass, on both sides.
func _advert() -> void:
	var image := Image.load_from_file(ProjectSettings.globalize_path(REVOLUT))
	if image == null:
		return
	image.generate_mipmaps()
	var paint := ShaderMaterial.new()
	var shader := Shader.new()
	shader.code = Shaders.AD
	paint.shader = shader
	paint.set_shader_parameter("picture", ImageTexture.create_from_image(image))
	_materials["ad"] = paint
	var quad := QuadMesh.new()
	quad.size = Vector2(4.3, 2.17)
	# the outer tunnel runs from the rotunda down to the cab: its middle, and the way it runs (stand.py)
	var spec: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DATA + "bridge.json"))
	var middle := Vector3(spec["at"][0], spec["at"][1] + GROUND, spec["at"][2])
	var along := Vector3(spec["along"][0], spec["along"][1], spec["along"][2]).normalized()
	var side := Vector3.UP.cross(along).normalized()
	for s: float in [1.0, -1.0]:
		var out := side * s
		var up := out.cross(along * -s).normalized()
		if up.y < 0.0:
			up = -up
		var mi := _show(quad, paint, SCENERY | BRIDGE)
		mi.transform = Transform3D(Basis(up.cross(out), up, out), middle + out * (float(spec["half"]) + 0.075))


# ---------------------------------------------------------------- light and weather

## "t" is the time of day as the weather leaves it; "air" the weather itself (world.gd).
func conditions(index: int, t: Dictionary, air: Dictionary) -> void:
	var sky: Dictionary = t["sky"]
	var rain := float(air["rain"])
	var suns := [Vector3(1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 0), Vector3(0, 0, 1)]
	var night := float(t["night"])
	# under a closed sky the light comes from all round and reaches into every corner
	var open_sky := float(t["outside"]) * (1.0 + 0.9 * float(air["overcast"]) * (1.0 - night))
	var values := {"when": suns[index], "outside": open_sky, "night": night, "sky_low": sky["horizon"],
			"sky_high": sky["zenith"], "wet": clampf(rain / 3.0 + 0.45, 0.0, 1.0) if rain > 0.0 else 0.0,
			"raining": clampf(rain / 12.0 + 0.2, 0.0, 1.0) if rain > 0.0 else 0.0}
	for m: ShaderMaterial in _materials.values():
		for key: String in values:
			m.set_shader_parameter(key, values[key])
	var dim := float(air["overcast"]) * 0.10
	_materials["pane"].set_shader_parameter("inside_level", lerpf(0.13 + dim * 0.5, 0.40, night))
	retake()


## A light of the aircraft's own that the glass in front of it gives back (exterior.gd).
func own_lights(levels: Dictionary, dark: float) -> void:
	for key: String in ["nose", "beacon", "strobe"]:
		_materials["pane"].set_shader_parameter("lamp_" + key, levels[key])
	_materials["pane"].set_shader_parameter("lamp_dark", dark)


func _process(delta: float) -> void:
	_now = fmod(_now + minf(delta, 0.1), 3600.0)
	for m: ShaderMaterial in _materials.values():
		m.set_shader_parameter("now", _now)
	_take()


# ---------------------------------------------------------------- the pictures that glass and water mirror

func _cameras() -> void:
	_view = SubViewport.new()
	_view.size = Vector2i(FACE, FACE)
	_view.use_hdr_2d = true
	_view.msaa_3d = Viewport.MSAA_2X
	_view.positional_shadow_atlas_size = 0
	_view.mesh_lod_threshold = 2.0
	_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_view)
	_eye = Camera3D.new()
	_eye.fov = 90.0
	_eye.near = 0.3
	_eye.far = 3000.0
	_view.add_child(_eye)
	_eye.current = true
	var all := APRON | SCENERY | BRIDGE
	_cubes = {"seen_here": {"at": EYE, "mask": all}, "seen_past": {"at": EYE, "mask": APRON | SCENERY, "past": true},
			"seen_front": {"at": FRONT, "mask": all | OWN}}
	# until the first pictures are there: plain grey
	var grey := Image.create_empty(4, 4, false, Image.FORMAT_RGB8)
	grey.fill(Color(0.2, 0.2, 0.2))
	for name: String in _cubes:
		var cube := Cubemap.new()
		cube.create_from_images([grey, grey, grey, grey, grey, grey])
		_give(name, cube)


func _give(name: String, cube: Cubemap) -> void:
	for m: ShaderMaterial in _materials.values():
		if m.shader.code.contains("samplerCube " + name):
			m.set_shader_parameter(name, cube)
	if name == "seen_here":
		here_changed.emit(cube)

## The view from the flight deck has been taken anew: the water on the windows bends it too.
signal here_changed(cube: Cubemap)


## Takes all the pictures again, one face a frame.
func retake() -> void:
	_shots.clear()
	_waiting = 0
	pictures_ready = false
	for name: String in _cubes:
		_cubes[name]["faces"] = []
		for face in 6:
			_shots.append([name, face])


# where each face of a cube looks, and which way is up in it once the picture is mirrored
const LOOK := [[Vector3.RIGHT, Vector3.UP], [Vector3.LEFT, Vector3.UP], [Vector3.UP, Vector3.FORWARD],
	[Vector3.DOWN, Vector3.BACK], [Vector3.BACK, Vector3.UP], [Vector3.FORWARD, Vector3.UP]]


func _take() -> void:
	if _view == null or _shots.is_empty() or DisplayServer.get_name() == "headless":
		return
	if _waiting == 0:
		var shot: Array = _shots[0]
		var cube: Dictionary = _cubes[shot[0]]
		var look: Array = LOOK[shot[1]]
		_eye.global_transform = Transform3D(Basis.looking_at(look[0], look[1]), cube["at"])
		_eye.cull_mask = cube["mask"]
		_eye.environment = _plain_environment()
		if cube.has("past"):
			_bridge_shown(false)
		_view.render_target_update_mode = SubViewport.UPDATE_ONCE
		_waiting = 1
		return
	_waiting += 1
	if _waiting < 3:
		return
	var shot: Array = _shots.pop_front()
	_waiting = 0
	var cube: Dictionary = _cubes[shot[0]]
	if cube.has("past"):
		_bridge_shown(true)
	var picture := _view.get_texture().get_image()
	if picture == null or picture.is_empty():
		_shots.clear()
		return
	picture.flip_x()                    # a cube's faces are looked at from outside
	picture.convert(Image.FORMAT_RGBH)
	picture.generate_mipmaps()
	(cube["faces"] as Array).append(picture)
	if cube["faces"].size() == 6:
		var made := Cubemap.new()
		var faces: Array[Image] = []
		faces.assign(cube["faces"])
		made.create_from_images(faces)
		cube["faces"] = []
		_give(shot[0], made)
	if _shots.is_empty():
		_took += 1
		pictures_ready = true


## Our own bridge is on two layers: with the airport for the eye, and alone so that one picture can leave it out.
func _bridge_shown(on: bool) -> void:
	for part: String in ["jet5", "jet5_glass"]:
		var mi := get_node_or_null(part) as MeshInstance3D
		if mi != null:
			mi.layers = (SCENERY | BRIDGE) if on else BRIDGE


## The same sky and air, without the tone curve and the finishing touches meant for the eye.
func _plain_environment() -> Environment:
	var e := _environment.duplicate() as Environment
	e.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	e.tonemap_exposure = 1.0
	e.adjustment_enabled = false
	e.glow_enabled = false
	e.ssao_enabled = false
	e.ssil_enabled = false
	e.ssr_enabled = false
	return e
