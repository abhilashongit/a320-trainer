extends Node3D
## Rain and the windshield wipers.
##   - falling rain outside, round the nose;
##   - water on the six panes: beads that land, larger drops that run down and leave trails, and the film that
##     dulls the glass. Gravity runs down every pane, and each drop bends the view behind it like a small lens;
##   - the two wipers, worked by their overhead selectors. Where a blade has just passed, the glass is clear
##     until new rain lands on it;
##   - the light the wet windows throw into the cockpit (cabin_rain.gd).

const CabinRain := preload("res://scripts/cabin_rain.gd")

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
// water drawn beforehand (tools/raintex.py): where in its drop (r, g), how deep (b), the drop's own number (a)
uniform sampler2D drops : filter_linear_mipmap, repeat_enable;      // beads, 0.20 m square
uniform sampler2D streams : filter_linear_mipmap, repeat_enable;    // running water, 0.25 m across, 0.50 m down
uniform float rain = 0.0;               // millimetres an hour
uniform float now = 0.0;
uniform float began = -1000.0;          // when this rain set in
uniform float shine = 0.5;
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

float hash(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
float noise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

// paints "colour" with "cover" over what is already on the glass
void lay(inout vec3 col, inout float alpha, vec3 colour, float cover) {
	float total = cover + alpha * (1.0 - cover);
	if (total > 0.0001) col = (colour * cover + col * alpha * (1.0 - cover)) / total;
	alpha = total;
}

// how far to look, across the picture, for what a drop shows: "bent" is a step in metres across the glass
vec2 aside(vec2 bent, vec2 dx, vec2 dy, vec2 size) {
	float area = dx.x * dy.y - dx.y * dy.x;
	if (abs(area) < 1e-14) return vec2(0.0);
	vec2 step_by = vec2(dy.y * bent.x - dy.x * bent.y, -dx.y * bent.x + dx.x * bent.y) / area / size;
	return clamp(step_by, vec2(-0.09), vec2(0.09));
}

void fragment() {
	if (rain <= 0.001) discard;
	vec2 p = UV;
	vec2 dx = dFdx(UV); vec2 dy = dFdy(UV);
	float pixel = max(length(dx), length(dy));
	float amount = clamp(rain / 6.0, 0.0, 1.0);
	float storm = smoothstep(6.0, 20.0, rain);

	// where this is in the wiper's sweep
	vec2 cleared = vec2(-1000.0, 0.0);
	float r = 0.0; float turned = 0.0; float edge = 0.0; bool fan = false;
	if (wiper) {
		vec2 d = vec2(p.x * side, p.y) - pivot;
		r = length(d);
		turned = mod(atan(d.y, d.x) - rest + PI, TAU) - PI;
		bool across = r > inner && r < outer;
		bool round_it = turned > -0.02 && turned < sweep + 0.02;
		fan = across && round_it;
		if (fan) {
			float at = clamp(turned / sweep, 0.0, 1.0) * 47.0;
			int k = int(floor(at));
			cleared = vec2(mix(wiped[k].x, wiped[min(k + 1, 47)].x, fract(at)), wiped[int(at + 0.5)].y);
		}
		// how near this is to the outside of the fan, where the blade leaves what it has pushed aside
		float past = 1.0;
		if (round_it && r >= outer) past = (r - outer) / 0.016;
		if (across && turned >= sweep + 0.04) past = (turned - sweep - 0.04) * r / 0.016;
		if (across && turned <= -0.02) past = (-0.02 - turned) * r / 0.012;
		float used = max(wiped[0].x, max(wiped[24].x, wiped[47].x));
		edge = clamp(1.0 - past, 0.0, 1.0) * clamp(1.0 - (now - used) / 45.0, 0.0, 1.0);
	}
	float since = now - max(cleared.x, began);
	float arrival = 0.004 + rain * 0.011;              // share of the drops that land in a second
	float gathered = smoothstep(-0.06, -0.2, p.y);     // water banks up along the top of the glass
	float most = clamp(0.30 + rain * 0.07, 0.0, 0.90) + (fan ? 0.0 : 0.10 + 0.22 * gathered);
	float landed = min(most, since * arrival + (fan ? 0.035 * amount * step(0.12, since) : 0.0));
	// each pass of the blade leaves the glass ready for a different lot of drops
	vec2 fresh = vec2(hash(vec2(cleared.y, 3.7)), hash(vec2(cleared.y, 9.1)));
	// where no blade goes, drops slowly come and go
	float churn = cleared.x < -999.0 ? now * 0.006 * (1.0 + rain * 0.12) : 0.0;
	float recovered = clamp(since * rain * 0.075, 0.0, 1.0);
	float lod = clamp(log2(max(pixel, 1e-6) * 5120.0) - 0.6, 0.0, 2.2);

	vec3 lit = sky_tint * shine + vec3(1.0, 0.07, 0.03) * beacon * 0.35;
	vec3 col = vec3(0.0);
	float alpha = 0.0;

	// the film of water and mist, thickening after each pass of the blade
	float film = clamp(since * (0.08 + rain * 0.04), 0.0, 1.0) * (0.10 + 0.22 * amount + 0.10 * storm)
			* (0.55 + 0.9 * noise(p * vec2(23.0, 9.0) + vec2(p.y * side * 9.0, -now * (0.12 + 1.6 * storm))));
	if (film > 0.01) {
		vec2 wobble = vec2(noise(p * 90.0 + vec2(0.0, -now * (1.0 + 4.0 * storm))), noise(p * 90.0 + 7.0)) - 0.5;
		vec3 blurred = textureLod(behind, SCREEN_UV + wobble * (0.004 + 0.008 * storm) * film, 1.0 + (2.6 - 1.3 * storm) * film).rgb;
		blurred = mix(blurred, lit * 1.2, 0.05 * film + (0.04 + 0.10 * shine) * storm * recovered);
		blurred += lit * (0.22 + 0.30 * shine) * storm * recovered;
		lay(col, alpha, blurred, clamp(film * 1.5, 0.0, 0.9));
	}

	// the thin smear the rubber leaves behind it, in arcs round the pivot, gone in half a second
	if (fan && now - cleared.x < 0.8) {
		float arcs = smoothstep(0.52, 0.92, noise(vec2(r * 640.0, turned * 2.6 + cleared.y * 5.3)));
		float smear = exp(-(now - cleared.x) * 4.5) * (0.04 + 0.26 * arcs);
		vec3 dragged = textureLod(behind, SCREEN_UV, 1.8).rgb;
		lay(col, alpha, mix(dragged, lit * 0.6, 0.12 + 0.2 * arcs), smear);
	}

	// ---- beads standing on the glass: two sizes of the same picture
	vec4 found = vec4(0.5, 0.5, 0.0, 0.0);
	float strength = 0.0;
	vec4 a = textureLod(drops, p / 0.20 + fresh, lod);
	if (a.b > 0.004 && fract(a.a * 0.98 + 0.01 + churn) < landed * (1.0 - 0.82 * storm)) { found = a; strength = 1.0; }
	bool fat = storm > 0.5;
	vec4 b = textureLod(drops, p / (fat ? 0.37 : 0.128) + vec2(0.37, 0.71) + fresh.yx * 1.7,
			fat ? max(lod - 0.9, 0.0) : lod + 0.65);
	float second = fat ? landed * (0.30 + 0.45 * gathered) : landed * 0.8;
	if (b.b > found.b * (fat ? 0.5 : 1.0) && fract(b.a * 0.97 + 0.43 + churn * 1.3) < second) { found = b; strength = fat ? 1.0 : 0.95; }
	vec2 q = found.rg * 2.0 - 1.0;
	float depth = found.b * step(0.001, strength);

	// ---- water on the move: fine slanting threads in steady rain, sheets of it in a storm
	vec2 s = vec2(p.x * side + p.y * 0.62, p.y);
	float faint = smoothstep(1.0, 5.0, rain);
	float runs = (fan ? recovered : 1.0) * clamp((now - began) * 0.35, 0.0, 1.0);
	float soon = (fan ? clamp(since * rain * 0.45, 0.0, 1.0) : 1.0) * clamp((now - began) * 0.35, 0.0, 1.0);
	vec4 thin_one = textureLod(streams, s / vec2(0.19, 0.38) + vec2(0.43, -now * mix(0.17, 0.74, storm)), lod);
	float thin_share = mix(0.14 * faint * soon, 0.15 * runs, storm);
	if (thin_one.b > 0.004 && thin_one.a < thin_share) {
		float how = mix(0.45, 0.95, storm);
		if (thin_one.b * how > depth * strength) {
			q = (thin_one.rg * 2.0 - 1.0) * vec2(side, 1.0); depth = thin_one.b; strength = how;
		}
	}
	if (storm > 0.01) {
		vec2 sway = vec2(noise(p * 17.0 + vec2(0.0, -now * 2.6)) - 0.5, 0.0) * 0.022;
		vec4 big = textureLod(streams, (s + sway) / vec2(0.27, 0.54) + vec2(0.0, -now * 0.52), lod);
		if (big.b > 0.004 && big.a < 0.48 * storm * runs && big.b > depth * strength) {
			q = (big.rg * 2.0 - 1.0) * vec2(side, 1.0); depth = big.b; strength = 1.0;
		}
	}

	if (storm > 0.01) {
		vec4 long_one = textureLod(drops, s / vec2(0.36, 0.86) + vec2(0.61, -now * 0.27 * (0.8 + 0.4 * noise(vec2(s.x * 11.0, 0.5)))),
				max(lod - 0.5, 0.0));
		if (long_one.b > 0.004 && long_one.a < 0.34 * storm * runs && long_one.b >= depth * strength * 0.8) {
			q = (long_one.rg * 2.0 - 1.0) * vec2(side, 1.0); depth = long_one.b; strength = 1.0;
		}
	}

	// rivulets: wandering streams that break, join and race down the glass in heavy rain
	if (storm > 0.01 && runs > 0.01) {
		float u = s.x / 0.024 + (noise(vec2(s.y * 17.0 - now * 3.4, s.x * 12.0)) - 0.5) * 1.15
				+ (noise(vec2(s.y * 58.0 - now * 10.0, s.x * 37.0)) - 0.5) * 0.34;
		float lane = floor(u);
		float along = noise(vec2(lane * 7.31 + 0.5, s.y * 8.0 - now * (2.6 + 2.2 * hash(vec2(lane, 5.0)))));
		float across = fract(u) - 0.5 - (hash(vec2(lane, 2.0)) - 0.5) * 0.35;
		float wide = 0.055 + 0.19 * along * along + 0.05 * noise(vec2(s.y * 120.0 - now * 21.0, lane));
		float here = 1.0 - abs(across) / wide;
		float flowing = smoothstep(0.42, 0.62, along) * storm * runs;
		if (here > 0.0 && here * flowing > depth * strength * 0.75) {
			q = vec2(across / wide * side, 0.45 * sin(s.y * 210.0 - now * 26.0 + lane));
			depth = here; strength = flowing;
		}
	}

	// ---- the water the blade gathers ahead of it, and what it leaves round the edges of the fan
	if (fan && turning != 0.0) {
		float ahead = (turned - blade) * turning * r;
		float broken = noise(vec2(r * 48.0, cleared.y * 2.3 + now * 3.0));
		float wide = (0.006 + 0.013 * clamp(rain / 12.0, 0.0, 1.0)) * (0.75 + 0.5 * broken);
		ahead -= 0.008;                                // the blade itself is this wide
		if (ahead > 0.0 && ahead < wide) {
			float turn_by = rest + blade;
			q = vec2(-sin(turn_by) * side, cos(turn_by)) * (ahead / wide * 1.2 - 0.6);
			depth = 0.2 + 0.6 * sin(ahead / wide * PI);
			strength = clamp(0.25 + rain * 0.04, 0.0, 0.75) * (0.35 + 0.65 * smoothstep(0.25, 0.7, noise(vec2(r * 135.0, now * 5.0))));
		}
	}
	if (edge > 0.0) {
		float lumps = noise(p * 190.0 + vec2(3.0, -now * 0.4 * amount));
		float ridge = edge * smoothstep(0.28, 0.75, lumps) * clamp(0.4 + rain * 0.08, 0.0, 1.0);
		if (ridge > depth * strength) {
			q = vec2(noise(p * 330.0) - 0.5, noise(p * 330.0 + 5.0) - 0.5) * 2.4;
			depth = ridge; strength = 0.95;
		}
	}

	// in a downpour the whole view pales towards the sky, most towards the top of the glass
	if (storm > 0.01) {
		lay(col, alpha, lit * 1.35, storm * recovered * (0.09 + 0.10 * smoothstep(0.2, -0.2, p.y)));
	}

	float cover = smoothstep(0.0, 0.16, depth) * strength;
	if (cover > 0.003) {
		// the picture in a drop is small and upside down
		vec3 inside = textureLod(behind, SCREEN_UV + aside(-q * (0.011 + 0.013 * storm), dx, dy, VIEWPORT_SIZE),
				0.5 + 0.8 * storm).rgb;
		// a dark edge, heaviest underneath, where the water turns the light away
		float rim = 1.0 - smoothstep(0.05, 0.55 + 0.08 * storm, depth);
		inside *= mix(1.12 + 0.30 * storm, 0.40 + 0.08 * storm,
				rim * mix(0.40 + 0.60 * smoothstep(-0.5, 0.7, q.y), 0.55 + 0.45 * smoothstep(-0.5, 0.7, q.y), storm));
		// the bright point of the sky or the floodlights in it, and the light gathered at its foot
		float glint = smoothstep(0.48, 0.0, length(q - vec2(-0.24, -0.44)));
		float under = smoothstep(0.60, 0.0, length(q - vec2(0.12, 0.50)));
		inside += lit * (glint * (0.62 + 0.5 * storm) + under * (0.20 + 0.12 * storm));
		inside += lit * storm * (0.30 * (1.0 - rim) + 0.10);
		lay(col, alpha, inside, cover);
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
	vec3 at = from + vec3(fallen * wind, 7.4 - fallen, -fallen * 0.05);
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
var _wipers: Array = []
var _sliding: Array = []      # [side, water] for the panes of the windows that slide


func setup(cockpit: Node3D, bridge: Node) -> void:
	_bridge = bridge
	var water := Shader.new()
	water.code = WATER
	var beads := picture("rain_beads.png")
	var running := picture("rain_flow.png")
	var front := {}
	for p: Dictionary in cockpit.panes():
		var centre: Vector3 = p["centre"]
		var side := 0.0
		# the two windshields in front of the pilots; the other four panes have no wiper
		if centre.z > 11.4 and absf(centre.x) < 0.65:
			side = signf(centre.x)
		var material := ShaderMaterial.new()
		material.shader = water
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
		material.set_shader_parameter("drops", beads)
		material.set_shader_parameter("streams", running)
		var water_on := _add_water(p, material)
		if float(p.get("slide", 0.0)) != 0.0:
			_sliding.append([float(p["slide"]), water_on])
		_panes.append(material)
		if side != 0.0:
			front[side] = {"pane": p, "material": material, "wiped": clear}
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


## What the water catches of the light outside: "colour" of the sky or the floodlights, "strength" 0 to 1.
func light(colour: Color, strength: float, night := 0.0) -> void:
	for pane in _panes:
		pane.set_shader_parameter("sky_tint", colour)
		pane.set_shader_parameter("shine", strength)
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
	_shown = move_toward(_shown, rate, step * (6.0 if rate > _shown else 1.5))
	for w: Dictionary in _wipers:
		_move(w, step)
	var wet := _shown > 0.001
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
	var material := w["material"] as ShaderMaterial
	material.set_shader_parameter("wiped", clear)
	material.set_shader_parameter("blade", angle)
	material.set_shader_parameter("turning", signf(angle - before))
	_cabin.material.set_shader_parameter("swept_left" if float(w["side"]) > 0.0 else "swept_right", clear)
	w["phase"] = fposmod(next, 1.0)
	w["angle"] = angle
	_place(w)
