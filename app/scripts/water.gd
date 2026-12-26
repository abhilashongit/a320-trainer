extends Node
## Water on the six window panes, as drops that behave like drops. Rain lands as small beads, and as larger drops that
## stay where they are until they are heavy enough to run. A running drop goes down the glass in fits and starts,
## wanders, swallows what it meets, and leaves a wet track broken into tiny beads. Drops that touch become one. The
## wiper takes all of it away and leaves a ridge at the end of its stroke.
##
## The water is a field drawn into one large picture for all the panes, about a pixel a millimetre: every drop adds a
## soft hill, and there is water where the hills come above a level. So neighbours flow together of their own accord.
## The beads lie in a picture that is never wiped clean, only worn away; the larger drops are drawn anew every frame.
## rain.gd turns the field into curved surfaces that bend the view.

const SIZE := Vector2i(2560, 1472)
const LEVEL := 0.30                     # there is water where the field is higher than this
const REACH := 1.488                    # how much wider a drop's hill is than the drop itself
const CELL := 0.011                     # metres: the squares in which running drops look for others
const STAMPS := 512                     # beads that can be laid in one frame
const ERASERS := 256

const HILL := """
shader_type canvas_item;
render_mode blend_add, unshaded;
varying flat vec4 own;                  // number, strength, sag, film
void vertex() { own = INSTANCE_CUSTOM; }
void fragment() {
	vec2 q = UV * 2.0 - 1.0;
	// heavier at the foot, and never quite round
	q.y += own.z * 0.22 * (1.0 - q.y * q.y);
	q.x *= 1.0 + own.z * 0.28 * (0.5 - q.y);
	float turn = atan(q.y, q.x);
	float r = length(q) * (1.0 + 0.075 * sin(turn * 2.0 + own.x * 37.0) + 0.055 * sin(turn * 3.0 + own.x * 91.0) + 0.03 * sin(turn * 5.0 + own.x * 53.0));
	float h = max(1.0 - r * r, 0.0);
	COLOR = vec4(h * h * own.y, h * own.w, 0.0, 1.0);
}
"""
const ERASE := """
shader_type canvas_item;
render_mode blend_mul, unshaded;
void fragment() {
	float r = length(UV * 2.0 - 1.0);
	float k = smoothstep(0.62, 1.0, r);
	COLOR = vec4(k, 1.0, 1.0, 1.0);
}
"""
const WEAR := """
shader_type canvas_item;
render_mode blend_mul, unshaded;
uniform vec2 keep = vec2(1.0);
void fragment() { COLOR = vec4(keep, 1.0, 1.0); }
"""

class Pane:
	var side := 1.0
	var origin := Vector2.ZERO           # its corner in the picture, pixels
	var low := Vector2.ZERO              # its corner in its own measure, metres
	var high := Vector2.ZERO
	var scale := 1.0                     # pixels a metre
	var hull := PackedVector2Array()
	var area := 0.5
	var facing := 0.7                    # how squarely the rain meets it
	var fall := 0.74                     # how much of its weight pulls a drop down the glass
	var from := 0                        # its share of the drops
	var count := 0
	var grid := PackedInt32Array()       # which drop lies in each square, or -1
	var wide := 0
	var owed := 0.0
	var wiper := false
	var next := 0

var panes: Array[Pane] = []
var rate := 0.0                          # millimetres an hour
var dry := true
var _still := SubViewport.new()
var _moving := SubViewport.new()
var _stamp: MultiMesh
var _erase: MultiMesh
var _drops: MultiMesh
var _wear: ShaderMaterial
var _blades := Node2D.new()
var _swept: Array = []                   # sectors to clear this frame: polygons in the picture
var _stamped := 0
var _erased := 0
var _rng := RandomNumberGenerator.new()
# the larger drops
var _at := PackedVector2Array()
var _r := PackedFloat32Array()           # metres; 0 when unused
var _crit := PackedFloat32Array()        # how large it grows before it runs
var _v := PackedFloat32Array()
var _way := PackedFloat32Array()         # where it is in its wandering
var _left := PackedFloat32Array()        # metres to the next bead it leaves
var _hold := PackedFloat32Array()        # seconds it still clings
var _seed := PackedFloat32Array()
var _running := PackedInt32Array()       # numbers of the drops on the move
var _home := PackedInt32Array()          # the square each drop is noted in
var _soak := 0.0
var _turn := 0
## For the self-test: drops on the move, and how many have run off the glass.
var moved_off := 0


func setup(found: Array) -> void:
	_rng.seed = 320
	var x := 6.0
	var total := 0
	# the two windshields along the top, the four side panes below
	for row in 2:
		x = 6.0
		for p: Dictionary in found:
			var centre: Vector3 = p["centre"]
			var front := centre.z > 11.4 and absf(centre.x) < 0.65
			if front != (row == 0):
				continue
			var pane := Pane.new()
			var lo := Vector2(INF, INF)
			var hi := Vector2(-INF, -INF)
			for point: Vector3 in p["points"]:
				var q := Vector2((point - centre).dot(p["u"]), (point - centre).dot(p["v"]))
				lo = lo.min(q)
				hi = hi.max(q)
			pane.side = signf(centre.x)
			pane.wiper = front
			pane.low = lo
			pane.high = hi
			pane.scale = 1240.0 if front else 890.0
			pane.origin = Vector2(x, 6.0 if front else 856.0)
			x += (hi.x - lo.x) * pane.scale + 12.0
			pane.hull = p["shape"]
			pane.area = p["area"]
			pane.facing = maxf((p["out"] as Vector3).y * 0.95 + 0.1, 0.2)
			pane.fall = -(p["v"] as Vector3).y
			pane.from = total
			pane.count = 440 if front else 240
			total += pane.count
			pane.wide = int((hi.x - lo.x) / CELL) + 3
			pane.grid.resize(pane.wide * (int((hi.y - lo.y) / CELL) + 3))
			pane.grid.fill(-1)
			panes.append(pane)
			p["water"] = pane
	for list: Variant in [_r, _crit, _v, _way, _left, _hold, _seed]:
		pass
	_at.resize(total); _r.resize(total); _crit.resize(total); _v.resize(total); _way.resize(total)
	_left.resize(total); _hold.resize(total); _seed.resize(total); _home.resize(total)
	_home.fill(-1)
	for view: SubViewport in [_still, _moving]:
		view.size = SIZE
		view.disable_3d = true
		view.transparent_bg = true
		view.use_hdr_2d = true
		view.render_target_update_mode = SubViewport.UPDATE_DISABLED
		add_child(view)
	_still.render_target_clear_mode = SubViewport.CLEAR_MODE_ONCE
	var quad := QuadMesh.new()
	quad.size = Vector2(2.0, 2.0)
	var whole := ColorRect.new()
	whole.size = Vector2(SIZE)
	_wear = _material(WEAR)
	whole.material = _wear
	_still.add_child(whole)
	_erase = _many(quad, ERASERS, _still, _material(ERASE))
	_blades.material = CanvasItemMaterial.new()
	(_blades.material as CanvasItemMaterial).blend_mode = CanvasItemMaterial.BLEND_MODE_MUL
	_blades.draw.connect(func() -> void:
		for shape: PackedVector2Array in _swept:
			_blades.draw_colored_polygon(shape, Color(0, 0, 1, 1)))
	_still.add_child(_blades)
	_stamp = _many(quad, STAMPS, _still, _material(HILL))
	_drops = _many(quad, total, _moving, _material(HILL))
	_drops.visible_instance_count = total
	for i in total:
		_hide(i)


func _material(code: String) -> ShaderMaterial:
	var shader := Shader.new()
	shader.code = code
	var m := ShaderMaterial.new()
	m.shader = shader
	return m


func _many(quad: Mesh, count: int, view: SubViewport, material: Material) -> MultiMesh:
	var many := MultiMesh.new()
	many.transform_format = MultiMesh.TRANSFORM_2D
	many.use_custom_data = true
	many.mesh = quad
	many.instance_count = count
	many.visible_instance_count = 0
	var node := MultiMeshInstance2D.new()
	node.multimesh = many
	node.material = material
	view.add_child(node)
	return many


## What the panes' materials need to find their water.
func dress(material: ShaderMaterial, pane: Pane) -> void:
	material.set_shader_parameter("still", _still.get_texture())
	material.set_shader_parameter("moving", _moving.get_texture())
	material.set_shader_parameter("origin", pane.origin - pane.low * pane.scale)
	material.set_shader_parameter("per_metre", pane.scale)


func _pixel(pane: Pane, at: Vector2) -> Vector2:
	return pane.origin + (at - pane.low) * pane.scale


## Lays a bead of radius "r" metres on the glass for good (until it wears off or something takes it).
func _bead(pane: Pane, at: Vector2, r: float, strength := 0.8, film := 0.0) -> void:
	if _stamped >= STAMPS:
		return
	var size := r * REACH * pane.scale
	_stamp.set_instance_transform_2d(_stamped, Transform2D(Vector2(size, 0), Vector2(0, size * _rng.randf_range(0.95, 1.18)), _pixel(pane, at)))
	_stamp.set_instance_custom_data(_stamped, Color(_rng.randf(), strength, clampf(r * 220.0, 0.0, 0.7), film))
	_stamped += 1


func _wipe(pane: Pane, at: Vector2, r: float, tall: float) -> void:
	if _erased >= ERASERS:
		return
	var size := r * pane.scale
	_erase.set_instance_transform_2d(_erased, Transform2D(Vector2(size, 0), Vector2(0, size + tall * pane.scale), _pixel(pane, at)))
	_erased += 1


func _hide(i: int) -> void:
	_r[i] = 0.0
	_drops.set_instance_transform_2d(i, Transform2D(Vector2.ZERO, Vector2.ZERO, Vector2(-100, -100)))


func _draw_drop(pane: Pane, i: int) -> void:
	var r := _r[i]
	var fast := clampf(_v[i] / 0.35, 0.0, 1.0)
	var size := r * REACH * pane.scale
	var lean := sin(_way[i]) * 0.10 * fast
	_drops.set_instance_transform_2d(i, Transform2D(Vector2(size * (1.0 - 0.12 * fast), 0), Vector2(lean * size, size * (1.08 + 0.75 * fast)),
			_pixel(pane, _at[i])))
	_drops.set_instance_custom_data(i, Color(_seed[i], 0.98, clampf(r * 230.0, 0.1, 1.0), 0.0))


func _square(pane: Pane, at: Vector2) -> int:
	var x := clampi(int((at.x - pane.low.x) / CELL) + 1, 0, pane.wide - 1)
	return clampi((int((at.y - pane.low.y) / CELL) + 1) * pane.wide + x, 0, pane.grid.size() - 1)


func _note(pane: Pane, i: int) -> void:
	var s := _square(pane, _at[i])
	if _home[i] == s:
		return
	_forget(pane, i)
	if pane.grid[s] < 0:
		pane.grid[s] = i
		_home[i] = s


func _forget(pane: Pane, i: int) -> void:
	if _home[i] >= 0 and pane.grid[_home[i]] == i:
		pane.grid[_home[i]] = -1
	_home[i] = -1


## A new larger drop. When all are in use, the next one in turn is laid down as a bead to make room.
func _settle(pane: Pane, at: Vector2, r: float) -> int:
	var s := _square(pane, at)
	var there := pane.grid[s]
	if there >= 0 and _r[there] > 0.0 and _at[there].distance_to(at) < _r[there] + r:
		_grow(pane, there, r)              # it lands on one that is there already
		return there
	var i := -1
	for k in 6:
		var n := pane.from + pane.next
		pane.next = (pane.next + 1) % pane.count
		if _r[n] <= 0.0:
			i = n
			break
		if i < 0 and _v[n] <= 0.0:
			i = n
	if i < 0:
		return -1
	if _r[i] > 0.0:
		_forget(pane, i)
		_bead(pane, _at[i], _r[i], 0.95)
	_at[i] = at
	_r[i] = r
	_v[i] = 0.0
	_seed[i] = _rng.randf()
	_way[i] = _rng.randf() * TAU
	_crit[i] = _rng.randf_range(0.0028, 0.0050)
	_left[i] = 0.004
	_hold[i] = 0.0
	_note(pane, i)
	_draw_drop(pane, i)
	return i


## Two bodies of water become one: their volumes add up.
func _grow(pane: Pane, i: int, r: float) -> void:
	_r[i] = minf(pow(pow(_r[i], 3.0) + pow(r, 3.0), 1.0 / 3.0), 0.0068)
	if _r[i] > _crit[i] and _v[i] <= 0.0:
		_v[i] = 0.02
		_hold[i] = 0.0
		_running.append(i)
	_draw_drop(pane, i)


func _random_place(pane: Pane) -> Vector2:
	return Vector2(_rng.randf_range(pane.low.x, pane.high.x), _rng.randf_range(pane.low.y, pane.high.y))


## The blade of "pane" has gone from one angle to another: "sector" gives the outline it swept, in metres; "covers"
## says whether a point lies in it; "ends" are places along the edge where it leaves what it carried.
func sweep(pane: Pane, sector: PackedVector2Array, covers: Callable, ends: PackedVector2Array) -> void:
	var shape := PackedVector2Array()
	for p in sector:
		shape.append(_pixel(pane, p))
	if shape.size() >= 3:
		_swept.append(shape)
	var taken := 0.0
	for i in range(pane.from, pane.from + pane.count):
		if _r[i] > 0.0 and covers.call(_at[i]):
			taken += _r[i]
			_forget(pane, i)
			_v[i] = 0.0
			_hide(i)
	for p in ends:
		if _rng.randf() < clampf(0.10 + taken * 40.0 + rate * 0.02, 0.0, 0.7):
			_settle(pane, p + Vector2(_rng.randf_range(-0.004, 0.004), _rng.randf_range(-0.003, 0.003)), _rng.randf_range(0.0016, 0.0032))


## Wets the glass at once, as after minutes of rain.
func soak() -> void:
	_soak = 1.0


func clear() -> void:
	for pane in panes:
		for i in range(pane.from, pane.from + pane.count):
			_forget(pane, i)
			_v[i] = 0.0
			_hide(i)
	_running.clear()
	_still.render_target_clear_mode = SubViewport.CLEAR_MODE_ONCE


func step(delta: float, raining: float) -> void:
	rate = raining
	_stamped = 0
	_erased = 0
	_turn += 1
	var storm := smoothstep(6.0, 20.0, rate)
	for pane in panes:
		if rate > 0.0:
			# drops that arrive: the volume of the rain shared out over drops of about 2 cubic millimetres, larger in a storm
			var each := lerpf(2.2, 4.6, storm)
			pane.owed += rate / 3600.0 * 1.0e6 / each * pane.area * pane.facing * delta
			if _soak > 0.0:
				pane.owed += 150.0 * pane.area
			while pane.owed >= 1.0:
				pane.owed -= 1.0
				var at := _random_place(pane)
				var r := 0.00060 + 0.0017 * pow(_rng.randf(), 2.0) * lerpf(1.0, 1.35, storm)
				if _rng.randf() < 0.17:
					_settle(pane, at, r + 0.0007)
				else:
					_bead(pane, at, r, _rng.randf_range(0.55, 1.0))
			# what is there grows from the mist between the drops
			for k in 16:
				var i := pane.from + (_turn * 16 + k) % pane.count
				if _r[i] > 0.0 and _v[i] <= 0.0:
					_grow(pane, i, _r[i] * minf(0.27 + rate * 0.021, 0.62))
	_run(minf(delta, 0.05), storm)
	# beads wear away: slowly in the wet, a little faster once it is dry
	var life := lerpf(34.0, 13.0, storm) if rate > 0.0 else 22.0
	_wear.set_shader_parameter("keep", Vector2(exp(-delta / life), exp(-delta / (0.9 if rate > 0.0 else 2.2))))
	_soak = maxf(_soak - 0.06, 0.0)
	_stamp.visible_instance_count = _stamped
	_erase.visible_instance_count = _erased
	_blades.queue_redraw()
	_still.render_target_update_mode = SubViewport.UPDATE_ONCE
	_moving.render_target_update_mode = SubViewport.UPDATE_ONCE
	RenderingServer.frame_post_draw.connect(_drawn, CONNECT_ONE_SHOT)


func _drawn() -> void:
	_swept.clear()


func _pane_of(i: int) -> Pane:
	for pane in panes:
		if i < pane.from + pane.count:
			return pane
	return null


func _run(delta: float, storm: float) -> void:
	for n in range(_running.size() - 1, -1, -1):
		var i := _running[n]
		if _r[i] <= 0.0 or _v[i] <= 0.0:
			_running.remove_at(n)
			continue
		var pane := _pane_of(i)
		if _hold[i] > 0.0:
			_hold[i] -= delta
			continue
		var r := _r[i]
		# heavier drops run faster; every so often one catches on the glass and waits
		var want := pane.fall * (0.05 + 0.32 * clampf((r - 0.0022) / 0.0026, 0.0, 1.6)) * (1.0 + 1.1 * storm)
		_v[i] = maxf(lerpf(_v[i], want, 1.0 - exp(-delta * 7.0)), 0.005)
		if _rng.randf() < delta * 1.5 * (1.0 - storm * 0.7) and r < 0.0046:
			_hold[i] = _rng.randf_range(0.06, 0.55)
			_v[i] = 0.012
		_way[i] += delta * (3.0 + 9.0 * _v[i]) * (0.6 + _seed[i])
		var from := _at[i]
		var go := _v[i] * delta
		var to := from + Vector2(go * (sin(_way[i]) * 0.30 + sin(_way[i] * 2.7 + _seed[i] * 9.0) * 0.16), go)
		_at[i] = to
		# what lies in its way joins it
		for k in 3:
			var s := _square(pane, to + Vector2((k - 1) * r * 1.5, r * 0.9))
			var o := pane.grid[s]
			if o >= 0 and o != i and _r[o] > 0.0 and _at[o].distance_to(to) < (r + _r[o]) * 1.12:
				var took := _r[o]
				_forget(pane, o)
				_v[o] = 0.0
				_at[i].x = lerpf(_at[i].x, _at[o].x, 0.35 * took / (took + r))
				_hide(o)
				_r[i] = minf(pow(pow(r, 3.0) + pow(took, 3.0), 1.0 / 3.0), 0.0072)
				r = _r[i]
				_hold[i] = 0.0
		_wipe(pane, (from + to) * 0.5, r * 1.18, go)
		_left[i] -= go
		if _left[i] <= 0.0:
			_left[i] = _rng.randf_range(0.0022, 0.0095)
			var b := _rng.randf_range(0.0004, 0.00115) * (0.7 + r * 90.0)
			_bead(pane, to + Vector2(_rng.randf_range(-0.45, 0.45) * r, -r * 1.7), b, _rng.randf_range(0.6, 0.95), 0.5)
			r = pow(maxf(pow(r, 3.0) - pow(b, 3.0) * 1.6, 1.0e-12), 1.0 / 3.0)
			_r[i] = r
		if r < 0.0019:
			_v[i] = 0.0                        # it has spent itself, and stays
			_crit[i] = _rng.randf_range(0.0026, 0.0040)
			_note(pane, i)
			_draw_drop(pane, i)
			_running.remove_at(n)
			continue
		if to.y > pane.high.y or to.x < pane.low.x or to.x > pane.high.x:
			_forget(pane, i)
			_v[i] = 0.0
			_hide(i)
			_running.remove_at(n)
			moved_off += 1
			continue
		_note(pane, i)
		_draw_drop(pane, i)
