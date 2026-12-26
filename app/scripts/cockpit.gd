extends Node3D
## FlyByWire's converted cockpit: lamps, screens, moving parts and click detection for every control.

const Weather := preload("res://scripts/weather.gd")
const Windows := preload("res://scripts/windows.gd")
const Trays := preload("res://scripts/trays.gd")
const Visors := preload("res://scripts/visors.gd")
const Flight := preload("res://scripts/flight.gd")
const Loose := preload("res://scripts/loose.gd")
const MODEL := "res://cockpit/cockpit.gltf"
const ANIMS := "res://cockpit/anims.json"
const PARTS := "res://cockpit/parts.json"
const CONTROLS := "res://data/controls.json"
const BREAKERS := "res://data/breakers.json"      # the overhead circuit breaker panel, 49VU
# this aircraft's registration and SELCAL plate (tools/placard.py), and where it sits in the shared decal picture
const PLACARD := "res://data/placard.png"
const PLACARD_AT := Vector2i(0, 868)      # in a decal picture this wide:
const PLACARD_PICTURE := 1024.0
const PLACARD_SIZE := Vector2(737, 156)
# the needles of the brake pressure gauge: moving parts whose animations go by another name than the parts
const NEEDLES := ["Press_Arc_L", "Press_Arc_R", "Accu_Press"]
const CLICK_ONLY := ["MouseCollision", "Collision"]
# lamp lenses glow far harder than lettering: a lamp one can look into is much brighter than anything it lights
const LENS_GAIN := {"LIGHTS_Overhead_L": 1.55, "LIGHTS_Overhead_R": 1.55, "LIGHT_OVHD_READINGLLT": 3.0,
	"LIGHT_OVHD_READINGLTR": 3.0, "LIGHT_OVHD_TOPEDESTAL": 1.8, "LIGHTS_Glareshield_1": 2.4, "LIGHTS_Glareshield_2": 2.4,
	"LIGHTS_Glareshield_3": 2.4, "LIGHTS_Glareshield_4": 2.4, "LIGHTS_Glareshield_Front_1": 2.4,
	"LIGHTS_Glareshield_Front_2": 2.4}
# what a printed legend looks like with its backlight off: the white paint of the real aircraft's keys and panels
const LEGEND_PAINT := Color(0.80, 0.81, 0.80)
# breakers are on a render layer of their own: only the lamps near them draw their shadows
const SMALL_PARTS_LAYER := 2
## The window panes lie on a layer of their own. The soft light that stands for the glow of the displays leaves it
## out: the panes are glossy enough to mirror that stand-in as a bright rectangle, through the glareshield.
const WINDOW_LAYER := 4
# screens that are drawn in this build
const DRAWN := ["PFD_L", "PFD_R", "SCREEN_ISIS", "SCREEN_CLOCK", "FCU", "RMP", "XPDR", "RTPI", "BAT", "MCDU_L", "MCDU_R",
		"ECAM_EWD", "ECAM_SD", "ND_L", "ND_R", "EFB"]
# the tablet's glass in pixels of its picture
const EFB_PIXELS := Vector2(1430, 1000)
# one material in the model, two screens
const OWN_SCREENS := {"SCREEN_MCDUL": "MCDU_L", "SCREEN_MCDUR": "MCDU_R"}
# the small readouts are drawn at half strength and brightened by the simulator
const SCREEN_GAIN := {"PFD_L": 1.15, "PFD_R": 1.15, "SCREEN_ISIS": 1.15, "SCREEN_CLOCK": 2.2,
		"FCU": 2.2, "RMP": 2.3, "XPDR": 2.3, "RTPI": 2.3, "BAT": 2.3, "MCDU_L": 1.8, "MCDU_R": 1.8,
		"ECAM_EWD": 1.15, "ECAM_SD": 1.15, "ND_L": 1.15, "ND_R": 1.15, "EFB": 1.0}

var ok := false
var controls: Dictionary = {}       # node name -> definition
var missing: Array[String] = []
var _nodes: Dictionary = {}         # node name -> Node3D
var _anims: Dictionary = {}         # animation name -> {tracks, start, end}
var _moves: Dictionary = {}         # animation name -> {value, target, speed, wraps}
var _lamps: Dictionary = {}         # node name -> Array of [material, kind]
var _screen_materials: Dictionary = {}  # node name -> Array of [material, screen name]
var _screen_places: Array = []      # [screen name, mesh] for every drawn screen
var _worn: Array = []               # [mesh, surface, clean material, worn material]
var _levels: Dictionary = {}        # node name -> light level
var _pullers: Array[Dictionary] = []
var _spins: Dictionary = {}         # FCU knob animation name -> {value, target}: endless knobs turned by hand
var _screens: Node
var _weather: Weather
var _windows: Array[ShaderMaterial] = []
var _screen_level := 1.0
var _pictures: Dictionary = {}      # screen name -> the picture on it, where that is not its own ("" dark)
var _touched: Dictionary = {}       # circuit breaker -> when a hand last moved it
var breakers: Array = []            # the overhead circuit breakers, in panel order
var _efb_gain := 1.0         # the tablet's own brightness, a multiple of what its glass gave before (1800 nits)
var _night := 0.0
var _model: Node3D
var windows: Windows          # the two sliding windows
var trays: Trays              # the pilots' tray tables
var _fine := true
var visors: Visors            # the sun visors and the roller blinds
var flight: Flight            # sidesticks, pedals and nosewheel handwheels
var loose: Loose              # parts that move by hand but feed nothing


func setup(screens: Node) -> void:
	_screens = screens
	_weather = Weather.new()
	var packed := load(MODEL) as PackedScene
	if packed == null:
		return
	_model = packed.instantiate()
	add_child(_model)
	ok = true
	for node: Node3D in _model.find_children("*", "Node3D", true, false):
		if not _nodes.has(String(node.name)):
			_nodes[String(node.name)] = node
	_seat_sidesticks()
	var definition: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(CONTROLS))
	for c: Dictionary in definition["controls"]:
		if _nodes.has(c["node"]) or c["node"] in NEEDLES:
			controls[c["node"]] = c
		else:
			missing.append(c["node"])
	_add_breakers()
	var lamp_nodes := {}
	for l: Dictionary in definition["lights"]:
		lamp_nodes[l["node"]] = _is_backlight(String(l.get("code", "")))
	lamp_nodes["LIGHT_OVHD_TOPEDESTAL"] = false     # its level comes straight from the pedestal flood knob
	windows = Windows.new()
	windows.name = "Windows"
	windows.build(_model, _nodes)     # before the materials and click surfaces, which the moved parts need too
	trays = Trays.new()
	trays.name = "Trays"
	trays.build(_model, _nodes)       # the same: the tray's edge is lifted out of the panel
	visors = Visors.new()
	visors.name = "Visors"
	visors.build(_model, _nodes)
	_load_anims()
	flight = Flight.new()
	flight.name = "Flight"
	flight.build(self, _nodes, controls)
	loose = Loose.new()
	loose.name = "Loose"
	loose.build(self, _nodes, controls)
	_prepare_materials(lamp_nodes)
	_register()
	_prepare_collision()
	_breaker_shadows()      # after the click surfaces: the stand-ins must not catch clicks
	windows.tag()
	add_child(windows)
	trays.tag()
	add_child(trays)
	visors.tag()
	add_child(visors)
	add_child(flight)
	add_child(loose)


## Every breaker of the overhead panel is a control: a click pulls it out or pushes it in. HF 1 at the end of the
## last row lies under a white plug in the model; the plug goes, as the FCOM names a breaker there.
func _add_breakers() -> void:
	breakers = JSON.parse_string(FileAccess.get_file_as_string(BREAKERS))
	for b: Dictionary in breakers:
		if _nodes.has(b["node"]):
			controls[b["node"]] = {"node": b["node"], "anim": b["node"], "kind": "breaker", "press": ["49VU"], "breaker": b}
		else:
			missing.append(b["node"])
	if _nodes.has("CB_49VU_HA_14_PLUG"):
		(_nodes["CB_49VU_HA_14_PLUG"] as Node3D).visible = false


## A hand moves a breaker more slowly than a trip does.
func touch(node: String) -> void:
	if node.begins_with("CB_49VU_"):
		_touched[node] = Time.get_ticks_msec()


## Puts another picture on a screen, or none at all: what the display computers do when a screen goes dark.
func show_picture(screen: String, picture: String) -> void:
	if _pictures.get(screen, screen) == picture:
		return
	_pictures[screen] = picture
	var texture: Texture2D = _screens.dark if picture == "" else _screens.textures[picture]
	for node: String in _screen_materials:
		for entry: Array in _screen_materials[node]:
			if entry[1] == screen:
				(entry[0] as ShaderMaterial).set_shader_parameter("picture", texture)


## The name of the picture now on a screen.
func picture_on(screen: String) -> String:
	return _pictures.get(screen, screen)


## Whether a lamp is a legend's backlight: one that asks only for electrical power and a brightness knob, never for
## the state of a system or the annunciator light switch.
static func _is_backlight(code: String) -> bool:
	var asks := RegEx.create_from_string("\\((?:L|A|E|B|K):([^,)]+)")
	var found := asks.search_all(code)
	for m: RegExMatch in found:
		var name := m.get_string(1)
		if not (name.contains("BUS_IS_POWERED") or name.contains("LIGHT POTENTIOMETER")):
			return false
	return not found.is_empty()


## Puts this aircraft's registration and SELCAL code on the main panel, in place of the model's own.
func _register() -> void:
	var mi := _nodes.get("SELCAL_CODE") as MeshInstance3D
	var plate := Image.new()
	if mi == null or plate.load_png_from_buffer(FileAccess.get_file_as_bytes(PLACARD)) != OK:
		push_warning("registration plate not found; the model's own stays")
		return
	var own := mi.get_active_material(0).duplicate() as StandardMaterial3D
	var picture := own.albedo_texture.get_image()
	if picture.is_compressed():
		picture.decompress()
	picture.clear_mipmaps()
	picture.convert(Image.FORMAT_RGBA8)
	plate.convert(Image.FORMAT_RGBA8)
	# the decal picture comes in more than one size; the plate and its place follow it
	var scale_ := picture.get_width() / PLACARD_PICTURE
	var size := Vector2i((PLACARD_SIZE * scale_).round())
	if plate.get_size() != size:
		plate.resize(size.x, size.y, Image.INTERPOLATE_LANCZOS)
	picture.blit_rect(plate, Rect2i(Vector2i.ZERO, size), Vector2i((Vector2(PLACARD_AT) * scale_).round()))
	picture.generate_mipmaps()
	own.albedo_texture = ImageTexture.create_from_image(picture)
	mi.set_surface_override_material(0, own)


## The sidesticks are the model's only skinned parts. The converted meshes carry no skin, so they would lie at
## the middle of the model, out of sight: each part is hung on its bone, from where its animation moves it.
func _seat_sidesticks() -> void:
	for side: String in ["LEFT", "RIGHT"]:
		var armature: Node3D = _nodes.get("YOKE_%s_ARMATURE" % side)
		if armature == null:
			continue
		var mesh_to_model := armature.global_transform    # the space the vertices are measured in
		for pair: Array in [["YOKE_%s", "STICK"], ["YOKE_%s_LEATHER", "BASE"]]:
			var part: Node3D = _nodes.get(String(pair[0]) % side)
			var bone: Node3D = _nodes.get("YOKE_%s_%s_BONE" % [side, pair[1]])
			if part != null and bone != null:
				part.reparent(bone, false)
				part.transform = bone.global_transform.affine_inverse() * mesh_to_model


func _load_anims() -> void:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ANIMS))
	for name: String in data:
		var tracks := []
		var start := INF
		var end := -INF
		for t: Dictionary in data[name]:
			var node: Node3D = _nodes.get(t["node"])
			if node == null or (t["path"] as String) == "weights":
				continue
			tracks.append({"node": node, "path": t["path"], "t": t["t"], "v": t["v"]})
			start = minf(start, t["t"][0])
			end = maxf(end, t["t"][-1])
		if not tracks.is_empty():
			_anims[name] = {"tracks": tracks, "start": start, "end": end}


func _prepare_materials(lamp_nodes: Dictionary) -> void:
	var parts: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(PARTS))
	var decals := {}
	for m: String in parts["decals"]:
		decals[m] = true
	var unlit := {}
	var glass: StandardMaterial3D = null
	var fcu_glass: StandardMaterial3D = null
	for mi: MeshInstance3D in _model.find_children("*", "MeshInstance3D", true, false):
		var node := String(mi.name)
		var casts := false
		var bounces := false
		var visible_surfaces := 0
		for i in mi.mesh.get_surface_count():
			var mat := mi.mesh.surface_get_material(i) as StandardMaterial3D
			if mat == null:
				visible_surfaces += 1
				continue
			var material_name := mat.resource_name
			if material_name == "MCDU":
				material_name = OWN_SCREENS.get(node, material_name)
			if material_name in CLICK_ONLY:
				var nothing := StandardMaterial3D.new()
				nothing.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				nothing.albedo_color = Color(0, 0, 0, 0)
				nothing.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
				mi.set_surface_override_material(i, nothing)
				mi.set_meta("click_only", true)
				continue
			visible_surfaces += 1
			var see_through := mat.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED \
					and mat.transparency != BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
			if not see_through and not decals.has(material_name):
				casts = true
				bounces = true
			if material_name == "DisplayGlass":
				if glass == null:
					glass = mat.duplicate()
					glass.albedo_color = Color(0.0, 0.0, 0.0, 0.05)
					glass.roughness = 0.04
				mi.set_surface_override_material(i, glass)
				continue
			if material_name == "A32NX_FCU_GLASS":
				# as clear as FlyByWire made it: a milkier pane turns the unlit windows gray
				if fcu_glass == null:
					fcu_glass = mat.duplicate()
					fcu_glass.albedo_texture = null
					fcu_glass.albedo_color = Color(0.0, 0.0, 0.0, 0.03)
					fcu_glass.roughness = 0.08
					fcu_glass.metallic_specular = 0.3
				mi.set_surface_override_material(i, fcu_glass)
				continue
			if mat.ao_enabled:
				# crevices and seams stay shaded in direct light too, which gives worn panels their depth
				mat.ao_light_affect = 0.35
			if material_name in DRAWN or (parts["screens"] as Array).has(material_name):
				# a tablet is touched all day; the small readouts hardly ever
				var dirt := 0.35 if material_name == "EFB" else (1.0 if material_name.begins_with("PFD")
						or material_name.begins_with("ND_") or material_name.begins_with("ECAM") else 0.7)
				var picture: Texture2D = _screens.textures[material_name] if material_name in DRAWN else null
				var screen: ShaderMaterial = _weather.screen(picture, node, dirt)
				if material_name in DRAWN:
					if not _screen_materials.has(node):
						_screen_materials[node] = []
					_screen_materials[node].append([screen, material_name])
					_screen_places.append([material_name, mi])
				mi.set_surface_override_material(i, screen)
				casts = false
				continue
			if _layered(node):
				mi.visible = false
			if lamp_nodes.has(node):
				var own: StandardMaterial3D = mat.duplicate()
				var segment := node.contains("_SEQ")
				if segment:
					if own.emission_texture == null:
						own.emission_texture = own.albedo_texture
					# a warning legend is next to invisible until its lamp lights; a printed one is there to be read at any time
					var paint: Color = LEGEND_PAINT if lamp_nodes[node] else Color(0.2, 0.2, 0.2)
					own.albedo_color = Color(paint.r, paint.g, paint.b, own.albedo_color.a)
					own.render_priority = 2
					if lamp_nodes[node]:
						own.set_meta("legend", true)
				if segment or own.emission_texture != null:
					own.emission_enabled = true
					own.emission = Color.WHITE
					own.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
					own.emission_energy_multiplier = 0.0
					if not _lamps.has(node):
						_lamps[node] = []
					_lamps[node].append([own, "segment" if segment else "backlight"])
				mi.set_surface_override_material(i, own)
			elif mat.emission_enabled and not unlit.has(mat):
				mat.emission_energy_multiplier = 0.0
				unlit[mat] = true
		# both faces cast shadows, so daylight cannot leak through the single-sided shell
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED if casts \
				else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# bounce light is measured once; "dynamic" parts would be measured again every frame, far too slow
		mi.gi_mode = GeometryInstance3D.GI_MODE_STATIC if bounces else GeometryInstance3D.GI_MODE_DISABLED
		# hundreds of detailed circuit breakers: too small for bounce light, and far too detailed to draw again into
		# every shadow map; simple stand-ins cast their shadows (_breaker_shadows)
		if node.begins_with("CB_"):
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		if visible_surfaces == 0:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED


## The circuit breakers cast their shadows through stand-ins: one small box for each, all in one unseen mesh.
func _breaker_shadows() -> void:
	var points := PackedVector3Array()
	var faces := [0, 1, 3, 0, 3, 2, 4, 6, 7, 4, 7, 5, 0, 4, 5, 0, 5, 1, 2, 3, 7, 2, 7, 6, 0, 2, 6, 0, 6, 4, 1, 5, 7, 1, 7, 3]
	var back := _model.global_transform.affine_inverse()
	for mi: MeshInstance3D in _model.find_children("CB_*", "MeshInstance3D", true, false):
		if mi.mesh == null:
			continue
		var box := mi.get_aabb()
		# the few large parts are panels and rows of plugs, which a box would not describe
		if box.get_longest_axis_size() * mi.global_transform.basis.get_scale().x > 0.04:
			continue
		var middle := box.get_center()
		var place := back * mi.global_transform
		for i: int in faces:
			# a little smaller than the breaker, so that it does not shade its own surface
			points.append(place * (middle + (box.get_endpoint(i) - middle) * 0.82))
	if points.is_empty():
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var plain := StandardMaterial3D.new()
	plain.cull_mode = BaseMaterial3D.CULL_DISABLED
	mesh.surface_set_material(0, plain)
	var shadows := MeshInstance3D.new()
	shadows.name = "BreakerShadows"
	shadows.mesh = mesh
	shadows.layers = SMALL_PARTS_LAYER
	shadows.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	shadows.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_model.add_child(shadows)


## The finest structure of paint, plastic, leather and cloth; left out at the fastest graphics level.
func fine_detail(on: bool) -> void:
	_fine = on
	if _weather != null:
		_weather.fine(on)


## Every window surface with its glass material.
func glass() -> Array:
	var found := []
	for entry: Array in _worn:
		if entry[3] in _windows:
			found.append([entry[0], entry[3]])
	return found


## Puts the signs of use on the cockpit. Done after the bounce light is measured, which needs the plain materials.
func weather() -> void:
	for mi: MeshInstance3D in _model.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null or mi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
			continue
		for i in mi.mesh.get_surface_count():
			var current := mi.get_active_material(i) as StandardMaterial3D
			if current == null or mi.get_meta("click_only", false):
				continue
			if current.resource_name == "windshield":
				var pane: ShaderMaterial = _weather.window(current.albedo_color)
				if range(mi.mesh.get_surface_count()).all(func(k: int) -> bool:
						var other := mi.mesh.surface_get_material(k)
						return other != null and other.resource_name == "windshield"):
					mi.layers = WINDOW_LAYER
				mi.set_surface_override_material(i, pane)
				_windows.append(pane)
				_worn.append([mi, i, current, pane])
				continue
			if current.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
				continue
			var lamp := -1
			var entries: Array = _lamps.get(String(mi.name), [])
			for k in entries.size():
				if entries[k][0] == current:
					lamp = k
			if lamp >= 0 and entries[lamp][1] == "segment":
				continue
			var worn: ShaderMaterial = _weather.surface(current, String(mi.name))
			mi.set_surface_override_material(i, worn)
			_worn.append([mi, i, current, worn])
			if lamp >= 0:
				entries[lamp][0] = worn
	flight.dress(_weather)
	_weather.fine(_fine)


## Puts the clean materials back, or the worn ones again. Used to measure what the weathering costs.
func show_wear(on: bool) -> void:
	for entry: Array in _worn:
		(entry[0] as MeshInstance3D).set_surface_override_material(entry[1], entry[3] if on else entry[2])


## Tells the window glass where the daylight comes from, and sets the displays to suit it.
func daylight(toward: Vector3, colour: Color, strength: float, screen_level: float, night := 0.0) -> void:
	for pane in _windows:
		pane.set_shader_parameter("sun_toward", toward)
		pane.set_shader_parameter("sun_colour", colour)
		pane.set_shader_parameter("sun_power", minf(strength * 0.35, 1.4))
		pane.set_shader_parameter("dark", clampf(night * 1.4, 0.0, 1.0))
	_screen_level = screen_level
	_night = night
	for node: String in _levels:
		if _screen_materials.has(node) or _lamps.has(node):
			set_light(node, _levels[node])


## The window panes as flat shapes: middle, the way out, two axes in the glass (the second points down it), the
## outline in those axes (anticlockwise, at most eight corners), the size, and the triangles themselves. Measured
## on the model's own glass.
func panes() -> Array:
	var found := []
	if not ok:
		return found
	for mi: MeshInstance3D in _model.find_children("*", "MeshInstance3D", true, false):
		# the wiped copies of the windshields lie on the same place
		if mi.mesh == null or String(mi.name).ends_with("_WIPED"):
			continue
		for s in mi.mesh.get_surface_count():
			var mat := mi.mesh.surface_get_material(s)
			if mat == null or mat.resource_name != "windshield":
				continue
			found.append_array(_split_panes(mi, s))
	return found


## One surface may hold several panes: those whose triangles hang together.
func _split_panes(mi: MeshInstance3D, surface: int) -> Array:
	var arrays := mi.mesh.surface_get_arrays(surface)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var order: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var places := {}
	var place := PackedInt32Array()
	var where := PackedVector3Array()
	for p in points:
		var world := mi.global_transform * p
		var key := Vector3i((world * 5000.0).round())
		if not places.has(key):
			places[key] = where.size()
			where.append(world)
		place.append(places[key])
	var parent := PackedInt32Array(range(where.size()))
	var root := func(a: int) -> int:
		while parent[a] != a:
			parent[a] = parent[parent[a]]
			a = parent[a]
		return a
	for i in range(0, order.size(), 3):
		var a: int = root.call(place[order[i]])
		for k in [1, 2]:
			var b: int = root.call(place[order[i + k]])
			if a != b:
				parent[b] = a
	var groups := {}
	for i in range(0, order.size(), 3):
		var g: int = root.call(place[order[i]])
		if not groups.has(g):
			groups[g] = []
		groups[g].append(i)
	var made := []
	for g: int in groups:
		var pane := _pane_shape(groups[g], order, place, where)
		if not pane.is_empty() and float(pane["area"]) > 0.02:
			pane["slide"] = mi.get_meta("slide", 0.0)     # the side of a window that slides, or 0
			made.append(pane)
	return made


func _pane_shape(triangles: Array, order: PackedInt32Array, place: PackedInt32Array, where: PackedVector3Array) -> Dictionary:
	var out := Vector3.ZERO
	var lead := Vector3.ZERO
	var centre := Vector3.ZERO
	var weight := 0.0
	for i: int in triangles:
		var a := where[place[order[i]]]
		var b := where[place[order[i + 1]]]
		var c := where[place[order[i + 2]]]
		var n := (b - a).cross(c - a)
		if lead == Vector3.ZERO and n.length() > 0.0001:
			lead = n.normalized()
		out += n if n.dot(lead) >= 0.0 else -n
		centre += (a + b + c) / 3.0 * n.length()
		weight += n.length()
	if weight <= 0.0:
		return {}
	centre /= weight
	out = out.normalized()
	# outwards is away from the middle of the flight deck
	if out.dot(centre - Vector3(0.0, 1.75, 10.7)) < 0.0:
		out = -out
	var u := out.cross(Vector3.UP).normalized()
	var v := out.cross(u).normalized()
	var flat := PackedVector2Array()
	var points := PackedVector3Array()
	for i: int in triangles:
		for k in 3:
			points.append(where[place[order[i + k]]])
			var d := where[place[order[i + k]]] - centre
			flat.append(Vector2(d.dot(u), d.dot(v)))
	var hull := Geometry2D.convex_hull(flat)
	hull.remove_at(hull.size() - 1)          # the first corner is repeated at the end
	# drop the corners that matter least until eight are left
	while hull.size() > 8:
		var least := 0
		var smallest := INF
		for i in hull.size():
			var a := hull[(i + hull.size() - 1) % hull.size()]
			var b := hull[(i + 1) % hull.size()]
			var lost := absf((hull[i] - a).cross(b - a))
			if lost < smallest:
				smallest = lost
				least = i
		hull.remove_at(least)
	var area := 0.0
	for i in hull.size():
		area += hull[i].cross(hull[(i + 1) % hull.size()]) / 2.0
	if area < 0.0:
		hull.reverse()
	return {"centre": centre, "out": out, "u": u, "v": v, "shape": hull, "area": absf(area), "points": points}


## Every control gets its own click surface; panels get one too, so clicks cannot pass through them.
func _prepare_collision() -> void:
	var shapes := {}
	for mi: MeshInstance3D in _model.find_children("*", "MeshInstance3D", true, false):
		var owner_name := ""
		var walk: Node = mi
		while walk != null and walk != _model:
			if controls.has(String(walk.name)):
				owner_name = String(walk.name)
				break
			walk = walk.get_parent()
		var tablet := String(mi.name).begins_with("SCREEN_EFB")
		if owner_name == "" and not tablet and mi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			continue
		if not shapes.has(mi.mesh):
			# the physics engine drops very fine triangles, so small buttons and knobs use a simple hull
			var size := mi.mesh.get_aabb().size
			if owner_name != "" and size[size.max_axis_index()] < 0.025 and size[size.min_axis_index()] > 0.0008:
				shapes[mi.mesh] = mi.mesh.create_convex_shape(true, true)
			else:
				shapes[mi.mesh] = mi.mesh.create_trimesh_shape()
		var body := StaticBody3D.new()
		body.collision_layer = 1
		body.collision_mask = 0
		var covering := mi.mesh.surface_get_material(0)
		if covering != null and covering.resource_name.begins_with("A32NX_SEAT"):
			body.set_meta("seat", true)
		if owner_name != "":
			body.set_meta("control", owner_name)
			if mi.get_meta("click_only", false):
				body.set_meta("click_only", true)
		if tablet:
			body.set_meta("tablet", mi)
		var shape := CollisionShape3D.new()
		shape.shape = shapes[mi.mesh]
		body.add_child(shape)
		mi.add_child(body)


## The control under a screen position, or "". Small parts get a little tolerance.
func pick(camera: Camera3D, position_on_screen: Vector2) -> String:
	var hit := _cast(camera, position_on_screen)
	if hit != "":
		return hit
	for radius: float in [5.0, 10.0]:
		for k in 8:
			var offset := Vector2.from_angle(TAU * k / 8.0) * radius
			hit = _cast(camera, position_on_screen + offset)
			if hit != "":
				return hit
	return ""


func _cast(camera: Camera3D, at: Vector2) -> String:
	var space := get_world_3d().direct_space_state
	var from := camera.project_ray_origin(at)
	var direction := camera.project_ray_normal(at)
	var query := PhysicsRayQueryParameters3D.create(from, from + direction * 5.0)
	var first := INF
	# an invisible click area counts only if no visible control sits right behind it
	var unseen := ""
	var exclude: Array[RID] = []
	for i in 8:
		query.exclude = exclude
		var hit := space.intersect_ray(query)
		if hit.is_empty():
			break
		var body: Object = hit["collider"]
		exclude.append(hit["rid"])
		if not (body as Node).get_parent().is_visible_in_tree():
			continue
		if body.has_meta("click_only"):
			if unseen == "":
				unseen = body.get_meta("control")
			continue
		var distance := from.distance_to(hit["position"])
		# the pilot's own headrest, right beside the eye, must not stop a click made over the shoulder
		if distance < 0.25 and body.has_meta("seat"):
			continue
		first = minf(first, distance)
		# controls sit flush with their panels, so look a few millimetres further
		if distance - first > 0.006:
			break
		if body.has_meta("control"):
			var found: String = body.get_meta("control")
			if unseen == "" or controls.get(found, {}).get("kind", "") != "display":
				return found
	return unseen


## Where on an EFB's glass the pointer is, in pixels of its picture, or (-1, -1) if it is somewhere else.
func efb_point(camera: Camera3D, at: Vector2) -> Vector2:
	var space := get_world_3d().direct_space_state
	var from := camera.project_ray_origin(at)
	var query := PhysicsRayQueryParameters3D.create(from, from + camera.project_ray_normal(at) * 5.0)
	var exclude: Array[RID] = []
	for i in 8:
		query.exclude = exclude
		var hit := space.intersect_ray(query)
		if hit.is_empty():
			break
		var body := hit["collider"] as Node
		exclude.append(hit["rid"])
		if not body.get_parent().is_visible_in_tree() or body.has_meta("click_only"):
			continue
		if not body.has_meta("tablet"):
			break
		var glass: MeshInstance3D = body.get_meta("tablet")
		var local: Vector3 = glass.global_transform.affine_inverse() * (hit["position"] as Vector3)
		var box := glass.mesh.get_aabb()
		# the picture runs along the glass's own -y, and down it along +x
		var uv := Vector2((box.end.y - local.y) / box.size.y, (local.x - box.position.x) / box.size.x)
		return uv.clamp(Vector2.ZERO, Vector2.ONE) * EFB_PIXELS
	return Vector2(-1, -1)


## How much of each screen the crew can see from here: 1 close by, 0.5 farther off, 0 out of view.
func screen_attention(camera: Camera3D) -> Dictionary:
	var out_levels := {}
	var eye := camera.global_position
	var view := camera.get_viewport().get_visible_rect()
	for place: Array in _screen_places:
		var mi: MeshInstance3D = place[1]
		var box := mi.get_aabb()
		var level := 0.0
		if mi.is_visible_in_tree():
			var low := Vector2(INF, INF)
			var high := Vector2(-INF, -INF)
			var nearest := INF
			for i in 9:
				var local := box.get_center() if i == 8 else box.get_endpoint(i)
				var at: Vector3 = mi.global_transform * local
				if camera.is_position_behind(at):
					continue
				var point := camera.unproject_position(at)
				low = low.min(point)
				high = high.max(point)
				nearest = minf(nearest, eye.distance_to(at))
			if nearest < INF and Rect2(low, high - low).intersects(view):
				level = 1.0 if nearest < 1.25 else 0.6
		var shown: String = picture_on(place[0])
		out_levels[place[0]] = maxf(out_levels.get(place[0], 0.0), level if shown == place[0] else 0.0)
		if shown != "" and shown != place[0]:
			out_levels[shown] = maxf(out_levels.get(shown, 0.0), level)
	return out_levels


## The direction a flat screen faces, towards the crew.
func screen_normal(name: String) -> Vector3:
	var mi := _nodes.get(name) as MeshInstance3D
	if mi == null:
		return Vector3.BACK
	var normal := mi.global_transform.basis.z.normalized()
	return normal if normal.dot(Vector3(0.0, 2.0, 10.8) - world_position(name)) > 0.0 else -normal


## Half of a part's largest side, used by the automated check.
func half_width(name: String) -> float:
	var node: Node = _nodes.get(name)
	if node == null:
		return 0.0
	var mi := node as MeshInstance3D
	if mi == null:
		for child: MeshInstance3D in node.find_children("*", "MeshInstance3D", true, false):
			mi = child
			break
	if mi == null:
		return 0.0
	var size := mi.mesh.get_aabb().size
	return size[size.max_axis_index()] * 0.5


## The eight corners of a part's own box, in the cockpit: what a view has to keep on screen.
func corners(name: String) -> Array:
	var mi := _nodes.get(name) as MeshInstance3D
	if mi == null:
		return []
	var box := mi.get_aabb()
	var out := []
	for i in 8:
		out.append(mi.global_transform * box.get_endpoint(i))
	return out


func world_position(name: String) -> Vector3:
	var node: Node3D = _nodes.get(name)
	if node == null:
		return Vector3.ZERO
	var mi := node as MeshInstance3D
	if mi == null:
		for child: MeshInstance3D in node.find_children("*", "MeshInstance3D", true, false):
			mi = child
			break
	return mi.global_transform * mi.get_aabb().get_center() if mi != null else node.global_position


## The fire buttons stack their lit faces on top of one another, so an unlit one must not be drawn.
func _layered(node: String) -> bool:
	return node.begins_with("PUSH_OVHD_FIRE_") and node.contains("_SEQ") and not node.contains("AGENT")


func set_light(node: String, v: float) -> void:
	_levels[node] = v
	if _layered(node) and _nodes.has(node):
		(_nodes[node] as Node3D).visible = v > 0.03
	for entry: Array in _lamps.get(node, []):
		if entry[1] == "segment":
			var m: StandardMaterial3D = entry[0]
			m.emission_energy_multiplier = v * 3.0 if v > 0.03 else 0.0
			var shade := 0.45 if v > 0.03 else 0.2
			var paint := Color(shade, shade, shade)
			if m.has_meta("legend"):
				paint = LEGEND_PAINT      # printed lettering keeps its paint whether or not it is lit from behind
			m.albedo_color = Color(paint.r, paint.g, paint.b, m.albedo_color.a)
		else:
			# lettering lit from behind stands out far more once the eye is used to the dark
			var energy: float = v * float(LENS_GAIN.get(node, lerpf(1.3, 2.3, _night)))
			if entry[0] is ShaderMaterial:
				(entry[0] as ShaderMaterial).set_shader_parameter("glow_energy", energy)
			else:
				(entry[0] as StandardMaterial3D).emission_energy_multiplier = energy
	for entry: Array in _screen_materials.get(node, []):
		(entry[0] as ShaderMaterial).set_shader_parameter("power",
				clampf(v * (2.0 if node == "SCREEN_AUTOPILOT" else 1.0), 0.0, 1.0) * (_efb_gain if entry[1] == "EFB" else float(SCREEN_GAIN[entry[1]])) * _screen_level)


func light_level(node: String) -> float:
	return _levels.get(node, 0.0)


## What the tablet asks of its own glass: how bright it is (1.0 is 1,800 nits, the most it gave before) and how much
## of the cockpit's smudge shows on it.
func efb_display(gain: float, dirt: float) -> void:
	_efb_gain = gain
	for node: String in _screen_materials:
		for entry: Array in _screen_materials[node]:
			if entry[1] == "EFB":
				(entry[0] as ShaderMaterial).set_shader_parameter("dirt", dirt)
				set_light(node, _levels.get(node, 0.0))


## How brightly a display is lit from behind, 0 to 1, as the time of day leaves it.
func screen_power(node: String) -> float:
	return clampf(_levels.get(node, 0.0), 0.0, 1.0) * _screen_level


func set_shown(node: String, visible_now: bool) -> void:
	var n: Node3D = _nodes.get(node)
	if n != null:
		n.visible = visible_now


## The systems process says how far a control's animation should be, from 0 to 100.
func set_motion(node: String, v: float) -> void:
	if flight != null and flight.owns(node):
		return                      # moved by the pilot's hand
	var c: Dictionary = controls.get(node, {})
	var anim: String = c.get("anim", "")
	if node == "LEVER_FLAPS":
		anim = "flaps_lever"
	elif node == "LEVER_ELEVATORTRIM_2":
		anim = "lever_trimtab_elevator_key_pct_2"
	elif node.begins_with("LEVER_THROTTLE_"):
		anim = "throttle_lever_%d" % (int(node.right(1)) - 1)
	if not _anims.has(anim):
		return
	if not _moves.has(anim):
		_moves[anim] = {"value": v, "target": v}
		_pose(anim, v)
		return
	var kind: String = c.get("kind", "")
	var speed := 900.0
	if kind == "button":
		speed = 1800.0
	elif kind == "lever" or node.begins_with("LEVER_"):
		speed = 260.0
	elif kind == "guard":
		speed = 320.0
	elif kind == "breaker":
		# four millimetres: about a fifth of a second by hand, once the spring has let go; a trip is over in a blink
		var by_hand: bool = Time.get_ticks_msec() - int(_touched.get(node, -10000)) < 700
		speed = (750.0 if v > 50.0 else 1100.0) if by_hand else 2800.0
		(_moves[anim] as Dictionary)["ramp"] = 0.07 if by_hand else 0.0
		(_moves[anim] as Dictionary)["age"] = 0.0
	var move: Dictionary = _moves[anim]
	move["target"] = v
	move["speed"] = speed
	# rotary knobs without end stops jump across the join instead of spinning back
	if (kind == "knob" or kind == "pushpull") and absf(v - move["value"]) > 55.0:
		move["value"] = v
		_pose(anim, v)


## FCU knobs: one detent of rotation, as the knob is turned (they have no end stops and no position of their
## own in the systems, so the turn is shown here). A full turn is 32 detents.
const DETENTS := 32.0


func spin(node: String, clockwise: bool) -> void:
	var anim: String = (controls.get(node, {}) as Dictionary).get("anim", "")
	if not _anims.has(anim):
		return
	var s: Dictionary = _spins.get(anim, {"value": 0.0, "target": 0.0})
	s["target"] += (100.0 if clockwise else -100.0) / DETENTS
	_spins[anim] = s


## FCU knobs: show the short push or pull.
func tug(node: String, pulled: bool) -> void:
	var anim := node + "_PULLER"
	if _anims.has(anim):
		_pullers.append({"anim": anim, "time": 0.0, "to": 100.0 if pulled else 0.0})


func _process(delta: float) -> void:
	for anim: String in _moves:
		var m: Dictionary = _moves[anim]
		if m["value"] != m["target"]:
			var pace: float = m.get("speed", 900.0)
			if m.get("ramp", 0.0) > 0.0:
				# a pulled breaker holds for a moment, then gives
				m["age"] += delta
				pace *= clampf(m["age"] / m["ramp"], 0.12, 1.0)
			m["value"] = move_toward(m["value"], m["target"], delta * pace)
			_pose(anim, m["value"])
	for anim: String in _spins:
		var k: Dictionary = _spins[anim]
		if k["value"] != k["target"]:
			# a quick snap into each detent, however fast the knob is wound
			k["value"] = move_toward(k["value"], k["target"], delta * maxf(500.0, absf(k["target"] - k["value"]) * 14.0))
			_pose(anim, fposmod(k["value"], 100.0))
	for p: Dictionary in _pullers.duplicate():
		p["time"] += delta
		var phase: float = clampf(1.0 - absf(p["time"] - 0.12) / 0.12, 0.0, 1.0)
		_pose(p["anim"], lerpf(50.0, p["to"], phase))
		if p["time"] > 0.24:
			_pullers.erase(p)


func _pose(name: String, percent: float) -> void:
	var anim: Dictionary = _anims[name]
	var time: float = lerpf(anim["start"], anim["end"], clampf(percent / 100.0, 0.0, 1.0))
	for track: Dictionary in anim["tracks"]:
		var times: Array = track["t"]
		var i := times.bsearch(time)
		var a := clampi(i - 1, 0, times.size() - 1)
		var b := clampi(i, 0, times.size() - 1)
		var f := 0.0
		if b != a:
			f = clampf((time - times[a]) / (times[b] - times[a]), 0.0, 1.0)
		var u: Array = track["v"][a]
		var w: Array = track["v"][b]
		var node: Node3D = track["node"]
		match track["path"]:
			"translation":
				node.position = Vector3(u[0], u[1], u[2]).lerp(Vector3(w[0], w[1], w[2]), f)
			"rotation":
				var qa := Quaternion(u[0], u[1], u[2], u[3]).normalized()
				var qb := Quaternion(w[0], w[1], w[2], w[3]).normalized()
				node.quaternion = qa.slerp(qb, f)
			"scale":
				node.scale = Vector3(u[0], u[1], u[2]).lerp(Vector3(w[0], w[1], w[2]), f)
