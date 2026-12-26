extends Node3D
## What the windows let in. The flight deck has no light of its own by day: the sky and the apron light it through
## the six panes, so everything here is worked out from the sky, the sun and the weather of the moment.
## Two parts:
##   - an unseen shell round the flight deck that casts shadows only, open exactly where the sun can come in
##     through a pane. The model's own walls have seams, and a low sun shone straight through them.
##   - for every pane a soft light of the sky it looks at, and one of the ground below, which lights the overhead.

const SHELL_LOW := Vector3(-1.68, -0.1, 7.9)
const SHELL_HIGH := Vector3(1.68, 3.3, 12.42)
const PAD := 0.025                      # metres: the opening is a little larger than the glass; the frames shade it
const SKY_GAIN := 1.15
const GROUND_GAIN := 3.4

var panes: Array = []
var _shell := MeshInstance3D.new()
var _sky_lights: Array[SpotLight3D] = []
var _ground_lights: Array[SpotLight3D] = []
var _mean_area := 1.0
var _shadows := true
var _dark := false
var _tints: Array[Color] = []           # what a drawn blind lets through each pane, linear
var _given: Array = []                  # the light of each pane before the blind: [sky, ground]


## "found" is what cockpit.panes() reports: one entry for each window.
func setup(found: Array) -> void:
	panes = found.slice(0, 6)
	if panes.is_empty():
		return
	_mean_area = 0.0
	_tints.resize(panes.size())
	_tints.fill(Color.WHITE)
	for p: Dictionary in panes:
		_mean_area += float(p["area"]) / panes.size()
	_shell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	_shell.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	add_child(_shell)
	for p: Dictionary in panes:
		var inward: Vector3 = -(p["out"] as Vector3)
		var centre: Vector3 = p["centre"]
		# the sky shines in and down; the ground's light comes in low and goes up
		_sky_lights.append(_lamp(centre + inward * 0.06, (inward + Vector3(0.0, -0.45, 0.0)).normalized(), true))
		_ground_lights.append(_lamp(centre + inward * 0.09 + Vector3(0.0, -0.16, 0.0),
				(inward * 0.65 + Vector3(0.0, 0.75, 0.0)).normalized(), false))


func _lamp(at: Vector3, toward: Vector3, shadows: bool) -> SpotLight3D:
	var lamp := SpotLight3D.new()
	lamp.position = at
	lamp.basis = Basis.looking_at(toward, Vector3.UP if absf(toward.y) < 0.98 else Vector3.FORWARD)
	lamp.spot_angle = 86.0
	lamp.spot_angle_attenuation = 1.1
	lamp.spot_range = 3.4
	lamp.spot_attenuation = 0.9
	# no highlights: on glossy glass these would show as lamps that do not exist
	lamp.light_specular = 0.0
	lamp.light_bake_mode = Light3D.BAKE_DISABLED
	lamp.shadow_enabled = shadows
	lamp.shadow_blur = 3.0
	lamp.shadow_bias = 0.04
	lamp.shadow_caster_mask &= ~2      # breakers: too small to shade the sky
	lamp.light_cull_mask &= ~4         # the panes it shines in through need no light from it
	add_child(lamp)
	return lamp


func set_shadows(on: bool) -> void:
	_shadows = on
	for lamp in _sky_lights:
		lamp.shadow_enabled = _shadows and not _dark


## After dark the sky is too faint to throw a shadow anyone could see.
func set_night(night: float) -> void:
	_dark = night > 0.2
	set_shadows(_shadows)


## The shell is built anew for every position of the sun: each side of a box round the flight deck that faces
## the sun, with the panes cut out of it where their sunlight comes through. An ordinary material is enough.
func _build_shell(sun: Vector3) -> void:
	var triangles := PackedVector3Array()
	for axis in 3:
		if absf(sun[axis]) < 0.001:
			continue
		var level := SHELL_HIGH[axis] if sun[axis] > 0.0 else SHELL_LOW[axis]
		var a := (axis + 1) % 3
		var b := (axis + 2) % 3
		var pieces: Array = [PackedVector2Array([Vector2(SHELL_LOW[a], SHELL_LOW[b]),
				Vector2(SHELL_HIGH[a], SHELL_LOW[b]), Vector2(SHELL_HIGH[a], SHELL_HIGH[b]),
				Vector2(SHELL_LOW[a], SHELL_HIGH[b])])]
		for p: Dictionary in panes:
			if sun.dot(p["out"]) < 0.02:
				continue             # the sun cannot come in through a pane that faces away from it
			var hole := PackedVector2Array()
			for c: Vector2 in p["shape"]:
				var grown := c + c.normalized() * PAD
				var at: Vector3 = (p["centre"] as Vector3) + (p["u"] as Vector3) * grown.x + (p["v"] as Vector3) * grown.y
				at += sun * ((level - at[axis]) / sun[axis])
				hole.append(Vector2(at[a], at[b]))
			if _area(hole) < 0.0:
				hole.reverse()
			var left: Array = []
			for piece: PackedVector2Array in pieces:
				left.append_array(_without(piece, hole))
			pieces = left
		for piece: PackedVector2Array in pieces:
			for i in range(1, piece.size() - 1):
				for c: Vector2 in [piece[0], piece[i], piece[i + 1]]:
					var at := Vector3.ZERO
					at[axis] = level
					at[a] = c.x
					at[b] = c.y
					triangles.append(at)
	var mesh := ArrayMesh.new()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = triangles
	if not triangles.is_empty():
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var plain := StandardMaterial3D.new()
		plain.cull_mode = BaseMaterial3D.CULL_DISABLED
		mesh.surface_set_material(0, plain)
	_shell.mesh = mesh


static func _area(shape: PackedVector2Array) -> float:
	var area := 0.0
	for i in shape.size():
		area += shape[i].cross(shape[(i + 1) % shape.size()]) / 2.0
	return area


## What is left of a convex piece when a convex hole (both anticlockwise) is cut out of it, in convex pieces.
static func _without(piece: PackedVector2Array, hole: PackedVector2Array) -> Array:
	var left := []
	var rest := piece
	for i in hole.size():
		var from := hole[i]
		var to := hole[(i + 1) % hole.size()]
		var outside := _half(rest, to, from)
		if outside.size() >= 3 and _area(outside) > 0.000001:
			left.append(outside)
		rest = _half(rest, from, to)
		if rest.size() < 3:
			break
	return left


## The part of a convex shape on the left of the line from "from" to "to".
static func _half(shape: PackedVector2Array, from: Vector2, to: Vector2) -> PackedVector2Array:
	var kept := PackedVector2Array()
	var along := to - from
	for i in shape.size():
		var p := shape[i]
		var q := shape[(i + 1) % shape.size()]
		var dp := along.cross(p - from)
		var dq := along.cross(q - from)
		if dp >= 0.0:
			kept.append(p)
		if (dp > 0.0 and dq < 0.0) or (dp < 0.0 and dq > 0.0):
			kept.append(p.lerp(q, dp / (dp - dq)))
	return kept


## The colour of the sky in one direction, in linear light; the same sums as the sky's shader, without detail.
static func sky_light(sky: Dictionary, sun: Vector3, d: Vector3) -> Color:
	var up := maxf(d.y, 0.0)
	var flat := Vector2(d.x, d.z).normalized()
	var round_sun := maxf(flat.dot(Vector2(sun.x, sun.z).normalized()), 0.0)
	var low := (sky["horizon"] as Color).srgb_to_linear().lerp((sky["sunward"] as Color).srgb_to_linear(),
			pow(round_sun, 3.0))
	var col := low.lerp((sky["zenith"] as Color).srgb_to_linear(), pow(up, 0.5))
	var puff := (sky["cloud_shade"] as Color).srgb_to_linear().lerp((sky["cloud_lit"] as Color).srgb_to_linear(),
			0.4 + 0.4 * round_sun)
	var cloudy := clampf(maxf(float(sky["cover"]) * 1.1 - 0.15, float(sky.get("overcast", 0.0))), 0.0, 1.0)
	return col.lerp(puff, cloudy * 0.85)


## Sets the window lights for the sky, the sun and the lit ground. "ground" is the light the apron throws back
## (linear). Returns the colour and strength of the light that comes in on the whole.
func light(sky: Dictionary, sun: Vector3, ground: Color) -> Color:
	if panes.is_empty():
		return Color(0, 0, 0)
	_build_shell(sun)
	_given.clear()
	var all := Color(0, 0, 0)
	for k in panes.size():
		var p: Dictionary = panes[k]
		var out: Vector3 = p["out"]
		var from_sky := Color(0, 0, 0)
		var from_ground := Color(0, 0, 0)
		var weight := 0.0
		# what this pane looks at: a spread of directions on its outer side, the head-on ones counting most
		for i in 48:
			var y := 1.0 - 2.0 * (i + 0.5) / 48.0
			var r := sqrt(1.0 - y * y)
			var d := Vector3(cos(i * 2.39996) * r, y, sin(i * 2.39996) * r)
			var w := d.dot(out)
			if w <= 0.0:
				continue
			weight += w
			if d.y >= 0.0:
				from_sky += sky_light(sky, sun, d) * w
			else:
				from_ground += ground * w
		var share := float(p["area"]) / _mean_area / maxf(weight, 0.001)
		_given.append([from_sky * share, from_ground * share])
		_give(_sky_lights[k], from_sky * share * _tints[k], SKY_GAIN)
		_give(_ground_lights[k], from_ground * share * _tints[k], GROUND_GAIN)
		all += (from_sky + from_ground) * _tints[k] * (share / panes.size())
	return all


## A blind over pane "k" now lets through this much of each colour.
func tint(k: int, passes: Color) -> void:
	if k >= _tints.size() or _tints[k] == passes:
		return
	_tints[k] = passes
	if k < _given.size():
		_give(_sky_lights[k], (_given[k][0] as Color) * passes, SKY_GAIN)
		_give(_ground_lights[k], (_given[k][1] as Color) * passes, GROUND_GAIN)


func _give(lamp: SpotLight3D, amount: Color, gain: float) -> void:
	var peak := maxf(maxf(amount.r, amount.g), maxf(amount.b, 0.00001))
	lamp.light_color = Color(amount.r / peak, amount.g / peak, amount.b / peak).linear_to_srgb()
	lamp.light_energy = peak * gain
	lamp.visible = lamp.light_energy > 0.001
