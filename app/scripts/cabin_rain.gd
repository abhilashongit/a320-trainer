extends MeshInstance3D
## The light that comes in through the wet windows. The water on a pane gathers and scatters it, so the surfaces
## it falls on inside carry the drops' shimmer: soft and pale under a rainy sky, warm and sharper under the
## apron floodlights after dark, with a touch of red while the beacon flashes. A blade's pass shows in it too.
##
## For every point of the cockpit in view, one line is followed back towards each light. Where it leaves through
## a pane, the water on that spot of glass (the same pictures the windows themselves use) shapes the light.
## It is drawn only while it rains, over the finished solid scene and beneath the water on the glass.

## A render layer of its own, so that the reflection probe does not take a picture of it.
const LAYER := 16
const PANES := 8
const SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, depth_test_disabled, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform sampler2D seen : hint_screen_texture, filter_nearest;
uniform sampler2D away : hint_depth_texture, filter_nearest;
uniform sampler2D drops : filter_linear_mipmap, repeat_enable;
uniform sampler2D streams : filter_linear_mipmap, repeat_enable;
uniform int count = 0;
uniform vec3 centre[8];
uniform vec3 across[8];
uniform vec3 down[8];
uniform vec3 outward[8];
uniform vec4 box[8];                    // the pane's edges in its own measure: left, top, right, bottom
uniform float wiper_side[8];            // 0 for a pane without a wiper
uniform vec2 swept_left[48];            // the pane on the positive side of the aircraft
uniform vec2 swept_right[48];
uniform vec2 pivot;
uniform float rest;
uniform float sweep;
uniform float inner;
uniform float outer;
uniform float rain = 0.0;
uniform float now = 0.0;
uniform float began = -1000.0;
uniform vec3 toward_one = vec3(0.0, 0.8, 0.6);
uniform vec3 light_one = vec3(0.0);
uniform vec3 toward_two = vec3(0.5, 0.25, 0.83);
uniform vec3 light_two = vec3(0.0);

void vertex() { POSITION = vec4(VERTEX.xy, 1.0, 1.0); }

float hash(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }

// what reaches "at" from the direction "to", shaped by the water on the pane it comes through
float through(vec3 at, vec3 normal, vec3 to) {
	float facing = dot(normal, to);
	if (facing <= 0.02) return 0.0;
	for (int i = 0; i < count; i++) {
		float leaving = dot(to, outward[i]);
		if (leaving <= 0.08) continue;
		float t = dot(centre[i] - at, outward[i]) / leaving;
		if (t <= 0.03 || t > 3.0) continue;
		vec3 off = at + to * t - centre[i];
		vec2 p = vec2(dot(off, across[i]), dot(off, down[i]));
		vec2 inside = min(p - box[i].xy, box[i].zw - p);
		if (inside.x <= 0.0 || inside.y <= 0.0) continue;
		float soft = 0.012 + 0.05 * t;
		float edge = smoothstep(0.0, soft, inside.x) * smoothstep(0.0, soft, inside.y);

		vec2 cleared = vec2(-1000.0, 0.0);
		float side = wiper_side[i];
		if (side != 0.0) {
			vec2 d = vec2(p.x * side, p.y) - pivot;
			float r = length(d);
			float turned = mod(atan(d.y, d.x) - rest + PI, TAU) - PI;
			if (r > inner && r < outer && turned > -0.02 && turned < sweep + 0.02) {
				int k = int(clamp(turned / sweep, 0.0, 1.0) * 47.0 + 0.5);
				cleared = side > 0.0 ? swept_left[k] : swept_right[k];
			}
		}
		float since = now - max(cleared.x, began);
		float landed = min(clamp(0.30 + rain * 0.07, 0.0, 0.90), since * (0.004 + rain * 0.011));
		float recovered = clamp(since * rain * 0.075, 0.0, 1.0);
		float storm = smoothstep(6.0, 20.0, rain);
		vec2 fresh = vec2(hash(vec2(cleared.y, 3.7)), hash(vec2(cleared.y, 9.1)));
		// the further the glass is from what it lights, the softer its pattern
		float blur = 1.7 + 1.3 * t;
		float beads = textureLod(drops, p / 0.20 + fresh, blur).b;
		vec2 s = vec2(p.x * (side == 0.0 ? 1.0 : side) + p.y * 0.62, p.y);
		float running = textureLod(streams, s / vec2(0.27, 0.54) + vec2(0.0, -now * mix(0.12, 0.52, storm)), blur - 0.4).b;
		float shape = (beads - 0.09) * 3.4 * landed
				+ (running - 0.08) * 2.3 * smoothstep(1.0, 12.0, rain) * recovered;
		// the pattern only modulates the light, never carves it up: on a dim surface a deep pattern read as ghosting
		return edge * pow(facing, 0.7) / (1.0 + 0.45 * t) * (0.72 + clamp(shape, -0.26, 0.26));
	}
	return 0.0;
}

void fragment() {
	float depth = textureLod(away, SCREEN_UV, 0.0).r;
	vec4 view = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	vec3 at = (INV_VIEW_MATRIX * vec4(view.xyz / view.w, 1.0)).xyz;
	vec3 normal = cross(dFdy(at), dFdx(at));
	// only the cockpit itself; what is seen through the windows is left alone
	if (any(greaterThan(abs(at - vec3(0.0, 1.7, 10.85)), vec3(1.45, 1.5, 1.65)))) discard;
	if (dot(normal, normal) < 1e-24) discard;
	normal = normalize(normal);
	if (dot(normal, CAMERA_POSITION_WORLD - at) < 0.0) normal = -normal;
	vec3 light = light_one * through(at, normal, toward_one);
	if (dot(light_two, light_two) > 0.0001) light += light_two * through(at, normal, toward_two);
	if (max(light.r, max(light.g, light.b)) < 0.004) discard;
	vec3 col = textureLod(seen, SCREEN_UV, 0.0).rgb;
	// screens and lamps give their own light, far stronger than this
	float own = smoothstep(0.22, 0.75, max(col.r, max(col.g, col.b)));
	// added on top of the finished picture, so it can lighten a surface but never blot it out
	ALBEDO = light * (vec3(0.0040) + 0.34 * min(col, vec3(0.085))) * (1.0 - own);
}
"""

var material := ShaderMaterial.new()
var _night := 0.0
var _sky := Vector3(0.7, 0.75, 0.8)
var _flash := 0.0
var _centres := PackedVector3Array()
var _slides := PackedFloat32Array()      # which panes slide, and on which side


## "panes" as the cockpit gives them; "geometry" holds the wiper's measures.
func setup(panes: Array, geometry: Dictionary, drops: Texture2D, streams: Texture2D) -> void:
	var shader := Shader.new()
	shader.code = SHADER
	material.shader = shader
	material.render_priority = -4          # before everything else that is seen through
	var centre := PackedVector3Array()
	var across := PackedVector3Array()
	var down := PackedVector3Array()
	var outward := PackedVector3Array()
	var box := PackedVector4Array()
	var side := PackedFloat32Array()
	for i in PANES:
		var p: Dictionary = panes[i] if i < panes.size() else {}
		var c: Vector3 = p.get("centre", Vector3.ZERO)
		var u: Vector3 = p.get("u", Vector3.RIGHT)
		var v: Vector3 = p.get("v", Vector3.DOWN)
		var low := Vector2(INF, INF)
		var high := Vector2(-INF, -INF)
		for point: Vector3 in p.get("points", PackedVector3Array()):
			var at := Vector2((point - c).dot(u), (point - c).dot(v))
			low = low.min(at)
			high = high.max(at)
		centre.append(c)
		_slides.append(float(p.get("slide", 0.0)))
		across.append(u)
		down.append(v)
		outward.append(p.get("out", Vector3.BACK))
		box.append(Vector4(low.x, low.y, high.x, high.y) if low.x < INF else Vector4())
		side.append(signf(c.x) if c.z > 11.4 and absf(c.x) < 0.65 else 0.0)
	for entry: Array in [["centre", centre], ["across", across], ["down", down], ["outward", outward], ["box", box],
			["wiper_side", side], ["count", mini(panes.size(), PANES)], ["drops", drops], ["streams", streams]]:
		material.set_shader_parameter(entry[0], entry[1])
	for key: String in geometry:
		material.set_shader_parameter(key, geometry[key])
	var quad := QuadMesh.new()
	quad.size = Vector2(2.0, 2.0)
	quad.material = material
	mesh = quad
	layers = LAYER
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	custom_aabb = AABB(Vector3(-1e4, -1e4, -1e4), Vector3(2e4, 2e4, 2e4))
	visible = false
	_centres = centre
	_shine()


## A sliding window has moved: the light through its wet glass moves with it.
func slide(side: float, offset: Vector3) -> void:
	var moved := _centres.duplicate()
	for i in moved.size():
		if _slides[i] == side:
			moved[i] += offset
	material.set_shader_parameter("centre", moved)


## The light outside: the sky's or the floodlights' colour, and how far night has come (0 to 1).
func light(sky: Color, night: float) -> void:
	_sky = Vector3(sky.r, sky.g, sky.b)
	_night = night
	_shine()


## The red beacon, 0 to 1 while it flashes.
func flash(value: float) -> void:
	if absf(value - _flash) > 0.01:
		_flash = value
		_shine()


func _shine() -> void:
	# by day the whole overcast sky lights the cabin, from above and ahead; after dark it is the floodlight masts
	var overhead := Vector3(0.0, 0.80, 0.60)
	var mast := Vector3(-0.32, 0.36, 0.88).normalized()
	material.set_shader_parameter("toward_one", overhead.lerp(mast, smoothstep(0.35, 0.75, _night)).normalized())
	var day := _sky * 0.40
	var dark := Vector3(1.0, 0.60, 0.28) * 1.15
	material.set_shader_parameter("light_one", day.lerp(dark, smoothstep(0.35, 0.75, _night)))
	var second := Vector3(1.0, 0.64, 0.34) * 0.75 * smoothstep(0.45, 0.9, _night)
	var red := Vector3(1.0, 0.07, 0.03) * 1.5 * _flash
	material.set_shader_parameter("toward_two", Vector3(0.56, 0.26, 0.79).normalized())
	material.set_shader_parameter("light_two", second + red)
