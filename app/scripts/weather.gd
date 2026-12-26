extends RefCounted
## The look of an aircraft in service: grainy paint, scuffs, rubbed edges, settled dust, and display glass with
## finger marks, wipe smears and specks that show up when daylight falls on them.
## The broad wear is drawn here at start-up. The finest structure, seen when one leans in (the grain of panel paint,
## moulded plastic, leather, cloth, carpet, polished lacquer), comes from small tiles in data/detail, made by
## source/tools/detail_tiles.py at ten pixels a millimetre.

const SURFACE := """
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, CULL, diffuse_burley, specular_schlick_ggx;

uniform vec4 albedo : source_color = vec4(1.0);
uniform sampler2D albedo_map : source_color, filter_linear_mipmap_anisotropic, hint_default_white;
uniform sampler2D rough_map : filter_linear_mipmap_anisotropic, hint_default_white;
uniform sampler2D metal_map : filter_linear_mipmap_anisotropic, hint_default_white;
uniform vec4 rough_channel = vec4(0.0, 1.0, 0.0, 0.0);
uniform vec4 metal_channel = vec4(0.0, 0.0, 1.0, 0.0);
uniform float roughness = 1.0;
uniform float metallic = 0.0;
uniform float specular = 0.5;
uniform sampler2D bump_map : hint_normal, filter_linear_mipmap_anisotropic;
uniform float bump_depth = 1.0;
uniform sampler2D ao_map : filter_linear_mipmap_anisotropic, hint_default_white;
uniform vec4 ao_channel = vec4(1.0, 0.0, 0.0, 0.0);
uniform float ao_strength = 0.0;
uniform float ao_in_light = 0.0;
uniform sampler2D glow_map : source_color, filter_linear_mipmap_anisotropic, hint_default_black;
uniform vec4 glow : source_color = vec4(0.0, 0.0, 0.0, 1.0);
uniform float glow_multiplies = 0.0;
uniform float glow_energy = 0.0;
// the model mostly keeps roughness, metal and shading in one picture: it is then looked up only once
uniform bool metal_in_rough = false;
uniform bool ao_in_rough = false;

// R paint grain, G broad patches, B specks and chips, A fine scratches
uniform sampler2D wear_map : filter_linear_mipmap_anisotropic, repeat_enable, hint_default_black;
uniform float grain = 1.0;
uniform float scuffs = 1.0;
uniform float dust = 1.0;

// close up: slope along x and y, hollow to crest, rough to polished
uniform sampler2DArray detail_map : filter_linear_mipmap_anisotropic, repeat_enable, hint_default_black;
uniform int finish = -1;                 // which tile; -1 none
uniform float tile = 9.765625;           // tiles a metre
uniform vec4 fine_look = vec4(0.25, 0.3, 0.1, 0.0);   // slope of the tile's full scale, shading, roughness, left when averaged
uniform float speck = 0.34;              // mottling of the colour itself
uniform float gloss = 0.0;               // 1: smooth black lacquer, whatever the model's own maps say
//LEAN UNIFORMS

varying vec3 at;
varying vec3 facing;
varying float upward;

void vertex() {
	at = VERTEX;
	facing = NORMAL;
	upward = normalize(MODEL_NORMAL_MATRIX * NORMAL).y;
	//LEAN VERTEX
}

// the pattern laid on from three sides; a side that has no share here is not looked up
vec4 wear_at(vec3 p, vec3 w, vec3 dx, vec3 dy) {
	vec4 sum = vec4(0.0);
	if (w.x > 0.0) sum += textureGrad(wear_map, p.zy, dx.zy, dy.zy) * w.x;
	if (w.y > 0.0) sum += textureGrad(wear_map, p.xz, dx.xz, dy.xz) * w.y;
	if (w.z > 0.0) sum += textureGrad(wear_map, p.xy, dx.xy, dy.xy) * w.z;
	return sum;
}

void fragment() {
	vec4 base = albedo * texture(albedo_map, UV);
	vec4 packed = texture(rough_map, UV);
	float rough = roughness * dot(packed, rough_channel);
	float metal = metallic * dot(metal_in_rough ? packed : texture(metal_map, UV), metal_channel);
	float ao = 1.0;
	if (ao_strength > 0.0) ao = mix(1.0, dot(ao_in_rough ? packed : texture(ao_map, UV), ao_channel), ao_strength);

	vec3 w = pow(abs(facing), vec3(4.0));
	w /= max(w.x + w.y + w.z, 0.001);
	w = max(w - 0.025, vec3(0.0));
	w /= max(w.x + w.y + w.z, 0.001);
	vec3 ax = dFdx(at);
	vec3 ay = dFdy(at);
	vec4 fine = wear_at(at * 5.5, w, ax * 5.5, ay * 5.5);                  // the pattern repeats every 18 cm
	vec4 broad = wear_at(at * 1.37 + 0.37, w, ax * 1.37, ay * 1.37);       // and again, larger, to hide the repeat

	float speckle = fine.r - 0.5;
	rough = mix(rough, 0.13, gloss);
	vec3 col = base.rgb * (1.0 + speckle * speck * grain) * mix(1.0, 0.80 + 0.38 * broad.g, 0.75 * grain);
	rough += (speckle * 0.65 * speck * grain - (broad.g - 0.5) * 0.22 * scuffs) * (1.0 - 0.8 * gloss);

	// small dark marks and pale chips
	float mark = smoothstep(0.35, 0.8, fine.b) * scuffs;
	float chip = smoothstep(0.80, 0.98, broad.b) * scuffs;
	col = mix(col, col * 0.35, mark * 0.75);
	col = mix(col, vec3(0.34, 0.32, 0.29), chip * 0.45);

	// scratches show most where the surface has been used
	float scratch = fine.a * smoothstep(0.35, 0.75, broad.g) * scuffs;
	col += (vec3(0.022, 0.021, 0.019) + col * 0.55) * scratch;
	rough -= scratch * 0.2;

	// paint rubbed through on rounded edges
	float bend = length(fwidth(NORMAL)) / max(length(fwidth(VERTEX)), 0.00001);
	float edge = smoothstep(90.0, 320.0, bend) * smoothstep(0.40, 0.72, fine.g * 0.6 + broad.r * 0.4) * scuffs;
	col = mix(col, col * 1.5 + vec3(0.055, 0.048, 0.038), edge * 0.7);
	rough = mix(rough, 0.38, edge * 0.6);

	// grime settles into seams, dust lies on whatever faces up
	float crevice = (1.0 - smoothstep(0.35, 0.92, ao)) * dust;
	col = mix(col, col * vec3(0.55, 0.50, 0.43), crevice * 0.7);
	float lying = smoothstep(0.35, 0.95, upward) * dust * (0.35 + 0.9 * smoothstep(0.3, 0.8, broad.g));
	float motes = 0.0;
	if (lying > 0.0) motes = smoothstep(0.55, 0.95, wear_at(at * 11.0 + 0.11, w, ax * 11.0, ay * 11.0).b);
	col = mix(col, vec3(0.24, 0.215, 0.175), clamp(lying * (0.12 + 0.55 * motes), 0.0, 0.6));
	rough = mix(rough, 0.92, lying * 0.45);

	// the finest structure, once a pixel is small enough to show it. Its slopes are added to the surface's own as a
	// gradient (Mikkelsen, "Surface Gradient-Based Bump Mapping Framework"), so it follows the model's normal map.
	if (finish >= 0) {
		float pixel = max(length(ax), length(ay));
		float close_by = 1.0 - smoothstep(0.0007, 0.0022, pixel);
		float averaged = fine_look.w;
		if (close_by > 0.0) {
			vec3 lean = vec3(0.0);
			vec2 look = vec2(0.0);
			vec3 p = at * tile;
			vec3 px = ax * tile;
			vec3 py = ay * tile;
			if (w.x > 0.0) {
				vec4 t = textureGrad(detail_map, vec3(p.zy, float(finish)), px.zy, py.zy) - 0.5;
				lean += vec3(0.0, t.y, t.x) * w.x;
				look += t.zw * w.x;
			}
			if (w.y > 0.0) {
				vec4 t = textureGrad(detail_map, vec3(p.xz, float(finish)), px.xz, py.xz) - 0.5;
				lean += vec3(t.x, 0.0, t.y) * w.y;
				look += t.zw * w.y;
			}
			if (w.z > 0.0) {
				vec4 t = textureGrad(detail_map, vec3(p.xy, float(finish)), px.xy, py.xy) - 0.5;
				lean += vec3(t.x, t.y, 0.0) * w.z;
				look += t.zw * w.z;
			}
			lean = mat3(VIEW_MATRIX) * (mat3(MODEL_MATRIX) * (lean * 2.0 * fine_look.x * close_by));
			NORMAL = normalize(NORMAL - (lean - NORMAL * dot(lean, NORMAL)));
			col *= max(1.0 + look.x * 2.0 * fine_look.y * close_by, 0.0);
			rough += look.y * 2.0 * fine_look.z * close_by;
			averaged *= 1.0 - close_by;
		}
		// from farther off the same bumps are too small to see but still spread the light
		rough = sqrt(rough * rough + averaged);
	}

	ALBEDO = col;
	ROUGHNESS = clamp(rough, 0.06, 1.0);
	METALLIC = metal * (1.0 - 0.5 * lying);
	SPECULAR = specular;
	NORMAL_MAP = texture(bump_map, UV).rgb;
	NORMAL_MAP_DEPTH = bump_depth * (1.0 - 0.9 * gloss);
	AO = ao;
	AO_LIGHT_AFFECT = ao_in_light;
	vec3 emitted = vec3(0.0);
	if (glow_energy > 0.0) {
		vec3 lit = texture(glow_map, UV).rgb;
		emitted = mix(glow.rgb + lit, glow.rgb * lit, glow_multiplies) * glow_energy;
	}
	EMISSION = emitted;
}
"""

## A boot that bends with the stick it covers: its foot stays put, its top goes along (flight.gd turns it).
const LEAN_UNIFORMS := """uniform vec4 lean_turn = vec4(0.0, 0.0, 0.0, 1.0);
uniform vec3 lean_pivot = vec3(0.0);
uniform vec3 lean_up = vec3(0.0, 1.0, 0.0);
uniform vec2 lean_span = vec2(0.0, 1.0);
vec3 turned(vec4 q, vec3 v) { return v + 2.0 * cross(q.xyz, cross(q.xyz, v) + q.w * v); }"""
const LEAN_VERTEX := """float share = clamp((dot(VERTEX, lean_up) - lean_span.x) / (lean_span.y - lean_span.x), 0.0, 1.0);
	vec4 q = normalize(mix(vec4(0.0, 0.0, 0.0, 1.0), lean_turn, share));
	VERTEX = lean_pivot + turned(q, VERTEX - lean_pivot);
	NORMAL = turned(q, NORMAL);
	TANGENT = turned(q, TANGENT);"""

## The finishes: tile, tiles a metre, [slope of full scale, shading, roughness, spread when averaged], mottling, gloss.
## How strongly each shows is fitted by eye to photographs of the real flight deck: provisional.
const FINISHES := {
	"paint": [0, 9.765625, Vector4(0.25, 0.10, 0.10, 0.004), 0.10, 0.0],
	"plastic": [1, 9.765625, Vector4(0.40, 0.16, 0.10, 0.008), 0.12, 0.0],
	"leather": [2, 9.765625, Vector4(0.62, 0.34, 0.14, 0.02), 0.14, 0.0],
	"cloth": [3, 9.765625, Vector4(0.80, 0.42, 0.05, 0.05), 0.20, 0.0],
	"carpet": [4, 4.8828125, Vector4(1.00, 0.75, 0.05, 0.08), 0.24, 0.0],
	"gloss": [5, 9.765625, Vector4(0.10, 0.04, 0.09, 0.0), 0.04, 1.0],
	"grip": [5, 9.765625, Vector4(0.10, 0.04, 0.16, 0.0), 0.08, 0.0],
}
## Which finish a part has: first by its own name, then by its material's. Trim wheels, thrust levers, flap and speed
## brake handles are smooth black on the real aircraft (Wikimedia Commons: "EasyJet airbus A320 cockpit",
## "Cockpit work (1) (14171578397)").
const PART_FINISH := {
	"LEVER_ELEVATORTRIM": "gloss", "LEVER_THROTTLE": "gloss", "PUSH_THROTTLE": "", "LEVER_FLAPS": "gloss",
	"LEVER_SPEEDBRAKE": "gloss", "_LEATHER": "leather", "COCKPIT_SEAT_BACK": "", "YOKE_LEFT": "grip", "YOKE_RIGHT": "grip",
	"HANDLE_LEFT_YOKE": "grip", "HANDLE_RIGHT_YOKE": "grip"}
const MATERIAL_FINISH := {
	"A32NX_SEAT_FABRIC": "cloth", "SEATBELT": "cloth", "A32NX_SEAT_01": "leather", "A32NX_SEAT_02": "leather", "FLOOR": "carpet",
	"SIDETOP": "plastic", "TOPPANEL": "plastic", "SIDEPANELS": "plastic", "FLYPAD": "plastic", "SIDESTICKS": "plastic",
	"MAINPANEL": "paint", "PEDESTAL": "paint", "OVERHEAD": "paint", "BACK0": "paint", "FCU_PANEL": "paint", "GS_PANEL": "paint",
	"THROTTLE": "paint", "PEDALS": "paint", "KNOB": "grip", "INPUTS": "grip", "EMERG_GEAR": "paint"}

const SCREEN := """
shader_type spatial;
render_mode cull_disabled, diffuse_lambert, specular_schlick_ggx;

uniform sampler2D picture : source_color, filter_linear_mipmap_anisotropic, hint_default_black;
uniform float power = 0.0;
// R finger marks, G wipe smears, B dust, A uneven film
uniform sampler2D marks : filter_linear_mipmap_anisotropic, repeat_enable, hint_default_black;
uniform vec2 shift = vec2(0.0);
uniform float spread = 1.0;
uniform float dirt = 1.0;
// the second, full-size drawing of the screens (sharp_screens.gd): how far away the main picture's nearest thing is
uniform sampler2D front : filter_nearest, repeat_disable, hint_default_white;
const uint SHARP_LAYER = 512u;

void fragment() {
	if (CAMERA_VISIBLE_LAYERS == SHARP_LAYER) {
		float depth = -VERTEX.z;
		if (textureLod(front, SCREEN_UV, 0.0).r < depth - 0.006 - 2.0 * fwidth(depth)) {
			discard;
		}
	}
	vec4 m = texture(marks, UV * spread + shift);
	float motes = max(texture(marks, UV * spread * 1.9 + shift.yx + 0.31).b, m.b) * dirt;
	float grease = clamp(m.r * 0.50 + m.g * 0.34, 0.0, 1.0) * dirt;
	float film = m.a * dirt;
	vec3 sharp = texture(picture, UV).rgb;
	vec3 soft = textureLod(picture, UV, 3.0).rgb;
	// grease spreads the light of the picture a little; a mote hides a speck of it
	EMISSION = (mix(sharp, soft, grease * 0.16) * (1.0 - 0.22 * motes) + soft * (grease * 0.07 + film * 0.008)) * power;
	// what daylight picks out on the glass: almost nothing in shade, plain to see in the sun
	ALBEDO = vec3(0.0030, 0.0035, 0.0044) + vec3(0.0030, 0.0027, 0.0022) * film
			+ vec3(0.020, 0.018, 0.015) * grease + vec3(0.20, 0.185, 0.15) * motes;
	ROUGHNESS = clamp(0.09 + grease * 0.15 + film * 0.015 + motes * 0.5, 0.0, 1.0);
	SPECULAR = 0.30;
	// the second drawing gets no shadow of the sun: a little less of the daylight on the glass evens that out
	if (CAMERA_VISIBLE_LAYERS == SHARP_LAYER) {
		ALBEDO *= 0.6;
		SPECULAR *= 0.6;
	}
}
"""

const WINDOW := """
shader_type spatial;
// what the glass mirrors is added in full; only what lies behind it is dimmed
render_mode blend_premul_alpha, depth_draw_never, cull_disabled, specular_schlick_ggx;

uniform sampler2D marks : filter_linear_mipmap_anisotropic, repeat_enable, hint_default_black;
uniform vec4 tint : source_color = vec4(0.5, 0.55, 0.6, 0.04);
uniform vec3 sun_toward = vec3(0.0, 1.0, 0.0);
uniform vec3 sun_colour : source_color = vec3(1.0);
uniform float sun_power = 1.0;
uniform float dirt = 1.0;
uniform float dark = 0.0;            // how far night has come: the lit flight deck then shows in the glass
uniform vec3 slid = vec3(0.0);       // how far a sliding pane has moved: its marks go with it
// the flight deck as this pane mirrors it, from mirrors.gd: a picture covering the pane exactly
uniform sampler2D mirror : filter_linear, repeat_disable, hint_default_black;
uniform vec3 mirror_centre;
uniform vec3 mirror_right = vec3(1.0, 0.0, 0.0);
uniform vec3 mirror_up = vec3(0.0, 1.0, 0.0);
uniform vec2 mirror_size = vec2(1.0);
uniform vec3 mirror_out = vec3(0.0, 0.0, 1.0);
uniform float mirror_on = 0.0;
uniform float wet = 0.0;

varying vec3 at;
varying vec3 facing;
void vertex() {
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	facing = normalize(mat3(MODEL_MATRIX) * NORMAL);
}

void fragment() {
	vec3 own = at - slid;
	vec2 p = vec2(own.x + own.z * 0.55, own.y * 1.3 + own.z * 0.35);
	vec4 m = texture(marks, p * 1.15);
	vec4 n = texture(marks, p * 3.4 + 0.43);
	float specks = clamp(n.b * 0.85 + m.b * 0.5, 0.0, 1.0);
	float smear = clamp(m.g * 0.5 + m.r * 0.25 + max(m.a - 0.5, 0.0) * 0.35, 0.0, 1.0);
	// dirt on glass lights up when one looks towards the sun
	vec3 look = normalize(at - CAMERA_POSITION_WORLD);
	float toward = max(dot(look, sun_toward), 0.0);
	float against = pow(toward, 3.0);
	// the faint arcs the wipers leave, much larger than the finger marks
	float wiped = texture(marks, p * 0.41 + 0.17).g;
	smear = clamp(smear + wiped * 0.55, 0.0, 1.0);
	float dirt_here = (specks * 0.75 + smear * 0.14) * dirt;
	// a stack of plies with a heating film between them: a little green, more so at a slant
	float slant = abs(dot(look, facing));
	float thick = 1.0 / max(sqrt(1.0 - (1.0 - slant * slant) / 2.31), 0.3);
	float body = clamp(0.035 * thick + dirt_here * 0.5 + smear * against * 0.14 * dirt, 0.0, 0.8);
	vec3 surface = mix(tint.rgb * vec3(0.86, 1.0, 0.95), vec3(0.62, 0.58, 0.50), clamp(dirt_here * 2.0, 0.0, 1.0));
	ALBEDO = surface * body;
	ALPHA = body;
	// slow waves in the panes keep reflections from looking machined
	vec3 wave = vec3(sin(own.y * 13.0 + own.z * 7.0), sin(own.x * 11.0 - own.z * 9.0), sin(own.x * 8.0 + own.y * 10.0)) * 0.0022;
	NORMAL = normalize(NORMAL + (VIEW_MATRIX * vec4(wave, 0.0)).xyz);
	ROUGHNESS = 0.035 + dirt_here * 0.4 + smear * 0.05 * dirt;
	// two faces of glass; by day the eye, set for the light outside, hardly sees the dim room mirrored in them
	SPECULAR = mix(mix(0.16, 0.95, dark), 0.10, mirror_on);    // the true mirror takes over from the probe
	// smears catch the sun in a veil round it, and scratches in a fine star
	float veil = pow(toward, 40.0) * 0.10 + pow(toward, 400.0) * 0.5;
	EMISSION = sun_colour * sun_power * ((0.22 + against) * (specks * 0.34 + smear * 0.05) + veil * (0.15 + smear)) * dirt;
	// only for an eye inside, and not while a sliding pane is open
	if (mirror_on > 0.0 && dot(slid, slid) < 0.0004 && dot(CAMERA_POSITION_WORLD - mirror_centre, mirror_out) < 0.0) {
		vec3 d = own - mirror_centre;
		vec2 uv = vec2(0.5 + dot(d, mirror_right) / mirror_size.x, 0.5 - dot(d, mirror_up) / mirror_size.y)
				+ vec2(wave.x, wave.y) * 1.2;
		// each face of the laminate mirrors about 4 % head on and far more at a slant
		float face = 0.04 + 0.96 * pow(1.0 - clamp(slant, 0.0, 1.0), 5.0);
		// the outer face lies some 2 cm further out: its image sits a little aside of the first
		vec3 along = look - facing * dot(look, facing);
		vec3 aside = along / max(length(along), 0.001) * 0.016;
		vec2 second = uv + vec2(dot(aside, mirror_right) / mirror_size.x, -dot(aside, mirror_up) / mirror_size.y);
		vec2 broken = (vec2(n.r, n.g) - 0.5) * 0.03 * wet;
		vec3 seen = textureLod(mirror, uv, 0.0).rgb + textureLod(mirror, second + broken, 0.0).rgb * 0.7 * (1.0 - 0.6 * wet);
		seen = mix(seen, vec3(0.0), vec3(isnan(seen)));     // one bad pixel must not spread into the glow
		EMISSION += seen * face * mirror_on * (1.0 + dirt_here * 0.6);
	}
}
"""

const SIZE := 512

var wear_map: ImageTexture
var marks_map: ImageTexture
var _shaders: Dictionary = {}
var _done: Dictionary = {}
var _tiles: Texture2DArray


func _init() -> void:
	wear_map = _wear_texture()
	marks_map = _marks_texture()
	_tiles = _detail_tiles()


## The close-up structure; without the files the cockpit looks as it did before.
func _detail_tiles() -> Texture2DArray:
	var pictures: Array[Image] = []
	for file: String in ["0_paint", "1_plastic", "2_leather", "3_cloth", "4_carpet", "5_gloss"]:
		var picture := Image.new()
		if picture.load_png_from_buffer(FileAccess.get_file_as_bytes("res://data/detail/%s.png" % file)) != OK:
			push_warning("detail tile %s is missing" % file)
			return null
		picture.convert(Image.FORMAT_RGBA8)
		picture.generate_mipmaps()
		pictures.append(picture)
	var tiles := Texture2DArray.new()
	tiles.create_from_images(pictures)
	return tiles


static func finish_of(part: String, material: String) -> String:
	for key: String in PART_FINISH:
		if part.contains(key):
			if PART_FINISH[key] != "":
				return PART_FINISH[key]
			break
	var upper := material.to_upper()
	for key: String in MATERIAL_FINISH:
		if upper.contains(key):
			return MATERIAL_FINISH[key]
	return ""


func _shader(name: String, code: String) -> Shader:
	if not _shaders.has(name):
		var shader := Shader.new()
		shader.code = code
		_shaders[name] = shader
	return _shaders[name]


func _channel(c: int) -> Vector4:
	match c:
		BaseMaterial3D.TEXTURE_CHANNEL_RED:
			return Vector4(1, 0, 0, 0)
		BaseMaterial3D.TEXTURE_CHANNEL_GREEN:
			return Vector4(0, 1, 0, 0)
		BaseMaterial3D.TEXTURE_CHANNEL_BLUE:
			return Vector4(0, 0, 1, 0)
		BaseMaterial3D.TEXTURE_CHANNEL_ALPHA:
			return Vector4(0, 0, 0, 1)
	return Vector4(0.3333, 0.3333, 0.3333, 0)


## How much of each effect a material gets, going by its name: [paint grain, scuffs, dust].
func _amounts(name: String) -> Vector3:
	var upper := name.to_upper()
	if upper.contains("FABRIC") or upper.contains("FLOOR") or upper.contains("BELT"):
		return Vector3(0.7, 0.25, 0.8)
	if upper.contains("KNOB") or upper.contains("INPUTS") or upper.contains("THROTTLE") or upper.contains("STICK") \
			or upper.contains("CUP"):
		return Vector3(0.45, 0.75, 0.6)
	# nobody's hands or shoes reach the ceiling and the upper walls: the real ones are clean
	for word: String in ["TOPPANEL", "SIDETOP", "OVERHEAD", "BACK0", "GS_PANEL"]:
		if upper.contains(word):
			return Vector3(1.0, 0.35, 0.8)
	return Vector3(1.0, 0.75, 1.0)


## Shows or leaves out the close-up structure on everything made so far.
func fine(on: bool) -> void:
	for key: Array in _done:
		var m: ShaderMaterial = _done[key]
		if m.get_shader_parameter("finish") == null:
			continue
		if not m.has_meta("finish"):
			m.set_meta("finish", m.get_shader_parameter("finish"))
		m.set_shader_parameter("finish", m.get_meta("finish") if on else -1)


## The large surfaces have relief and roughness rebuilt from the model itself (source/tools/pbr_rebuild.py),
## packed in data/pbr. Without those files the model's own maps are used.
func _rebuilt(from: StandardMaterial3D, give: Callable) -> void:
	if from.albedo_texture == null or OS.has_environment("NOPBR"):
		return
	var file := from.albedo_texture.resource_path.get_file()
	if not file.begins_with("A320NEO_COCKPIT_") or not file.ends_with("_ALBD.png"):
		return
	var stem := "res://data/pbr/" + file.trim_prefix("A320NEO_COCKPIT_").trim_suffix("_ALBD.png")
	if from.normal_enabled and ResourceLoader.exists(stem + "_n.res"):
		give.call("bump_map", load(stem + "_n.res"))
	if ResourceLoader.exists(stem + "_orm.res"):
		var packed: Texture2D = load(stem + "_orm.res")    # occlusion, roughness, metal: laid out as before
		if from.roughness_texture != null:
			give.call("rough_map", packed)
		if from.metallic_texture != null:
			give.call("metal_map", packed)
		if from.ao_enabled and from.ao_texture != null:
			give.call("ao_map", packed)


## A copy of a solid material of the model that also wears. The same material is only copied once.
func surface(from: StandardMaterial3D, part := "") -> ShaderMaterial:
	var finish := finish_of(part, from.resource_name)
	var key := [from, finish]
	if _done.has(key):
		return _done[key]
	var cull := "cull_disabled" if from.cull_mode == BaseMaterial3D.CULL_DISABLED else "cull_back"
	var m := ShaderMaterial.new()
	m.shader = _shader(cull, SURFACE.replace("CULL", cull))
	var give := func(key: String, value: Variant) -> void:
		if value != null:
			m.set_shader_parameter(key, value)
	give.call("albedo", from.albedo_color)
	give.call("albedo_map", from.albedo_texture)
	give.call("rough_map", from.roughness_texture)
	give.call("metal_map", from.metallic_texture)
	give.call("rough_channel", _channel(from.roughness_texture_channel))
	give.call("metal_channel", _channel(from.metallic_texture_channel))
	give.call("metal_in_rough", from.metallic_texture != null and from.metallic_texture == from.roughness_texture)
	give.call("roughness", from.roughness)
	give.call("metallic", from.metallic)
	give.call("specular", from.metallic_specular)
	if from.normal_enabled:
		give.call("bump_map", from.normal_texture)
		give.call("bump_depth", from.normal_scale)
	if from.ao_enabled:
		give.call("ao_map", from.ao_texture)
		give.call("ao_channel", _channel(from.ao_texture_channel))
		give.call("ao_strength", 1.0)
		give.call("ao_in_light", from.ao_light_affect)
		give.call("ao_in_rough", from.ao_texture != null and from.ao_texture == from.roughness_texture)
	if from.emission_enabled:
		give.call("glow_map", from.emission_texture)
		give.call("glow", from.emission)
		give.call("glow_multiplies", 1.0 if from.emission_operator == BaseMaterial3D.EMISSION_OP_MULTIPLY else 0.0)
		give.call("glow_energy", from.emission_energy_multiplier)
	_rebuilt(from, give)
	var amounts := _amounts(from.resource_name)
	give.call("grain", amounts.x)
	give.call("scuffs", amounts.y)
	give.call("dust", amounts.z)
	give.call("wear_map", wear_map)
	if _tiles != null and finish != "":
		var f: Array = FINISHES[finish]
		give.call("detail_map", _tiles)
		give.call("finish", f[0])
		give.call("tile", f[1])
		give.call("fine_look", f[2])
		give.call("speck", f[3])
		give.call("gloss", f[4])
	_done[key] = m
	return m


## The same surface on a boot that bends (see LEAN_VERTEX).
func boot(from: ShaderMaterial) -> ShaderMaterial:
	var m: ShaderMaterial = from.duplicate()
	m.shader = _shader("boot", SURFACE.replace("CULL", "cull_disabled").replace("//LEAN UNIFORMS", LEAN_UNIFORMS) \
			.replace("//LEAN VERTEX", LEAN_VERTEX))
	return m


## The glass of a display. Each screen gets its own part of the pattern of marks.
func screen(picture: Texture2D, key: String, dirt := 1.0) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = _shader("screen", SCREEN)
	if picture != null:
		m.set_shader_parameter("picture", picture)
	m.set_shader_parameter("marks", marks_map)
	var h := hash(key)
	m.set_shader_parameter("shift", Vector2(float(h % 997) / 997.0, float((h / 997) % 991) / 991.0))
	m.set_shader_parameter("spread", 0.62)
	m.set_shader_parameter("dirt", dirt)
	return m


func window(tint: Color) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = _shader("window", WINDOW)
	m.set_shader_parameter("marks", marks_map)
	m.set_shader_parameter("tint", tint)
	return m


# ---------------------------------------------------------------- the patterns

func _noise(number: int, frequency: float, octaves: int) -> Image:
	var noise := FastNoiseLite.new()
	noise.seed = number
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = frequency
	noise.fractal_octaves = octaves
	return noise.get_seamless_image(SIZE, SIZE)


## Adds a soft round dot, wrapping round the edges so the pattern repeats without seams.
func _dot(values: PackedFloat32Array, x: float, y: float, radius: float, strength: float) -> void:
	var r := int(ceil(radius))
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var px := int(floor(x)) + dx
			var py := int(floor(y)) + dy
			var d := Vector2(px - x, py - y).length()
			var v := strength * clampf(radius + 0.5 - d, 0.0, 1.0)
			if v > 0.0:
				var i := posmod(py, SIZE) * SIZE + posmod(px, SIZE)
				values[i] = minf(values[i] + v, 1.0)


func _stroke(values: PackedFloat32Array, rng: RandomNumberGenerator, length: float, width: float,
		strength: float, curl: float) -> void:
	var p := Vector2(rng.randf() * SIZE, rng.randf() * SIZE)
	var heading := rng.randf() * TAU
	var steps := int(length)
	for k in steps:
		var fade := sin(PI * float(k + 1) / float(steps + 1))
		_dot(values, p.x, p.y, width, strength * fade)
		heading += rng.randf_range(-curl, curl)
		p += Vector2.from_angle(heading)


func _wear_texture() -> ImageTexture:
	var rng := RandomNumberGenerator.new()
	rng.seed = 320
	var grain := _noise(11, 0.22, 3)
	var patches := _noise(23, 0.008, 5)
	var specks := PackedFloat32Array()
	specks.resize(SIZE * SIZE)
	for i in 900:
		_dot(specks, rng.randf() * SIZE, rng.randf() * SIZE, rng.randf_range(0.2, 0.9), rng.randf_range(0.35, 1.0))
	for i in 45:
		_dot(specks, rng.randf() * SIZE, rng.randf() * SIZE, rng.randf_range(1.2, 2.8), rng.randf_range(0.5, 1.0))
	var scratches := PackedFloat32Array()
	scratches.resize(SIZE * SIZE)
	for i in 170:
		_stroke(scratches, rng, rng.randf_range(8.0, 55.0), rng.randf_range(0.2, 0.55), rng.randf_range(0.2, 0.9), 0.04)
	var data := PackedByteArray()
	data.resize(SIZE * SIZE * 4)
	for y in SIZE:
		for x in SIZE:
			var i := y * SIZE + x
			data[i * 4] = int(clampf((grain.get_pixel(x, y).r - 0.5) * 1.7 + 0.5, 0.0, 1.0) * 255.0)
			data[i * 4 + 1] = int(clampf((patches.get_pixel(x, y).r - 0.5) * 1.5 + 0.5, 0.0, 1.0) * 255.0)
			data[i * 4 + 2] = int(specks[i] * 255.0)
			data[i * 4 + 3] = int(scratches[i] * 255.0)
	return _texture(data)


func _marks_texture() -> ImageTexture:
	var rng := RandomNumberGenerator.new()
	rng.seed = 251
	var film := _noise(41, 0.006, 5)
	var ripple := _noise(57, 0.05, 2)
	var fingers := PackedFloat32Array()
	fingers.resize(SIZE * SIZE)
	# finger marks: small ridged ovals, often two or three close together
	for group in 7:
		var centre := Vector2(rng.randf() * SIZE, rng.randf() * SIZE)
		var turn := rng.randf() * TAU
		for finger in rng.randi_range(1, 3):
			var c := centre + Vector2(finger * rng.randf_range(18.0, 30.0), rng.randf_range(-12.0, 12.0)).rotated(turn)
			var rx := rng.randf_range(9.0, 15.0)
			var ry := rx * rng.randf_range(1.25, 1.7)
			var angle := turn + rng.randf_range(-0.4, 0.4)
			var strength := rng.randf_range(0.14, 0.46)
			for dy in range(-int(ry) - 1, int(ry) + 2):
				for dx in range(-int(ry) - 1, int(ry) + 2):
					var q := Vector2(dx, dy).rotated(-angle)
					var px := posmod(int(c.x) + dx, SIZE)
					var py := posmod(int(c.y) + dy, SIZE)
					# an uneven outline, and ridges that wander and break up as on a real print
					var wobble := ripple.get_pixel(px, py).r - 0.5
					var blotch := ripple.get_pixel((px * 3 + 97) % SIZE, (py * 3 + 31) % SIZE).r
					var r := Vector2(q.x / rx, q.y / ry).length() + wobble * 0.55
					if r >= 1.0:
						continue
					var ridge := 0.86 + 0.14 * sin((q.y + q.x * q.x * 0.035) * 1.7 + wobble * 14.0)
					var patchy := smoothstep(0.22, 0.75, blotch)
					var i := py * SIZE + px
					fingers[i] = minf(fingers[i] + strength * ridge * patchy * smoothstep(1.0, 0.35, r), 1.0)
	var smears := PackedFloat32Array()
	smears.resize(SIZE * SIZE)
	# wipe smears: broad faint arcs made of a few parallel strokes
	for wipe in 11:
		var centre := Vector2(rng.randf() * SIZE, rng.randf() * SIZE)
		var radius := rng.randf_range(60.0, 220.0)
		var from := rng.randf() * TAU
		var sweep := rng.randf_range(0.5, 1.6)
		for line in rng.randi_range(3, 7):
			var r := radius + line * rng.randf_range(2.5, 6.0)
			var strength := rng.randf_range(0.05, 0.22)
			var steps := int(r * sweep / 1.5)
			for k in steps:
				var a := from + sweep * k / steps
				var p := centre + Vector2.from_angle(a) * r
				_dot(smears, p.x, p.y, 1.6, strength * 0.45 * sin(PI * float(k + 1) / float(steps + 1)))
	var dust := PackedFloat32Array()
	dust.resize(SIZE * SIZE)
	for i in 380:
		_dot(dust, rng.randf() * SIZE, rng.randf() * SIZE, rng.randf_range(0.1, 0.5), rng.randf_range(0.15, 0.7))
	for i in 18:
		_dot(dust, rng.randf() * SIZE, rng.randf() * SIZE, rng.randf_range(0.8, 1.6), rng.randf_range(0.45, 0.9))
	for i in 14:
		_stroke(dust, rng, rng.randf_range(5.0, 22.0), 0.2, rng.randf_range(0.25, 0.6), 0.35)
	var data := PackedByteArray()
	data.resize(SIZE * SIZE * 4)
	for y in SIZE:
		for x in SIZE:
			var i := y * SIZE + x
			data[i * 4] = int(fingers[i] * 255.0)
			data[i * 4 + 1] = int(smears[i] * 255.0)
			data[i * 4 + 2] = int(dust[i] * 255.0)
			data[i * 4 + 3] = int(clampf((film.get_pixel(x, y).r - 0.5) * 1.8 + 0.5, 0.0, 1.0) * 255.0)
	return _texture(data)


func _texture(data: PackedByteArray) -> ImageTexture:
	var image := Image.create_from_data(SIZE, SIZE, false, Image.FORMAT_RGBA8, data)
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)
