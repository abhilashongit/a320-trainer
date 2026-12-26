extends Node3D
## Rain and the windshield wipers.
##   - falling rain outside, round the nose;
##   - water on the six panes: drops that land, gather, run and merge (water.gd) and the fine mist between them.
##     Each has a curved face, and bends the light of the world outside as water does;
##   - the two wipers, worked by their overhead selectors. Where a blade has just passed, the glass is clear
##     until new rain lands on it;
##   - the light the wet windows throw into the cockpit (cabin_rain.gd).

const CabinRain := preload("res://scripts/cabin_rain.gd")
const Water := preload("res://scripts/water.gd")

# seconds for one stroke up and back, taken from the length of the repeating part of FlyByWire's recordings
const CYCLE_SLOW := 1.075
const CYCLE_FAST := 0.75
const SWEEP := 1.326                    # radians a blade travels from its resting place
const INNER := 0.13                     # metres from the pivot where the blade begins and ends
const OUTER := 0.575
# the pivot in the captain's pane: [towards the centre post, down the glass] from the middle of the pane. The first
# officer's is its mirror image. At rest the arm lies along the foot of the glass, pointing outboard.
const PIVOT := Vector2(0.427, 0.318)
const REST := -3.0575                   # radians, measured from "towards the centre post", turning downwards
const BINS := 48
const WIPERS := [
	{"circuit": 77, "side": 1.0, "buses": ["ELEC_DC_ESS_BUS_IS_POWERED", "ELEC_DC_1_BUS_IS_POWERED"]},
	{"circuit": 80, "side": -1.0, "buses": ["ELEC_DC_2_BUS_IS_POWERED", "ELEC_DC_1_BUS_IS_POWERED"]},
]
const DROPS := 2600

const WATER := """
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

uniform sampler2D behind : hint_screen_texture, filter_linear_mipmap;
// the water of all the panes (water.gd): how deep it is (r), and the wet tracks (g)
uniform sampler2D still : filter_linear, repeat_disable;
uniform sampler2D moving : filter_linear, repeat_disable;
uniform vec2 origin = vec2(0.0);        // where this pane's middle lies in it, in pixels
uniform float per_metre = 1000.0;
uniform samplerCube seen_here : filter_linear_mipmap;      // the world outside, as seen from the flight deck
uniform vec3 out_of = vec3(0.0, 0.0, 1.0);                 // the pane's own directions
uniform vec3 across = vec3(1.0, 0.0, 0.0);
uniform vec3 down = vec3(0.0, -1.0, 0.0);
uniform float rain = 0.0;               // millimetres an hour
uniform float now = 0.0;
uniform float began = -1000.0;          // when this rain set in
uniform float shine = 0.5;
uniform float night = 0.0;
uniform vec3 floods[6];                 // the ways to the apron's floodlight masts (airport: terminal.py, masts)
uniform vec3 sky_tint : source_color = vec3(0.7, 0.75, 0.8);
uniform float beacon = 0.0;
uniform float side = 1.0;
uniform bool wiper = false;
uniform vec2 pivot = vec2(0.427, 0.318);
uniform float rest = -3.0575;
uniform float sweep = 1.326;
uniform float inner = 0.13;
uniform float outer = 0.575;
uniform vec2 wiped[48];                 // for each part of the sweep: when the blade last passed, and on which stroke
uniform float blade = 0.0;              // radians from rest
uniform float turning = 0.0;            // 1 on its way up, -1 on its way back, 0 still
const float LEVEL = 0.30;

float hash(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
float noise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

// the field between its pixels, as a smooth curve: seen close up a drop must not show corners
vec2 curve(sampler2D from, vec2 px) {
	vec2 size = vec2(textureSize(from, 0));
	vec2 p = px - 0.5;
	vec2 f = fract(p);
	p -= f;
	vec2 g = 1.0 - f;
	vec2 w0 = g * g * g / 6.0;
	vec2 w1 = (4.0 - 6.0 * f * f + 3.0 * f * f * f) / 6.0;
	vec2 w3 = f * f * f / 6.0;
	vec2 w2 = 1.0 - w0 - w1 - w3;
	vec2 s0 = w0 + w1;
	vec2 s1 = w2 + w3;
	vec2 a = (p - 0.5 + w1 / s0) / size;
	vec2 b = (p + 1.5 + w3 / s1) / size;
	return mix(mix(textureLod(from, b, 0.0).rg, textureLod(from, vec2(a.x, b.y), 0.0).rg, s0.x),
			mix(textureLod(from, vec2(b.x, a.y), 0.0).rg, textureLod(from, a, 0.0).rg, s0.x), s0.y);
}
vec2 field(vec2 px) { return curve(still, px) + curve(moving, px); }

float swell(vec2 p) {                 // smooth to the second degree, so that what it bends has no corners
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
// streams that wander down the glass in a downpour, break, and close up again; how deep the water stands in them
float streams(vec2 p) {
	float deep = 0.0;
	for (int k = 0; k < 2; k++) {
		float apart = k == 0 ? 0.046 : 0.027;
		vec2 s = vec2(p.x + (k == 0 ? 0.13 : 0.31) * p.y * side, p.y);
		float u = s.x / apart + float(k) * 3.7;
		u += (swell(vec2(s.y * 9.0 - now * 0.35, floor(u) * 0.0 + s.x * 6.0)) - 0.5) * 1.5 + (swell(vec2(s.y * 34.0 - now * 1.9, s.x * 11.0)) - 0.5) * 0.42;
		float lane = floor(u);
		float body = swell(vec2(lane * 7.31 + 0.5, s.y * 6.5 - now * (1.5 + 1.6 * hash(vec2(lane, 5.0)))));
		float bulge = swell(vec2(lane * 3.1, s.y * 60.0 - now * 9.0));
		float x = (fract(u) - 0.5) / (0.10 + 0.17 * body + 0.05 * bulge);
		deep = max(deep, max(1.0 - x * x, 0.0) * smoothstep(0.47, 0.70, body) * (0.75 + 0.35 * bulge));
	}
	return deep;
}

// paints "colour" with "cover" over what is already on the glass
void lay(inout vec3 col, inout float alpha, vec3 colour, float cover) {
	float total = cover + alpha * (1.0 - cover);
	if (total > 0.0001) col = (colour * cover + col * alpha * (1.0 - cover)) / total;
	alpha = total;
}

void fragment() {
	if (rain <= 0.001) discard;
	vec2 p = UV;
	float pixel = max(length(dFdx(UV)), length(dFdy(UV)));
	float amount = clamp(rain / 6.0, 0.0, 1.0);
	float storm = smoothstep(6.0, 20.0, rain);

	// where this is in the wiper's sweep
	vec2 cleared = vec2(-1000.0, 0.0);
	float r = 0.0; float turned = 0.0; bool fan = false;
	if (wiper) {
		vec2 d = vec2(p.x * side, p.y) - pivot;
		r = length(d);
		turned = mod(atan(d.y, d.x) - rest + PI, TAU) - PI;
		fan = r > inner && r < outer && turned > -0.02 && turned < sweep + 0.02;
		if (fan) {
			float at = clamp(turned / sweep, 0.0, 1.0) * 47.0;
			int k = int(floor(at));
			cleared = vec2(mix(wiped[k].x, wiped[min(k + 1, 47)].x, fract(at)), wiped[int(at + 0.5)].y);
		}
	}
	float since = now - max(cleared.x, began);

	// ---- the shape of the water here
	vec2 px = origin + p * per_metre;
	const float e = 0.75;
	vec2 here = field(px);
	vec2 slope = vec2(field(px + vec2(e, 0.0)).r - field(px - vec2(e, 0.0)).r,
			field(px + vec2(0.0, e)).r - field(px - vec2(0.0, e)).r) / (2.0 * e) * per_metre;
	float deep = here.r;
	float track = clamp(here.g, 0.0, 1.0);

	float flow = storm * (fan ? clamp(since * 1.1 - 0.15, 0.0, 1.0) : 1.0) * clamp((now - began) * 0.35, 0.0, 1.0);
	if (flow > 0.01) {
		const float d = 0.0007;
		float w = streams(p) * flow;
		slope += vec2(streams(p + vec2(d, 0.0)) * flow - w, streams(p + vec2(0.0, d)) * flow - w) / d * 0.55;
		deep += w * 0.72;
	}

	// the roll of water the blade pushes ahead of it
	if (fan && turning != 0.0) {
		float ahead = (turned - blade) * turning * r - 0.006;
		float broken = noise(vec2(r * 46.0, cleared.y * 2.3 + now * 2.0)) * 0.7 + noise(vec2(r * 150.0, now * 7.0)) * 0.3;
		float wide = (0.0035 + 0.0085 * clamp(rain / 12.0, 0.0, 1.0)) * (0.35 + 1.1 * broken);
		if (ahead > -0.002 && ahead < wide) {
			float x = clamp(ahead / wide, 0.0, 1.0);
			float roll = sin(x * PI) * smoothstep(0.22, 0.55, broken) * (0.5 + 0.5 * amount);
			float turn_by = rest + blade;
			vec2 along = vec2(-sin(turn_by) * side, cos(turn_by)) * turning;
			slope += along * cos(x * PI) * PI / wide * 0.35 * roll;
			deep += roll * 0.9;
		}
	}
	vec3 at_world = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 rd = normalize(at_world - CAMERA_POSITION_WORLD);
	vec3 n0 = dot(rd, out_of) > 0.0 ? out_of : -out_of;
	vec3 lit = sky_tint * shine + vec3(1.0, 0.07, 0.03) * beacon * 0.35;
	vec3 col = vec3(0.0);
	float alpha = 0.0;

	// ---- between the drops: a breath of droplets too small to tell apart, and the wet tracks of drops gone by
	float mist = clamp(since * (0.05 + rain * 0.022), 0.0, 1.0) * (0.10 + 0.16 * amount + 0.16 * storm);
	mist *= 1.0 - 0.9 * track;
	// close to, the breath shows as a grain of tiny beads
	float grain = swell(p * 1500.0) * swell(p * 1070.0 + 4.0) * (1.0 - smoothstep(0.0003, 0.0010, pixel));
	float sheet = track * 0.8 + storm * clamp(since * 1.2, 0.0, 1.0) * (0.30 + 0.5 * noise(p * vec2(26.0, 7.0) - vec2(0.0, now * 0.9)));
	if (mist + sheet > 0.01) {
		vec2 q = p * vec2(44.0, 15.0) - vec2(0.0, now * (0.20 + 1.3 * storm));
		vec2 run = vec2(swell(q + vec2(0.25, 0.0)) - swell(q - vec2(0.25, 0.0)), swell(q + vec2(0.0, 0.25)) - swell(q - vec2(0.0, 0.25)));
		vec2 q2 = p * vec2(17.0, 6.0) - vec2(0.0, now * (0.10 + 0.7 * storm));
		run += 1.6 * vec2(swell(q2 + vec2(0.25, 0.0)) - swell(q2 - vec2(0.25, 0.0)), swell(q2 + vec2(0.0, 0.25)) - swell(q2 - vec2(0.0, 0.25)));
		vec3 view = textureLod(behind, SCREEN_UV + run * sheet * (0.004 + 0.009 * storm) + (grain - 0.25) * 0.0035 * mist * 3.0, 2.6 * mist).rgb;
		// each droplet passes a little of the whole sky to the eye
		view = mix(view, lit * 0.85, (0.14 + 0.25 * smoothstep(0.30, 0.75, grain)) * mist + 0.06 * storm * sheet);
		lay(col, alpha, view, clamp(mist * 2.2 + sheet * 1.6, 0.0, 0.96));
	}
	// the thin smear the rubber leaves behind it, in arcs round the pivot, gone in half a second
	if (fan && now - cleared.x < 0.9) {
		float arcs = smoothstep(0.48, 0.92, noise(vec2(r * 620.0, turned * 2.6 + cleared.y * 5.3)));
		float smear = exp(-(now - cleared.x) * 4.2) * (0.05 + 0.34 * arcs);
		vec3 dragged = textureLod(behind, SCREEN_UV, 1.6).rgb;
		lay(col, alpha, mix(dragged, lit * 0.6, 0.10 + 0.16 * arcs), smear);
	}

	// ---- the drops: light goes in through the flat glass and out through their curved face, and is bent on the way
	float soft = 0.025 + clamp(pixel * length(slope) * 0.6, 0.0, 0.22);
	float cover = smoothstep(LEVEL - soft, LEVEL + soft, deep);
	if (cover > 0.004) {
		vec2 s = slope * 0.0030;                       // the hills of the field as heights of water
		s *= 1.20 / (1.0 + 0.74 * length(s));          // it meets the glass at 50 to 60 degrees, no steeper
		vec3 n = normalize(n0 - (across * s.x + down * s.y));
		vec3 inside = refract(rd, -n0, 1.0 / 1.333);
		vec3 leaves = refract(inside, -n, 1.333);
		vec3 drop;
		if (dot(leaves, leaves) < 0.01) {              // too steep to get out: the rim mirrors the light round the drop
			vec3 back = reflect(inside, -n);
			drop = textureLod(seen_here, back.z * n0.z + back.x * n0.x > -0.2 ? back : reflect(back, n0), 4.0).rgb * 0.62 + lit * 0.05;
		} else {
			float square = clamp(dot(leaves, n), 0.0, 1.0);
			float lost = 0.02 + 0.98 * pow(1.0 - square, 5.0);
			// colours part a little where the bending is strong
			vec3 spread = (leaves - rd) * 0.007;
			// a whole landscape in a few pixels: as much of it as falls on one pixel is taken together
			float wide = max(length(dFdx(leaves)), length(dFdy(leaves)));
			float far = clamp(log2(max(wide, 0.0001) / 0.0031) + 0.4, 1.0, 5.5);
			drop = vec3(textureLod(seen_here, leaves - spread, far).r, textureLod(seen_here, leaves, far).g,
					textureLod(seen_here, leaves + spread, far).b) * (1.0 - lost);
		}
		// the foot of the drop shades the glass, and the beacon lights it from the side
		drop *= 1.0 - 0.25 * smoothstep(0.7, 1.4, length(s)) * smoothstep(-0.3, 0.8, normalize(s + 0.0001).y);
		drop += vec3(1.0, 0.06, 0.03) * beacon * 0.30 * smoothstep(0.3, 1.0, length(s));
		// the wet curve also throws back some of the light sky above
		drop += lit * 0.16 * smoothstep(0.25, 0.75, -s.y) * (1.0 - smoothstep(1.0, 1.5, length(s)));
		// after dark each drop is a tiny lens: one whose face throws a floodlight to the eye flashes with it
		if (night > 0.0 && dot(leaves, leaves) >= 0.01) {
			float spread_by = max(length(dFdx(leaves)), length(dFdy(leaves)));
			float tight = clamp(1.4 / (spread_by * spread_by + 0.0001), 60.0, 1400.0);
			float glint = 0.0;
			for (int i = 0; i < 6; i++) {
				glint += pow(max(dot(normalize(leaves), floods[i]), 0.0), tight);
			}
			drop += vec3(1.0, 0.90, 0.74) * min(glint, 1.0) * night * 5.0 * sqrt(tight / 1400.0);
		}
		lay(col, alpha, drop, cover);
	}
	if (alpha < 0.004) discard;
	ALBEDO = col;
	ALPHA = alpha;
}
"""

const FALLING := """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform float rain = 0.0;
uniform vec3 light : source_color = vec3(0.5);
uniform float now = 0.0;
uniform float beam = 0.0;               // the nose light: 1 taxi, 2 take-off
uniform float beacon = 0.0;
varying float strength;
varying vec3 caught;

float hash(float n) { return fract(sin(n * 91.7) * 43758.5453); }

void vertex() {
	float n = float(INSTANCE_ID);
	vec3 from = vec3(hash(n) * 22.0 - 11.0, 0.0, hash(n + 0.37) * 17.0 + 8.5);
	float speed = 6.5 + 2.5 * hash(n + 0.71);
	float fallen = mod(now * speed + hash(n + 0.13) * 11.0, 11.0);
	float wind = mix(0.10, 0.34, smoothstep(5.0, 20.0, rain)) * (0.85 + 0.3 * hash(n + 0.19));
	vec3 at = from + vec3(fallen * wind, 8.4 - fallen, -fallen * 0.05);
	// none inside the aircraft
	bool inside = abs(at.x) < 2.15 && at.y < 3.6 && at.z < 12.7;
	vec3 along = normalize(vec3(wind, -1.0, -0.05));
	vec3 side = normalize(cross(along, CAMERA_POSITION_WORLD - at));
	float long_by = 0.24 + 0.2 * hash(n + 0.53);
	float wide = 0.0034 + 0.0018 * hash(n + 0.91);
	vec3 world = at + side * VERTEX.x * wide + along * VERTEX.y * long_by;
	float share = clamp(rain / 12.0 + 0.2, 0.0, 1.0);
	if (inside || hash(n + 0.29) > share || rain <= 0.001) world = vec3(0.0, -100.0, 0.0);
	strength = (1.0 - abs(VERTEX.y) * 1.6) * smoothstep(0.7, 2.5, distance(world, CAMERA_POSITION_WORLD));
	// drops crossing the nose light or near the beacon shine
	vec3 from_gear = world - vec3(0.0, -2.0, 9.5);
	caught = vec3(1.0, 0.93, 0.82) * beam * smoothstep(0.80, 0.97, normalize(from_gear).z) * 2.4
			/ (1.0 + dot(from_gear, from_gear) * 0.02) + vec3(1.0, 0.08, 0.03) * beacon * 0.5;
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(world, 1.0);
}

void fragment() {
	ALBEDO = light + caught;
	ALPHA = mix(0.50, 0.66, smoothstep(5.0, 20.0, rain)) * strength * (1.0 - abs(UV.x - 0.5) * 2.0);
}
"""

## Whether a wiper's motor has current: "circuit" 77 is the captain's, 80 the first officer's.
static func powered(bridge: Node, circuit: int) -> bool:
	for w: Dictionary in WIPERS:
		if w["circuit"] == circuit:
			for bus: String in w["buses"]:
				if bridge.value(bus) > 0.5:
					return true
	return false


## Millimetres of rain an hour; 0 when it is dry.
var rate := 0.0
var _shown := 0.0
var _now := 0.0
var _began := -1000.0
var _bridge: Node
var _panes: Array[ShaderMaterial] = []
var _falling := MultiMeshInstance3D.new()
var _fall: ShaderMaterial
var _cabin := CabinRain.new()
var water := Water.new()
var _wipers: Array = []
var _dry_for := 1.0
var _sliding: Array = []      # [side, water] for the panes of the windows that slide


func setup(cockpit: Node3D, bridge: Node) -> void:
	_bridge = bridge
	var coat := Shader.new()
	coat.code = WATER
	var beads := picture("rain_beads.png")
	var running := picture("rain_flow.png")
	var front := {}
	var found: Array = cockpit.panes()
	add_child(water)
	water.setup(found)
	for p: Dictionary in found:
		var centre: Vector3 = p["centre"]
		var side := 0.0
		# the two windshields in front of the pilots; the other four panes have no wiper
		if centre.z > 11.4 and absf(centre.x) < 0.65:
			side = signf(centre.x)
		var material := ShaderMaterial.new()
		material.shader = coat
		material.render_priority = -2      # behind the glass and its reflections, as seen from inside
		material.set_shader_parameter("wiper", side != 0.0)
		material.set_shader_parameter("side", side if side != 0.0 else 1.0)
		material.set_shader_parameter("pivot", PIVOT)
		material.set_shader_parameter("rest", REST)
		material.set_shader_parameter("sweep", SWEEP)
		material.set_shader_parameter("inner", INNER)
		material.set_shader_parameter("outer", OUTER)
		var clear := PackedVector2Array()
		clear.resize(BINS)
		clear.fill(Vector2(-1000.0, 0.0))
		material.set_shader_parameter("wiped", clear)
		water.dress(material, p["water"])
		material.set_shader_parameter("out_of", p["out"])
		material.set_shader_parameter("across", p["u"])
		material.set_shader_parameter("down", p["v"])
		var water_on := _add_water(p, material)
		if float(p.get("slide", 0.0)) != 0.0:
			_sliding.append([float(p["slide"]), water_on])
		_panes.append(material)
		if side != 0.0:
			front[side] = {"pane": p, "material": material, "wiped": clear, "water": p["water"]}
	var black := StandardMaterial3D.new()
	black.albedo_color = Color(0.025, 0.025, 0.028)
	black.roughness = 0.42
	black.metallic = 0.5
	var rubber := StandardMaterial3D.new()
	rubber.albedo_color = Color(0.012, 0.012, 0.012)
	rubber.roughness = 0.8
	for w: Dictionary in WIPERS:
		if not front.has(w["side"]):
			continue
		var arm := _arm(black, rubber)
		add_child(arm)
		var entry := w.duplicate()
		entry.merge({"arm": arm, "phase": 0.0, "angle": 0.0, "cycle": CYCLE_SLOW, "on": false, "stroke": 0})
		entry.merge(front[w["side"]])
		_wipers.append(entry)
		_place(entry)
	_build_falling()
	_cabin.setup(cockpit.panes(), {"pivot": PIVOT, "rest": REST, "sweep": SWEEP, "inner": INNER, "outer": OUTER},
			beads, running)
	var clear := PackedVector2Array()
	clear.resize(BINS)
	clear.fill(Vector2(-1000.0, 0.0))
	_cabin.material.set_shader_parameter("swept_left", clear)
	_cabin.material.set_shader_parameter("swept_right", clear)
	add_child(_cabin)


## One of the drawn pictures of water, with the smaller copies the shaders use further off.
static func picture(file: String) -> ImageTexture:
	var image := Image.new()
	if image.load_png_from_buffer(FileAccess.get_file_as_bytes("res://data/" + file)) != OK:
		push_error("rain picture missing: " + file)
		image = Image.create_empty(4, 4, false, Image.FORMAT_RGBA8)
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


## The water lies on the model's own glass, a few millimetres further out, with each point's place in the pane.
func _add_water(p: Dictionary, material: ShaderMaterial) -> MeshInstance3D:
	var points := PackedVector3Array()
	var places := PackedVector2Array()
	var centre: Vector3 = p["centre"]
	for point: Vector3 in p["points"]:
		points.append(point + (p["out"] as Vector3) * 0.004)
		places.append(Vector2((point - centre).dot(p["u"]), (point - centre).dot(p["v"])))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_TEX_UV] = places
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, material)
	var pane := MeshInstance3D.new()
	pane.mesh = mesh
	pane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pane.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	pane.visible = false
	pane.add_to_group("rain_water")
	add_child(pane)
	return pane


## The world outside, as a picture all round: what the drops show, bent and upside down (airport.gd takes it).
func surroundings(cube: Cubemap) -> void:
	for pane in _panes:
		pane.set_shader_parameter("seen_here", cube)


## A sliding window has moved by "offset" from where it sits when shut: its water goes with it.
func slide(side: float, offset: Vector3) -> void:
	for entry: Array in _sliding:
		if entry[0] == side:
			(entry[1] as Node3D).position = offset
	_cabin.slide(side, offset)


## A wiper in its own frame: the arm runs along x from the pivot, z stands off the glass.
func _arm(black: Material, rubber: Material) -> Node3D:
	var arm := Node3D.new()
	var part := func(size: Vector3, at: Vector3, material: Material) -> void:
		var mesh := BoxMesh.new()
		mesh.size = size
		mesh.material = material
		var piece := MeshInstance3D.new()
		piece.mesh = mesh
		piece.position = at
		piece.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		arm.add_child(piece)
	var hub := CylinderMesh.new()
	hub.top_radius = 0.016
	hub.bottom_radius = 0.02
	hub.height = 0.022
	hub.material = black
	var boss := MeshInstance3D.new()
	boss.mesh = hub
	boss.rotation.x = PI / 2.0
	boss.position.z = 0.014
	boss.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	arm.add_child(boss)
	part.call(Vector3(0.36, 0.013, 0.006), Vector3(0.18, 0.0, 0.022), black)           # the arm
	part.call(Vector3(0.31, 0.005, 0.004), Vector3(0.165, -0.022, 0.017), black)       # its guide rod
	part.call(Vector3(0.03, 0.034, 0.006), Vector3(0.335, -0.008, 0.020), black)       # the joint at the blade
	part.call(Vector3(OUTER - INNER, 0.010, 0.007), Vector3((OUTER + INNER) / 2.0, 0.0, 0.0135), black)  # carrier
	part.call(Vector3(OUTER - INNER, 0.0045, 0.008), Vector3((OUTER + INNER) / 2.0, 0.0, 0.0062), rubber)
	for x: float in [INNER + 0.08, (INNER + OUTER) / 2.0, OUTER - 0.08]:
		part.call(Vector3(0.012, 0.018, 0.008), Vector3(x, 0.0, 0.0165), black)        # the blade's clips
	return arm


func _place(w: Dictionary) -> void:
	var p: Dictionary = w["pane"]
	var u: Vector3 = p["u"]
	var v: Vector3 = p["v"]
	var out: Vector3 = p["out"]
	var side: float = w["side"]
	var angle: float = w["angle"]
	# at rest the blade drops a little further, below the edge of the glass and out of sight
	var parked := 1.0 - smoothstep(0.0, 0.14, angle)
	var pivot := PIVOT + Vector2(0.0, 0.034 * parked)
	var along := REST + angle
	var x := (u * (side * cos(along)) + v * sin(along)).normalized()
	var at: Vector3 = (p["centre"] as Vector3) + u * (side * pivot.x) + v * pivot.y + out * 0.002
	(w["arm"] as Node3D).global_transform = Transform3D(Basis(x, out.cross(x).normalized(), out), at)


func _build_falling() -> void:
	var shader := Shader.new()
	shader.code = FALLING
	_fall = ShaderMaterial.new()
	_fall.shader = shader
	_fall.render_priority = -3
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	quad.material = _fall
	var many := MultiMesh.new()
	many.transform_format = MultiMesh.TRANSFORM_3D
	many.mesh = quad
	many.instance_count = DROPS
	for i in DROPS:
		many.set_instance_transform(i, Transform3D.IDENTITY)
	_falling.multimesh = many
	_falling.custom_aabb = AABB(Vector3(-12.0, -4.0, 8.0), Vector3(24.0, 12.0, 19.0))
	_falling.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_falling.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_falling.visible = false
	add_child(_falling)


## The aircraft's own lights in the rain: "beam" from the nose gear, "beacon" while it flashes.
func catch(beam: float, flash: float) -> void:
	_fall.set_shader_parameter("beam", beam)
	_fall.set_shader_parameter("beacon", flash)
	_cabin.flash(flash)
	for pane in _panes:
		pane.set_shader_parameter("beacon", flash)


## The lamp heads of the floodlight masts, seen from between the pilots' eyes.
func _floods() -> PackedVector3Array:
	var ways := PackedVector3Array()
	for mast: Vector2 in [Vector2(110.4, 9.3), Vector2(64.8, 8.4), Vector2(18.8, 7.6), Vector2(-25.1, 6.9),
			Vector2(-69.2, 6.5), Vector2(-106.3, 23.7)]:
		ways.append((Vector3(mast.x, 17.65, mast.y + 12.3) - Vector3(0.0, 2.2, 10.8)).normalized())
	return ways


## What the water catches of the light outside: "colour" of the sky or the floodlights, "strength" 0 to 1.
func light(colour: Color, strength: float, night := 0.0) -> void:
	for pane in _panes:
		pane.set_shader_parameter("sky_tint", colour)
		pane.set_shader_parameter("shine", strength)
		pane.set_shader_parameter("night", clampf((night - 0.2) / 0.6, 0.0, 1.0))
		pane.set_shader_parameter("floods", _floods())
	_fall.set_shader_parameter("light", colour * clampf(strength * 1.1, 0.1, 1.0))
	_cabin.light(colour, night)


## For the self-test: how far round each blade is, 0 at rest to 1 at the end of its stroke.
func blades() -> Array:
	return _wipers.map(func(w: Dictionary) -> float: return float(w["angle"]) / SWEEP)


func _process(delta: float) -> void:
	if _bridge == null:
		return
	# a slow frame must not let the blade jump past water it should have taken with it
	var step := minf(delta, 0.1)
	_now += step
	# the rain sets in and dies away over a few seconds; water stays on the glass a little longer
	# rain that was there when the trainer opened has already wetted the glass
	if rate > 0.0 and _shown <= 0.001:
		_began = _now if _now > 3.0 else -1000.0
		if _now <= 3.0:
			water.soak()
	_shown = move_toward(_shown, rate, step * (6.0 if rate > _shown else 1.5))
	for w: Dictionary in _wipers:
		_move(w, step)
	var wet := _shown > 0.001
	if wet:
		_dry_for = 0.0
		water.step(step, _shown)
	elif _dry_for < 1.0:
		# the last of it is gone: start clean next time
		_dry_for += 1.0
		water.clear()
	for pane: Node in get_tree().get_nodes_in_group("rain_water"):
		(pane as Node3D).visible = wet
	_falling.visible = rate > 0.001
	_cabin.visible = wet
	if wet:
		_cabin.material.set_shader_parameter("rain", _shown)
		_cabin.material.set_shader_parameter("now", _now)
		_cabin.material.set_shader_parameter("began", _began)
	_fall.set_shader_parameter("rain", rate)
	_fall.set_shader_parameter("now", _now)
	for pane in _panes:
		pane.set_shader_parameter("rain", _shown)
		pane.set_shader_parameter("now", _now)
		pane.set_shader_parameter("began", _began)
	# the rain recordings follow what the simulator would report
	if _bridge.connected:
		var state := 4.0 if rate > 0.0 else 1.0
		if absf(_bridge.value("AMBIENT PRECIP RATE") - rate) > 0.01:
			_bridge.set_value("AMBIENT PRECIP RATE", rate)
		if absf(_bridge.value("AMBIENT PRECIP STATE") - state) > 0.1:
			_bridge.set_value("AMBIENT PRECIP STATE", state)


func _move(w: Dictionary, delta: float) -> void:
	var circuit: int = w["circuit"]
	var fed := powered(_bridge, circuit)
	var on: bool = fed and _bridge.value("CIRCUIT ON:%d" % circuit) > 0.5
	var phase: float = w["phase"]
	if on:
		w["cycle"] = CYCLE_FAST if _bridge.value("CIRCUIT POWER SETTING:%d" % circuit) > 87.0 else CYCLE_SLOW
	elif phase == 0.0 or not fed:
		(w["material"] as ShaderMaterial).set_shader_parameter("turning", 0.0)
		return          # parked; a blade that loses its power stops where it is
	var next := phase + delta / float(w["cycle"])
	if not on and next >= 1.0:
		next = 0.0      # switched off: it finishes its stroke and parks
		phase -= 1.0
	var before: float = w["angle"]
	var angle := SWEEP * (0.5 - 0.5 * cos(TAU * next))
	# note the time for every part of the sweep the blade has just crossed, the turning points included
	var low := minf(before, angle)
	var high := maxf(before, angle)
	if floorf(phase * 2.0) != floorf(next * 2.0):
		w["stroke"] = (int(w["stroke"]) + 1) % 997
		if sin(TAU * phase) > 0.0:
			high = SWEEP
		else:
			low = 0.0
	var clear: PackedVector2Array = w["wiped"]
	for k in range(int(floor(low / SWEEP * (BINS - 1))), int(ceil(high / SWEEP * (BINS - 1))) + 1):
		clear[clampi(k, 0, BINS - 1)] = Vector2(_now, float(w["stroke"]))
	w["wiped"] = clear
	_carry(w, low, high, angle >= before)
	var material := w["material"] as ShaderMaterial
	material.set_shader_parameter("wiped", clear)
	material.set_shader_parameter("blade", angle)
	material.set_shader_parameter("turning", signf(angle - before))
	_cabin.material.set_shader_parameter("swept_left" if float(w["side"]) > 0.0 else "swept_right", clear)
	w["phase"] = fposmod(next, 1.0)
	w["angle"] = angle
	_place(w)


## The blade takes the water between two angles with it, and leaves some along the outside of its sweep.
func _carry(w: Dictionary, low: float, high: float, up: bool) -> void:
	var side: float = w["side"]
	if _shown <= 0.001 or high - low < 0.0005:
		return
	var place := func(r: float, a: float) -> Vector2:
		var p := PIVOT + Vector2(cos(REST + a), sin(REST + a)) * r
		return Vector2(p.x * side, p.y)
	var from := low - 0.012
	var to := high + 0.012
	var shape := PackedVector2Array()
	var parts := maxi(int(ceil((to - from) / 0.06)), 1)
	for k in parts + 1:
		shape.append(place.call(OUTER, lerpf(from, to, float(k) / parts)))
	for k in range(parts, -1, -1):
		shape.append(place.call(INNER, lerpf(from, to, float(k) / parts)))
	var covers := func(p: Vector2) -> bool:
		var d := Vector2(p.x * side, p.y) - PIVOT
		var r := d.length()
		if r < INNER or r > OUTER:
			return false
		var a := fposmod(d.angle() - REST + PI, TAU) - PI
		return a > from and a < to
	var ends := PackedVector2Array()
	ends.append(place.call(OUTER + 0.004, lerpf(low, high, 0.5)))
	if high >= SWEEP - 0.002 and up:
		for k in 6:
			ends.append(place.call(lerpf(INNER, OUTER, (k + randf()) / 6.0), SWEEP + 0.02))
	water.sweep(w["water"], shape, covers, ends)
