extends Node3D
## Sun visors and roller blinds.
##
## The visors are FlyByWire's own: a smoked plate on an arm with a ball joint above the corner of each windshield,
## modelled stowed. They come down in front of the windshield and swing round to the side window, and stay where they
## are left, as a friction joint does.
##
## The blinds are not in the model. Airbus shows them in "Use of non-certified equipment on cockpit windows" (Safety
## First, figure 8): clear amber film on the sliding and the rear side windows, drawn down from the top and hooked at
## the sill, a little narrower than the pane. The maker's list (Vision Systems) names one for each of those four windows.
## Provisional, fitted by eye: how much light the film passes, its exact width, the swing of the arm, and the sounds.

const Hearing := preload("res://scripts/hearing.gd")
const Trays := preload("res://scripts/trays.gd")
const DATA := "res://data/visor.json"
const WHO := {"L": "Captain's", "R": "First officer's"}
const PIVOT := Vector3(0.627, 2.385, 11.185)            # the ball, captain's side (measured on the model)
const ARM := Vector3(-0.007, 0.474, -0.880)             # the plate's long way as modelled, away from the ball
const ACROSS := Vector3(-0.978, 0.182, 0.105)           # its short way, away from the arm
const FRONT := [Vector3(-0.985, -0.10, 0.14), Vector3(0.0, -0.95, 0.31)]
const SIDE := [Vector3(0.36, -0.17, -0.93), Vector3(0.42, -0.88, 0.22)]
const SMOKE := Color(0.35, 0.22, 0.12)                  # FlyByWire's colour for the plate, taken as what it lets through
const AMBER := Color(0.80, 0.45, 0.022)                 # read from the photograph
const SWING_REACH := 380.0                              # pixels of pointer travel, windshield to side window
const LOWER_REACH := 260.0                              # and stowed to lowered
const GAP := 0.030                                      # film to glass, metres
const ROLL := 0.0085                                    # radius of the roller tube
const WIDE := {"2": Vector2(-0.215, 0.265), "3": Vector2(-0.165, 0.275)}   # film edges, metres forward of the pane's middle
const NAMES := {"2": "sliding window", "3": "rear window"}

const FILM := """shader_type spatial;
render_mode blend_mul, unshaded, cull_disabled, depth_draw_never, shadows_disabled;
uniform vec3 passes;
uniform float crinkle = 0.0;
uniform float hem = 0.0;
varying vec3 spot;
void vertex() { spot = VERTEX; }
void fragment() {
	// thicker to look through at a slant
	float slant = 1.0 / clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.35, 1.0);
	float wave = crinkle * (sin(spot.x * 31.0 + sin(spot.y * 9.0) * 1.7) * 0.5 + sin(spot.y * 23.0 + spot.x * 11.0) * 0.5);
	float layers = 1.0 + step(1.0 - hem, UV.y) * 1.0;
	ALBEDO = pow(passes, vec3(slant * layers * (1.0 + 0.10 * wave)));
}
"""
## Seen by the sun only: lets through its share of the light as a fine screen of holes.
const VEIL := """shader_type spatial;
render_mode cull_disabled;
uniform float passes;
void fragment() {
	if (fract(52.9829189 * fract(dot(floor(FRAGCOORD.xy), vec2(0.06711056, 0.00583715)))) < passes) { discard; }
}
"""

signal settled
var say: Callable
var daylight: Node3D                 # the window lights, tinted by a drawn blind
var windows: Node3D
var ok := false
var visors := {}
var blinds := {}
var _sounds := {}
var _player: AudioStreamPlayer3D
var _film_shader := Shader.new()
var _veil_shader := Shader.new()


# ---------------------------------------------------------------- building

static func _frame(arm: Vector3, across: Vector3) -> Basis:
	var a := arm.normalized()
	var c := (across - a * across.dot(a)).normalized()
	return Basis(a, c, a.cross(c))


## Lifts the plates and arms out of the model, before the materials and click surfaces are made.
func build(model: Node3D, nodes: Dictionary) -> void:
	_film_shader.code = FILM
	_veil_shader.code = VEIL
	var spec: Variant = JSON.parse_string(FileAccess.get_file_as_string(DATA))
	if spec == null:
		push_warning("visors: data/visor.json is missing; the visors stay stowed")
		return
	for S: String in spec:
		var m := Vector3(1.0 if S == "L" else -1.0, 1.0, 1.0)
		var pivot := Node3D.new()
		pivot.name = "VisorPivot_" + S
		pivot.position = PIVOT * m
		model.add_child(pivot)
		var parts := []
		for node: String in spec[S]:
			var mi := nodes.get(node) as MeshInstance3D
			if mi == null:
				continue
			var cut := Trays._split(mi, model, {"part": spec[S][node]})
			if not cut.has("part"):
				push_warning("visors: not found in %s" % node)
				continue
			var part: MeshInstance3D = cut["part"]
			part.name = ("VISOR_PLATE_" if node.contains("GLASS") else "VISOR_ARM_") + S
			pivot.add_child(part)
			part.transform = pivot.transform.affine_inverse() * (model.global_transform.affine_inverse() * mi.global_transform)
			parts.append(part)
		if parts.size() < 2:
			continue
		var home := _frame(ARM * m, ACROSS * m)
		visors[S] = {"S": S, "pivot": pivot, "parts": parts, "home": home.inverse(),
				"stow": home.get_rotation_quaternion(), "front": _frame(FRONT[0] * m, FRONT[1] * m).get_rotation_quaternion(),
				"side": _frame(SIDE[0] * m, SIDE[1] * m).get_rotation_quaternion(),
				"down": 0.0, "down_to": 0.0, "round": 0.0, "round_to": 0.0, "held": false, "moving": false}
	ok = visors.size() == 2


## After the click surfaces: the moved parts answer as the visor, and the plates get glass that dims what is behind.
func tag() -> void:
	for S: String in visors:
		var visor: Dictionary = visors[S]
		for part: MeshInstance3D in visor["parts"]:
			for body: Node in part.find_children("*", "StaticBody3D", true, false):
				body.set_meta("control", "VISOR_" + S)
			if String(part.name).begins_with("VISOR_PLATE"):
				# the plate has two faces: each takes half
				part.material_override = _film(Color(sqrt(SMOKE.r), sqrt(SMOKE.g), sqrt(SMOKE.b)), 0.0, 0.0, 0.10)
				part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				if part.find_children("*", "StaticBody3D", true, false).is_empty():
					_surface(part, part.mesh.create_trimesh_shape(), Transform3D.IDENTITY, "VISOR_" + S)
				_shade(part, part.mesh, SMOKE.get_luminance(), 1)


func _film(passes: Color, crinkle: float, hem: float, sheen: float) -> ShaderMaterial:
	var film := ShaderMaterial.new()
	film.shader = _film_shader
	film.set_shader_parameter("passes", Vector3(passes.r, passes.g, passes.b))
	film.set_shader_parameter("crinkle", crinkle)
	film.set_shader_parameter("hem", hem)
	film.render_priority = 2
	var gloss := StandardMaterial3D.new()       # what the polished face itself reflects
	gloss.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	gloss.albedo_color = Color(passes.r, passes.g, passes.b, sheen * 0.5)
	gloss.roughness = 0.12
	gloss.metallic_specular = 0.5
	gloss.cull_mode = BaseMaterial3D.CULL_DISABLED
	gloss.render_priority = 3
	film.next_pass = gloss
	return film


func _surface(on: Node3D, form: Shape3D, at: Transform3D, control: String) -> CollisionShape3D:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	body.set_meta("control", control)
	var shape := CollisionShape3D.new()
	shape.shape = form
	shape.transform = at
	body.add_child(shape)
	on.add_child(body)
	return shape


func _shade(on: Node3D, mesh: Mesh, passes: float, layer: int) -> MeshInstance3D:
	var veil := MeshInstance3D.new()
	veil.mesh = mesh
	var dots := ShaderMaterial.new()
	dots.shader = _veil_shader
	dots.set_shader_parameter("passes", passes)
	veil.material_override = dots
	veil.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	veil.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	veil.layers = layer
	on.add_child(veil)
	return veil


## Hangs a blind over each side window. "panes" is what cockpit.panes() reports.
func hang(panes: Array) -> void:
	var tube_paint := StandardMaterial3D.new()
	tube_paint.albedo_color = Color(0.32, 0.36, 0.41)
	tube_paint.roughness = 0.55
	var black := StandardMaterial3D.new()
	black.albedo_color = Color(0.02, 0.02, 0.022)
	black.roughness = 0.35
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color(0.62, 0.62, 0.6)
	steel.metallic = 1.0
	steel.roughness = 0.3
	for k in panes.size():
		var p: Dictionary = panes[k]
		var c: Vector3 = p["centre"]
		if c.z > 11.5:
			continue                     # the windshields have the visors
		var S := "L" if c.x > 0.0 else "R"
		var which := "2" if absf(float(p["slide"])) > 0.5 else "3"
		var u: Vector3 = p["u"]
		var ahead := signf(u.z)          # forward along the pane
		var wide: Vector2 = WIDE[which]
		var from := wide.x if ahead > 0.0 else -wide.y
		var to := wide.y if ahead > 0.0 else -wide.x
		var shape: PackedVector2Array = p["shape"]
		var top := INF
		var foot := -INF
		for corner in shape:
			top = minf(top, corner.y)
			foot = maxf(foot, corner.y)
		top -= 0.004
		foot -= 0.012
		var frame := Node3D.new()
		frame.name = "BLIND_%s%s" % [S, which]
		# x across the film, y up it, z into the flight deck
		var y := -(p["v"] as Vector3)
		var z := -(p["out"] as Vector3)
		var x := y.cross(z)
		var middle := (from + to) * 0.5
		frame.basis = Basis(x, y, z)
		frame.position = c + u * middle + (p["v"] as Vector3) * top + z * GAP
		var holder: Node = self
		if which == "2" and windows != null and windows.sides.has(S):
			holder = windows.sides[S]["pivot"]       # it rides on the window it covers
		holder.add_child(frame)
		if holder != self:
			frame.global_transform = Transform3D(frame.basis, frame.position)
		var width := to - from
		var length := foot - top
		var tube := _part(frame, CylinderMesh.new(), tube_paint)
		(tube.mesh as CylinderMesh).top_radius = ROLL
		(tube.mesh as CylinderMesh).bottom_radius = ROLL
		(tube.mesh as CylinderMesh).height = width + 0.024
		tube.rotation = Vector3(0.0, 0.0, PI / 2.0)
		for end: float in [-1.0, 1.0]:
			var cap := _part(frame, BoxMesh.new(), black)
			(cap.mesh as BoxMesh).size = Vector3(0.006, 0.024, 0.026)
			cap.position = Vector3(end * (width * 0.5 + 0.013), 0.0, -0.004)
		var film := _part(frame, PlaneMesh.new(), null)
		var sheet := film.mesh as PlaneMesh
		sheet.orientation = PlaneMesh.FACE_Z
		sheet.size = Vector2(width, 1.0)
		sheet.subdivide_depth = 6
		sheet.subdivide_width = 6
		film.material_override = _film(AMBER, 1.0, 0.03, 0.16)
		var veil := _shade(film, sheet, AMBER.get_luminance(), 2)
		var bar := _part(frame, CylinderMesh.new(), steel)
		(bar.mesh as CylinderMesh).top_radius = 0.0022
		(bar.mesh as CylinderMesh).bottom_radius = 0.0022
		(bar.mesh as CylinderMesh).height = width
		bar.rotation = Vector3(0.0, 0.0, PI / 2.0)
		var knob := _part(frame, SphereMesh.new(), black)
		(knob.mesh as SphereMesh).radius = 0.0075
		(knob.mesh as SphereMesh).height = 0.015
		var clip := _part(frame, BoxMesh.new(), black)          # the hook at the sill
		(clip.mesh as BoxMesh).size = Vector3(0.022, 0.010, 0.012)
		clip.position = Vector3(0.0, -length - 0.010, -0.004)
		var grip := BoxShape3D.new()
		var touch := _surface(frame, grip, Transform3D.IDENTITY, String(frame.name))
		blinds[String(frame.name)] = {"node": String(frame.name), "S": S, "which": which, "pane": k, "frame": frame,
				"film": film, "veil": veil, "bar": bar, "knob": knob, "grip": grip, "touch": touch, "width": width,
				"length": length, "cover": width * length / float(p["area"]),
				"at": 0.0, "to": 0.0, "held": false, "moving": false}
		_place_blind(blinds[String(frame.name)])


static func _part(on: Node3D, mesh: PrimitiveMesh, material: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = material
	mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	on.add_child(mi)
	return mi


func _ready() -> void:
	for name: String in ["slide_out", "slide_in", "latch", "grab", "flat"]:
		_sounds[name] = AudioStreamWAV.load_from_file("res://data/tray/snd_%s.wav" % name)
	_player = AudioStreamPlayer3D.new()
	_player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
	_player.attenuation_filter_db = 0.0
	_player.bus = "Cockpit"
	add_child(_player)


# ---------------------------------------------------------------- working them

func works(node: String) -> bool:
	return node.begins_with("VISOR_") or node.begins_with("BLIND_")


func reset() -> void:
	for S: String in visors:
		(visors[S] as Dictionary).merge({"down": 0.0, "down_to": 0.0, "round": 0.0, "round_to": 0.0, "held": false}, true)
		_place_visor(visors[S])
	for b: String in blinds:
		(blinds[b] as Dictionary).merge({"at": 0.0, "to": 0.0, "held": false}, true)
		_place_blind(blinds[b])
	settled.emit()


func _noise(name: String, at: Vector3, volume: float, pitch := 1.0) -> void:
	if _player == null or _sounds.get(name) == null:
		return
	_player.stream = Hearing.fit(_sounds[name])
	_player.global_position = at
	_player.volume_db = volume
	_player.pitch_scale = pitch
	_player.play()


func grab(node: String) -> void:
	var one: Dictionary = visors.get(node.right(1), {}) if node.begins_with("VISOR_") else blinds.get(node, {})
	if not one.is_empty():
		one["held"] = true


func drag(camera: Camera3D, node: String, relative: Vector2) -> void:
	if node.begins_with("VISOR_"):
		var visor: Dictionary = visors[node.right(1)]
		# The plate's true path first comes towards the eye, which looks like the wrong way on the screen: so the hand
		# only says which end it wants. Across takes it round, towards the side window's end of the screen; up and
		# down stows and lowers it.
		var outboard := _plate_at(visor, 1.0, 1.0) - _plate_at(visor, 1.0, 0.0)
		var way := 1.0 if camera.global_basis.x.dot(outboard) >= 0.0 else -1.0
		if absf(relative.x) > absf(relative.y) * 0.6 and visor["down"] > 0.5:
			visor["round"] = clampf(visor["round"] + relative.x * way / SWING_REACH, 0.0, 1.0)
		if absf(relative.y) > absf(relative.x) * 0.6:
			visor["down"] = clampf(visor["down"] + relative.y / LOWER_REACH, 0.0, 1.0)
		visor["down_to"] = visor["down"]
		visor["round_to"] = visor["round"]
		_place_visor(visor)
		return
	var blind: Dictionary = blinds[node]
	var frame: Node3D = blind["frame"]
	var way := _way(camera, frame.global_position, frame.global_position - frame.global_basis.y * float(blind["length"]) * 0.1, 0.1)
	if way.length() > 20.0:
		blind["at"] = clampf(blind["at"] + relative.dot(way) / way.length_squared(), 0.0, 1.0)
		blind["to"] = blind["at"]
		_place_blind(blind)


static func _way(camera: Camera3D, from: Vector3, to: Vector3, step: float) -> Vector2:
	if camera.is_position_behind(from) or camera.is_position_behind(to):
		return Vector2.ZERO
	return (camera.unproject_position(to) - camera.unproject_position(from)) / step


func release(node: String, clicked: bool) -> void:
	if node.begins_with("VISOR_"):
		var visor: Dictionary = visors[node.right(1)]
		visor["held"] = false
		if clicked:
			visor["down_to"] = 0.0 if visor["down_to"] > 0.5 else 1.0
			_noise("grab", (visor["pivot"] as Node3D).global_position, -10.0)
			if visor["down_to"] < 0.5 and node.ends_with("L") and say.is_valid():
				say.call("Stowing the captain's visor: keep it clear of the ADIRS selectors beside it")
		elif visor["down"] < 0.12:
			visor["down_to"] = 0.0
		return
	var blind: Dictionary = blinds[node]
	blind["held"] = false
	if clicked:
		blind["to"] = 0.0 if blind["to"] > 0.5 else 1.0
	else:
		blind["to"] = 1.0 if blind["at"] > 0.85 else 0.0       # not hooked: the spring takes it back up
	_noise("slide_out" if blind["to"] > 0.5 else "slide_in", (blind["frame"] as Node3D).global_position, -9.0, 1.25)


func scroll(node: String, steps: float) -> void:
	if node.begins_with("VISOR_"):
		var visor: Dictionary = visors[node.right(1)]
		if visor["down_to"] < 0.5:
			visor["down_to"] = 1.0
		else:
			visor["round_to"] = clampf(visor["round_to"] + steps * 0.12, 0.0, 1.0)
		return
	blinds[node]["to"] = 0.0 if steps > 0.0 else 1.0


func describe(node: String) -> String:
	if node.begins_with("VISOR_"):
		var S := node.right(1)
		var visor: Dictionary = visors[S]
		var where := "stowed"
		if visor["down"] > 0.5:
			where = "at the windshield" if visor["round"] < 0.35 else ("at the side window" if visor["round"] > 0.65 else "part way round")
		elif visor["down"] > 0.02:
			where = "part way down"
		var text := "%s sun visor: %s\nclick to %s, drag or scroll to swing it" % [WHO[S], where, "stow" if visor["down"] > 0.5 else "lower"]
		if S == "L":
			text += "\nAirbus: mind the ADIRS selectors when moving it"
		return text
	var blind: Dictionary = blinds[node]
	return "%s roller blind, %s: %s\nclick or drag to %s" % [WHO[blind["S"]], NAMES[blind["which"]],
			"hooked at the sill" if blind["at"] > 0.98 else ("rolled up" if blind["at"] < 0.02 else "part way"),
			"let it up" if blind["to"] > 0.5 else "draw it down"]


func _process(delta: float) -> void:
	var step := minf(delta, 0.05)
	var rest := false
	for S: String in visors:
		var visor: Dictionary = visors[S]
		if visor["held"]:
			visor["moving"] = true
			continue
		if visor["down"] != visor["down_to"] or visor["round"] != visor["round_to"]:
			visor["down"] = move_toward(visor["down"], visor["down_to"], step / 0.8)
			visor["round"] = move_toward(visor["round"], visor["round_to"], step / 0.9)
			visor["moving"] = true
			_place_visor(visor)
		elif visor["moving"]:
			visor["moving"] = false
			rest = true
	for name: String in blinds:
		var blind: Dictionary = blinds[name]
		if blind["held"]:
			blind["moving"] = true
			continue
		if blind["at"] != blind["to"]:
			blind["at"] = move_toward(blind["at"], blind["to"], step / (0.7 if blind["to"] > 0.5 else 0.45))
			blind["moving"] = true
			_place_blind(blind)
		elif blind["moving"]:
			blind["moving"] = false
			rest = true
			_noise("latch", (blind["frame"] as Node3D).global_position, -8.0, 1.3)
	if rest:
		settled.emit()


# ---------------------------------------------------------------- placing them

func _turned(visor: Dictionary, down: float, round_: float) -> Basis:
	var out: Quaternion = (visor["front"] as Quaternion).slerp(visor["side"], smoothstep(0.0, 1.0, round_))
	# straight down the plate would sweep through the overhead panel: it first rolls down beside the pilot, then swings
	var q := (visor["stow"] as Quaternion).slerp((visor["side"] as Quaternion).slerp(out, smoothstep(0.4, 1.0, down)),
			smoothstep(0.0, 0.6, down))
	return Basis(q) * (visor["home"] as Basis)


func _plate_at(visor: Dictionary, down: float, round_: float) -> Vector3:
	var pivot: Node3D = visor["pivot"]
	var m := Vector3(1.0 if visor["S"] == "L" else -1.0, 1.0, 1.0)
	return pivot.get_parent().global_transform * (pivot.position + _turned(visor, down, round_) * ((ARM * 0.25 + ACROSS * 0.1) * m))


func _place_visor(visor: Dictionary) -> void:
	(visor["pivot"] as Node3D).basis = _turned(visor, visor["down"], visor["round"])


func _place_blind(blind: Dictionary) -> void:
	var at: float = blind["at"]
	var shown := maxf(at, 0.018) * float(blind["length"])        # rolled up, only the hem shows
	var film: MeshInstance3D = blind["film"]
	film.scale = Vector3(1.0, shown, 1.0)
	film.position = Vector3(0.0, -shown * 0.5, -ROLL * 0.6)
	(film.material_override as ShaderMaterial).set_shader_parameter("hem", clampf(0.014 / shown, 0.0, 1.0))
	(blind["bar"] as Node3D).position = Vector3(0.0, -shown, -ROLL * 0.6)
	(blind["knob"] as Node3D).position = Vector3(0.0, -shown + 0.002, -ROLL * 0.6 + 0.009)
	var grip: BoxShape3D = blind["grip"]
	grip.size = Vector3(float(blind["width"]) + 0.02, shown + 0.03, 0.022)
	(blind["touch"] as Node3D).position = Vector3(0.0, -shown * 0.5, 0.0)
	if daylight != null:
		daylight.tint(blind["pane"], Color.WHITE.lerp(AMBER, clampf(at * float(blind["cover"]), 0.0, 1.0)))
