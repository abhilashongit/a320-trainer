extends Node
## What the window glass mirrors after dark: the flight deck itself, seen truly, pane by pane.
##
## For each pane a camera stands where the pilot's eye appears to be behind the glass (his eye mirrored in the
## pane) and looks back square to it, with its near plane lying on the glass. Its picture therefore covers the pane
## exactly, and the window's shader reads it by where on the pane it is (weather.gd, WINDOW).
## A picture is only taken again when the head, the lamps or the displays have changed, one pane a frame.

const PER_METRE := 450.0        # pixels of the picture for each metre of glass
const LARGEST := 480
const REFRESH := 1.0            # seconds: the displays move on while the head is still
const FAR := 9.0
const GAP := 3                 # frames between two pictures at the least: with a moving head each pane lags a little
const SKIN := 0.008             # metres: what lies on the glass itself (the pane, its drops) is left out
## Left out of the picture: window panes, apron, cabin rain, scenery, own aircraft, bridge, second drawing of screens.
const HIDDEN := 4 | 8 | 16 | 64 | 128 | 256 | 512

var on := true
var _camera: Camera3D
var _environment: Environment
var _main: Environment
var _panes: Array = []          # per pane: centre, out, right, up, size, view, eye, material, seen, age, slide
var _dark := 0.0
var _night := 0.0
var _rain := 0.0
var world: Node
var _quality := 1
var _next := 0
var _since := 0


## "found" is cockpit.panes(); "glass" the window materials with the meshes they are on: [mesh, material].
func setup(camera: Camera3D, environment: Environment, found: Array, glass: Array) -> void:
	_camera = camera
	_main = environment
	for p: Dictionary in found:
		var out: Vector3 = p["out"]
		var centre: Vector3 = p["centre"]
		var up := (Vector3.UP - out * out.y).normalized()
		var right := up.cross(out).normalized()      # to the right for one who looks in from outside
		var low := Vector2(INF, INF)
		var high := Vector2(-INF, -INF)
		for c: Vector2 in p["shape"]:
			var at: Vector3 = (p["u"] as Vector3) * c.x + (p["v"] as Vector3) * c.y
			var q := Vector2(at.dot(right), at.dot(up))
			low = low.min(q)
			high = high.max(q)
		var size := high - low + Vector2(0.06, 0.06)
		centre += right * ((low.x + high.x) * 0.5) + up * ((low.y + high.y) * 0.5)
		var view := SubViewport.new()
		view.size = Vector2i(size * minf(PER_METRE, LARGEST / maxf(size.x, size.y)))
		view.use_hdr_2d = true
		view.msaa_3d = Viewport.MSAA_DISABLED
		view.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
		view.positional_shadow_atlas_size = 0
		view.mesh_lod_threshold = 14.0
		view.render_target_update_mode = SubViewport.UPDATE_DISABLED
		add_child(view)
		var eye := Camera3D.new()
		# the flight deck only: no scenery, own aircraft, bridge, rain, window panes or second drawing of the screens
		eye.cull_mask = camera.cull_mask & ~HIDDEN
		view.add_child(eye)
		_panes.append({"centre": centre, "out": out, "right": right, "up": up, "size": size, "view": view,
				"eye": eye, "materials": [], "seen": Vector3.INF, "age": INF, "stale": true, "slide": p.get("slide", 0.0)})
	# give every window surface the picture of the pane it lies nearest to
	for entry: Array in glass:
		var mi: MeshInstance3D = entry[0]
		var box := mi.global_transform * mi.get_aabb()
		for pane: Dictionary in _panes:
			if box.grow(0.03).has_point(pane["centre"]):
				(pane["materials"] as Array).append(entry[1])


## Time of day, rain (mm an hour) or quality changed.
func set_conditions(night: float, rain: float, quality: int) -> void:
	_night = night
	_rain = rain
	_dark = clampf((night - 0.2) / 0.6, 0.0, 1.0)
	_quality = quality
	# the flight deck lit exactly as the eye sees it, with nothing added that belongs to the finished picture
	_environment = _main.duplicate()
	_environment.background_mode = Environment.BG_COLOR
	_environment.background_color = Color.BLACK
	_environment.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	_environment.tonemap_exposure = 1.0
	_environment.glow_enabled = false
	_environment.ssao_enabled = false
	_environment.ssr_enabled = false
	_environment.ssil_enabled = false
	_environment.fog_enabled = false
	_environment.adjustment_enabled = false
	for pane: Dictionary in _panes:
		(pane["eye"] as Camera3D).environment = _environment
		pane["stale"] = true
		for m: ShaderMaterial in pane["materials"]:
			# drops and streams on the outer face break up the image it gives
			m.set_shader_parameter("wet", clampf(rain / 8.0, 0.0, 1.0))
			if not active():
				m.set_shader_parameter("mirror_on", 0.0)


func active() -> bool:
	return on and _dark > 0.0 and _quality < 2


func _process(delta: float) -> void:
	var quality: int = world.quality
	if quality != _quality and _main != null:
		set_conditions(_night, _rain, quality)
	if _panes.is_empty() or not active():
		return
	_since += 1
	if _since < GAP:
		return
	var from := _camera.global_position
	var planes := _camera.get_frustum()
	for i in _panes.size():
		_panes[i]["age"] += delta
	# one pane a frame: the next one in turn that is in view and out of date
	for k in _panes.size():
		var i := (_next + k) % _panes.size()
		var pane: Dictionary = _panes[i]
		if (pane["materials"] as Array).is_empty():
			continue
		var centre: Vector3 = pane["centre"]
		if not _in_view(planes, centre, (pane["size"] as Vector2).length() * 0.5):
			continue
		var moved := from.distance_to(pane["seen"]) > 0.004
		if not (moved or pane["stale"] or pane["age"] > REFRESH):
			continue
		if _take(pane, from):
			_next = i + 1
			_since = 0
			return


func _in_view(planes: Array, centre: Vector3, radius: float) -> bool:
	for plane: Plane in planes:
		if plane.distance_to(centre) > radius:
			return false
	return true


func _take(pane: Dictionary, from: Vector3) -> bool:
	var out: Vector3 = pane["out"]
	var centre: Vector3 = pane["centre"]
	var inside := (centre - from).dot(out)          # how far the eye is from the glass, on the cabin side
	if inside < 0.03:
		return false
	var mirrored := from + out * (2.0 * inside)
	var right: Vector3 = pane["right"]
	var up: Vector3 = pane["up"]
	var eye: Camera3D = pane["eye"]
	# the camera looks along -out (back into the cabin), square to the pane
	var near := inside + SKIN
	eye.global_transform = Transform3D(Basis(right, up, out), mirrored)
	var to := centre - mirrored
	var size: Vector2 = pane["size"]
	eye.keep_aspect = Camera3D.KEEP_HEIGHT
	var k := near / inside       # the frustum is stated on the near plane, a hair this side of the glass
	eye.set_frustum(size.y * k, Vector2(to.dot(right), to.dot(up)) * k, near, near + FAR)
	var view: SubViewport = pane["view"]
	view.render_target_update_mode = SubViewport.UPDATE_ONCE
	pane["seen"] = from
	pane["age"] = 0.0
	pane["stale"] = false
	for m: ShaderMaterial in pane["materials"]:
		m.set_shader_parameter("mirror", view.get_texture())
		m.set_shader_parameter("mirror_centre", centre)
		m.set_shader_parameter("mirror_right", right)
		m.set_shader_parameter("mirror_up", up)
		m.set_shader_parameter("mirror_size", size)
		m.set_shader_parameter("mirror_out", out)
		m.set_shader_parameter("mirror_on", _dark)
	return true
