extends RefCounted
## The materials of the airport (airport.gd). Every surface carries its own light, worked out beforehand: how much of
## the sun reaches it at each time of day, how open it is to the sky, what the floodlights give it after dark and
## whether rain can fall on it. The colours, joints, ribs and wear are drawn here, and so is what the weather does.

const COMMON := """
uniform vec3 when = vec3(0.0, 0.0, 1.0);      // which of the worked-out suns counts: golden hour, dusk, day
uniform float outside = 1.0;
uniform float night = 0.0;
uniform float wet = 0.0;                      // 0 dry, 1 soaked
uniform float raining = 0.0;
uniform float now = 0.0;
uniform vec3 sky_low : source_color = vec3(0.6);
uniform vec3 sky_high : source_color = vec3(0.3);
const float GROUND = -2.53;
const uint FULL = 524288u;                    // the pictures taken for reflections are drawn without this layer

float hash(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
float noise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
// a line of half-width "wide" every whole step, softened to the size of a pixel
float seam(float x, float wide) {
	float w = fwidth(x) + 0.00001;
	float d = abs(fract(x + 0.5) - 0.5);
	return (1.0 - smoothstep(wide - w * 0.5, wide + w, d)) * clamp(wide * 2.0 / w, 0.0, 1.0);
}
"""

# what sunlight does to a rough or shiny surface, with the shadow worked out beforehand
const LIT := """
void light() {
	float shade = LIGHT_IS_DIRECTIONAL ? sun_seen : 1.0;
	float nl = max(dot(NORMAL, LIGHT), 0.0);
	vec3 h = normalize(LIGHT + VIEW);
	float nh = max(dot(NORMAL, h), 0.0);
	float nv = max(dot(NORMAL, VIEW), 0.001);
	float a = max(ROUGHNESS * ROUGHNESS, 0.004);
	float d = nh * nh * (a * a - 1.0) + 1.0;
	float ggx = a * a / (d * d);
	float k = a * 0.5;
	float vis = 0.25 / ((nl * (1.0 - k) + k) * (nv * (1.0 - k) + k));
	vec3 f0 = mix(vec3(0.04), ALBEDO, METALLIC);
	vec3 f = f0 + (1.0 - f0) * pow(1.0 - max(dot(LIGHT, h), 0.0), 5.0);
	DIFFUSE_LIGHT += nl * ATTENUATION * shade * LIGHT_COLOR / PI;
	SPECULAR_LIGHT += min(ggx * vis, 60.0) * f * nl * ATTENUATION * shade * LIGHT_COLOR / PI * shine_scale;
}
"""

const SOLID := """
shader_type spatial;
render_mode cull_back;
//COMMON
uniform sampler2DArray skin_a : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray skin_b : filter_linear_mipmap_anisotropic, repeat_enable;
varying flat vec3 tint;
varying flat vec4 kind;          // texture, pattern, metal, glow
varying flat float rough_own;
varying vec4 sky_sun;
varying vec4 lamps;
varying vec3 at;
varying vec3 facing;
varying float sun_seen;
varying float shine_scale;
void vertex() {
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	facing = normalize(mat3(MODEL_MATRIX) * NORMAL);
	sky_sun = COLOR;
	lamps = CUSTOM0;
	tint = CUSTOM1.rgb * CUSTOM1.rgb;
	rough_own = CUSTOM1.a;
	float code = floor(UV2.x + 0.5);
	kind = vec4(mod(code, 8.0), floor(code / 8.0), fract(UV2.y + 0.0001) / 0.9, floor(UV2.y + 0.0001) / 20.0);
}
void fragment() {
	vec3 n = normalize(facing);
	vec3 t = cross(vec3(0.0, 1.0, 0.0), n);
	t = dot(t, t) < 0.04 ? vec3(1.0, 0.0, 0.0) : normalize(t);
	vec3 b = cross(n, t);
	int skin = int(kind.x + 0.5);
	int pattern = int(kind.y + 0.5);
	float size = skin == 0 ? 0.28 : (skin == 1 ? 0.6 : (skin == 2 ? 0.21 : (skin == 4 ? 0.8 : 0.45)));
	vec2 uv = UV * size;
	vec4 a = texture(skin_a, vec3(uv, float(skin)));
	vec4 r = texture(skin_b, vec3(uv, float(skin)));
	vec3 col = tint * mix(vec3(1.0), a.rgb * 2.0, skin == 2 ? 0.95 : (skin == 3 || skin == 5 ? 0.35 : 0.8));
	float rough = clamp(rough_own + (a.a - 0.55) * (skin == 3 || skin == 5 ? 0.25 : 0.5), 0.04, 1.0);
	vec2 slope = (r.xy * 2.0 - 1.0) * (skin == 0 ? 0.6 : (skin == 2 ? 0.8 : 0.25));
	float metal = kind.z;
	float gap = 0.0;
	float glow = kind.w;
	if (pattern == 1) {            // sheet panels: open joints, each sheet a shade of its own and never quite flat
		vec2 p = UV / vec2(3.0, 1.0);
		gap = max(seam(p.x, 0.004), seam(p.y, 0.010));
		vec2 cell = floor(p + 0.5);
		float one = hash(cell);
		col *= 0.93 + 0.14 * one;
		slope += (vec2(hash(cell + 3.1), hash(cell + 7.7)) - 0.5) * 0.018 + vec2(cos(p.x * TAU) * 0.006, cos(p.y * TAU) * 0.008);
	} else if (pattern == 2) {     // ribbed sheet
		float w = fwidth(UV.x) * 6.0;
		slope.x += cos(UV.x * TAU / 0.17) * 0.75 * (1.0 - smoothstep(0.35, 1.1, w));
		col *= 1.0 - 0.22 * smoothstep(0.55, 1.0, sin(UV.x * TAU / 0.17 + 1.2)) * (1.0 - smoothstep(0.35, 1.1, w));
	} else if (pattern == 3) {     // upright joints
		gap = seam(UV.x / 1.2, 0.006);
		col *= 0.95 + 0.10 * hash(vec2(floor(UV.x / 1.2 + 0.5), 4.0));
	} else if (pattern == 4) {     // yellow and black
		float w = fwidth(UV.x + UV.y) / 0.5;
		float s = abs(fract((UV.x + UV.y) / 0.5) - 0.5) * 2.0;
		col = mix(col, vec3(0.02), smoothstep(0.5 - w, 0.5 + w, s));
		col *= 0.78 + 0.3 * noise(UV * 6.0);
	} else if (pattern == 5) {     // red and white bands
		float every = rough_own < 0.48 ? 4.5 : 0.55;
		float w = fwidth(UV.y) / every * 2.0;
		float s = abs(fract(UV.y / every) - 0.5) * 2.0;
		col = mix(col, vec3(0.70, 0.70, 0.68), smoothstep(0.5 - w, 0.5 + w, s));
	} else if (pattern == 6) {     // slats
		float s = fract(UV.y / 0.07);
		float w = 1.0 - smoothstep(0.3, 0.9, fwidth(UV.y / 0.07));
		slope.y += mix(0.0, 0.8, w) * (0.5 - s);
		col *= mix(0.7, 0.35 + 0.9 * smoothstep(0.1, 0.6, s), w);
	} else if (pattern == 7) {     // tread plate
		col *= 0.8 + 0.35 * step(0.6, noise(UV * 38.0));
	} else if (pattern == 8 && skin == 5) {     // an airliner's side: cabin windows, doors, frames under the paint
		float s = UV.x;
		float y = UV.y;
		vec2 p = vec2((fract((s - 6.6) / 0.533) - 0.5) * 0.533, y - 0.52);
		float row = step(6.6, s) * step(s, 30.4);
		float w = fwidth(y) + 0.002;
		float d = length(max(abs(p) - vec2(0.045, 0.095), 0.0)) - 0.07;
		float pane = (1.0 - smoothstep(-w, w, d)) * row;
		float ring = (1.0 - smoothstep(0.02 - w, 0.02 + w, abs(d))) * row;
		col = mix(col, vec3(0.45), ring * 0.35);
		col = mix(col, vec3(0.012, 0.015, 0.02), pane);
		rough = mix(rough, 0.06, pane);
		glow += pane * step(0.35, hash(vec2(floor((s - 6.6) / 0.533), sign(n.x)))) * 0.28 * night;
		for (int k = 0; k < 2; k++) {
			vec2 q = vec2(s - (k == 0 ? 5.0 : 31.6), y - 0.30);
			float e = length(max(abs(q) - vec2(0.30, 0.82), 0.0)) - 0.11;
			gap = max(gap, (1.0 - smoothstep(0.010 - w, 0.010 + w, abs(e))) * 0.7);
		}
		gap = max(gap, seam(s / 2.13, 0.0022) * 0.35);
		col *= 1.0 - 0.10 * smoothstep(-0.9, -1.9, y);
	} else if (pattern == 8) {     // ribbon windows of an office block
		float s = fract(UV.y / 3.4);
		float pane = smoothstep(0.42, 0.44, s) * (1.0 - smoothstep(0.84, 0.86, s)) * (1.0 - seam(UV.x / 1.6, 0.03));
		col = mix(col, vec3(0.02, 0.03, 0.035), pane);
		rough = mix(rough, 0.08, pane);
		glow += pane * step(0.72, hash(floor(vec2(UV.x / 3.2, UV.y / 3.4)))) * 0.5 * night;
	} else if (pattern == 10) {    // roller shutter
		float w = 1.0 - smoothstep(0.3, 0.9, fwidth(UV.y / 0.11));
		slope.y += cos(UV.y * TAU / 0.11) * 0.5 * w;
		col *= 1.0 - 0.3 * w * smoothstep(0.8, 1.0, sin(UV.y * TAU / 0.11));
	}
	col *= 1.0 - 0.82 * gap;
	rough = mix(rough, 0.9, gap);
	// streaks of dirt that run down walls, more where rain can reach
	float upright = 1.0 - abs(n.y);
	float open = lamps.a;
	float streak = noise(vec2(UV.x * 5.0, UV.y * 0.22)) * noise(vec2(UV.x * 17.0, UV.y * 0.7 + 3.0));
	col *= 1.0 - (skin == 2 ? 0.45 : (skin == 5 && rough_own < 0.31 ? 0.03 : 0.22)) * smoothstep(0.22, 0.6, streak) * upright * (0.35 + 0.65 * open);
	// ---- weather: water darkens what soaks it up, lies on top of what does not, and runs down the walls
	float soak = wet * mix(0.25, 1.0, smoothstep(0.05, 0.7, open));
	if (soak > 0.001) {
		float thirsty = (1.0 - metal) * smoothstep(0.45, 0.85, rough_own);
		col *= 1.0 - 0.45 * soak * thirsty;
		float film = soak * mix(0.55 + 0.45 * noise(at.xz * 1.7 + at.y), smoothstep(0.35, 0.65, noise(vec2(UV.x * 9.0, UV.y * 0.6 + now * 0.9))), upright);
		rough = mix(rough, mix(0.10, 0.22, thirsty), film * 0.85);
		slope *= 1.0 - 0.6 * film;
		if (raining > 0.0) {
			float run = noise(vec2(UV.x * 21.0, UV.y * 2.0 + now * 2.6)) - 0.5;
			slope.x += run * 0.12 * upright * film;
			vec2 cell = floor(UV * 7.0);
			float life = fract(now * 1.7 + hash(cell));
			vec2 off = fract(UV * 7.0) - 0.5;
			slope += normalize(off + 0.001) * sin(length(off) * 40.0 - life * 30.0) * exp(-length(off) * 9.0) * (1.0 - life) * 0.35 * max(n.y, 0.0) * open;
		}
	}
	vec3 bent = normalize(n + t * slope.x + b * slope.y);
	NORMAL = normalize((VIEW_MATRIX * vec4(bent, 0.0)).xyz);
	ALBEDO = col * outside;
	ROUGHNESS = clamp(rough, 0.05, 1.0);
	METALLIC = metal;
	SPECULAR = 0.5;
	AO = mix(sky_sun.a, 1.0, 0.06) * mix(1.0, 0.6, gap);
	AO_LIGHT_AFFECT = 0.0;
	sun_seen = dot(sky_sun.rgb, when);
	shine_scale = outside;
	vec3 lamp = lamps.rgb * lamps.rgb * 8.0;
	EMISSION = col * lamp * 0.048 * night + col * glow * mix(0.22 * outside, 1.0, night) * 1.6;
}
//LIT
"""

const GROUND := """
shader_type spatial;
render_mode cull_back;
//COMMON
uniform sampler2DArray skin_a : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray skin_b : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D apron_a : filter_linear_mipmap_anisotropic, repeat_disable;     // lines: yellow, white, red; concrete
uniform sampler2D apron_b : filter_linear_mipmap_anisotropic, repeat_disable;     // tone, stains, puddles, tar
uniform sampler2D ground_a : filter_linear, repeat_disable;                       // suns, open sky
uniform sampler2D ground_b : filter_linear, repeat_disable;                       // floodlights, rain
uniform sampler2D far : filter_linear_mipmap, repeat_disable;                     // paved, tone, woods
uniform samplerCube seen_here : filter_linear_mipmap;
uniform vec3 here = vec3(0.0, 2.1, 10.9);
// the aircraft's own lights
uniform float lamp_nose = 0.0;          // 1 taxi, 2 take-off
uniform float lamp_turnoff = 0.0;
uniform vec2 lamp_landing = vec2(0.0);
uniform float lamp_wing = 0.0;
uniform float lamp_beacon = 0.0;
uniform float lamp_strobe = 0.0;
uniform float lamp_dark = 1.0;
varying vec3 at;
varying float sun_seen;
varying float shine_scale;

// light on the ground from a lamp at "from" pointed "toward"; "narrow" and "wide" are cosines of the beam's edges
float beam(vec3 from, vec3 toward, float narrow, float wide) {
	vec3 v = vec3(at.x, GROUND, at.z) - from;
	float d = length(v);
	vec3 n = v / d;
	return smoothstep(wide, narrow, dot(n, normalize(toward))) * (0.2 + 1.6 * sqrt(max(-n.y, 0.0))) / (1.0 + d * d * 0.0011);
}
float paint(float s) { float w = max(fwidth(s), 0.02); return smoothstep(0.5 - w, 0.5 + w, s); }

void vertex() { at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }

void fragment() {
	vec2 m = (at.xz - vec2(-150.0, -110.0)) / vec2(328.0, 164.0);
	vec2 inside = step(vec2(0.0), m) * step(m, vec2(1.0));
	float mapped = inside.x * inside.y;
	vec3 col;
	float rough;
	vec2 slope;
	float puddle = 0.0;
	float open = 1.0;
	float sky = 1.0;
	float sun = 1.0;
	vec3 lamp = vec3(0.0);
	float hard = 1.0;
	float grain = noise(at.xz * 0.9);
	if (mapped > 0.5) {
		vec4 lines = textureLod(apron_a, m, 0.0);
		vec4 a = texture(apron_a, m);
		vec4 b = texture(apron_b, m);
		float concrete = a.a;
		vec4 c0 = texture(skin_a, vec3(at.xz * 0.23, 0.0));
		vec4 c1 = texture(skin_a, vec3(at.xz * 0.61, 1.0));
		vec4 c2 = texture(skin_a, vec3(at.zx * 0.073 + 0.3, 5.0));
		vec4 n0 = texture(skin_b, vec3(at.xz * 0.23, 0.0));
		vec4 n1 = texture(skin_b, vec3(at.xz * 0.61, 1.0));
		float tone = pow(b.r, 1.7);
		vec3 conc = vec3(1.0, 0.975, 0.93) * tone * 0.74 * (0.40 + 1.2 * c0.r) * (0.50 + 1.0 * c2.r);
		vec3 asph = vec3(0.97, 0.985, 1.0) * tone * 0.80 * (0.25 + 1.5 * c1.r) * (0.60 + 0.8 * c2.r);
		col = mix(asph, conc, concrete);
		rough = mix(0.86 + 0.1 * c1.a, 0.72 + 0.3 * c0.a, concrete);
		slope = mix((n1.xy * 2.0 - 1.0) * 0.55, (n0.xy * 2.0 - 1.0) * 0.30, concrete);
		// slab joints, sealed with bitumen
		vec2 g = vec2(at.x - 1.0, at.z) / 5.0;
		float joint = max(seam(g.x, 0.0022), seam(g.y, 0.0022)) * concrete;
		col *= 1.0 - 0.72 * joint - 0.12 * concrete * max(seam(g.x, 0.012), seam(g.y, 0.012));
		col = mix(col, vec3(0.012), a.a < 0.5 ? b.a * 0.75 : 0.0);
		col *= 1.0 - 0.62 * b.g;
		rough = mix(rough, 0.45, b.g * 0.5);
		// painted lines, worn by wheels and weather
		float worn = smoothstep(0.18, 0.62, noise(at.xz * 7.0) * 0.55 + c1.r * 0.7 - b.g * 0.5);
		float ye = paint(a.r);
		float wh = paint(a.g);
		float re = paint(a.b);
		col = mix(col, vec3(0.68, 0.40, 0.015) * (0.75 + 0.4 * c1.r), ye * mix(0.55, 0.96, worn));
		col = mix(col, vec3(0.66, 0.66, 0.64) * (0.7 + 0.4 * c1.r), wh * mix(0.35, 0.86, worn));
		col = mix(col, vec3(0.40, 0.040, 0.032) * (0.7 + 0.4 * c1.r), re * mix(0.35, 0.80, worn));
		rough = mix(rough, 0.6, max(ye, max(wh, re)) * 0.6);
		vec4 s = texture(ground_a, m);
		vec4 l = texture(ground_b, m);
		sun = dot(s.rgb, when);
		sky = s.a;
		lamp = l.rgb * l.rgb * 8.0;
		open = l.a;
		puddle = b.b;
	} else {
		vec2 f = at.xz / 2400.0 + 0.5;
		vec4 q = texture(far, f);
		float paved = smoothstep(0.35, 0.65, q.r);
		vec3 lawn = texture(skin_a, vec3(at.xz * 0.35, 6.0)).rgb;
		lawn = lawn * lawn * vec3(0.55, 0.60, 0.55) * (0.65 + 0.7 * noise(at.xz * 0.05)) * mix(1.0, 0.8 + 0.5 * noise(at.xz * vec2(0.012, 0.2)), 0.5);
		lawn = mix(lawn, vec3(0.085, 0.072, 0.035), 0.45 * noise(at.xz * 0.013 + 3.0));
		vec3 tar = vec3(pow(q.g, 1.7) * 0.9) * (0.8 + 0.4 * grain) * (0.25 + 1.5 * texture(skin_a, vec3(at.xz * 0.5, 1.0)).r);
		col = mix(lawn, tar, paved);
		col = mix(col, vec3(0.020, 0.028, 0.016), q.b * (1.0 - paved));
		rough = mix(0.95, 0.88, paved);
		slope = vec2(0.0);
		hard = paved;
		puddle = smoothstep(0.55, 0.8, noise(at.xz * 0.2 + 11.0)) * paved;
		lamp = vec3(0.35, 0.29, 0.21) * exp(-dot(at.xz, at.xz) / 90000.0);
	}
	// ---- water: first the ground darkens, then the hollows fill
	float soak = wet * smoothstep(0.05, 0.55, open) * hard;
	float level = 1.0 - wet * 0.62;
	float pool = smoothstep(level - 0.05, level + 0.22 + 2.0 * fwidth(puddle), puddle) * smoothstep(0.3, 0.7, open) * hard * step(0.01, wet);
	col *= mix(1.0, 0.58, soak * (1.0 - 0.25 * pool));
	rough = mix(rough, 0.34, soak);
	slope *= 1.0 - pool;
	vec2 wave = vec2(0.0);
	if (raining > 0.0) {
		for (int k = 0; k < 2; k++) {            // rings where drops strike
			vec2 grid = at.xz * (k == 0 ? 3.1 : 4.7) + float(k) * 7.3;
			vec2 cell = floor(grid);
			float beat = now * (1.1 + 0.5 * hash(cell + 1.7)) + hash(cell);
			vec2 off = fract(grid) - 0.25 - 0.5 * vec2(hash(cell + floor(beat)), hash(cell + floor(beat) + 9.0));
			float d = length(off);
			float age = fract(beat);
			float ring = sin((d - age * 0.45) * 60.0) * smoothstep(0.11, 0.0, abs(d - age * 0.45)) * (1.0 - age);
			vec2 rim = abs(fract(grid) - 0.5);
			wave += off / max(d, 0.001) * ring * step(hash(cell + 5.0), 0.25 + 0.75 * raining) * smoothstep(0.5, 0.36, max(rim.x, rim.y));
		}
		wave *= 0.16 * (1.0 - smoothstep(0.02, 0.15, fwidth(at.x)));
		wave += (vec2(noise(at.xz * 5.0 + now * 1.4), noise(at.xz * 5.0 - now * 1.2 + 8.0)) - 0.5) * 0.012;
	}
	wave = wave * max(pool, soak * 0.25);
	vec3 n = normalize(vec3(slope.x + wave.x, 1.0, slope.y + wave.y));
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	vec3 rd = normalize(at - CAMERA_POSITION_WORLD);
	ALBEDO = col * outside * (1.0 - 0.50 * pool);
	ROUGHNESS = clamp(mix(rough, 0.05, pool), 0.05, 1.0);
	// the mirror image is looked up below, in a picture taken from the flight deck: the terminal stands in the water
	SPECULAR = mix(0.35, 0.0, soak);
	AO = sky;
	AO_LIGHT_AFFECT = 0.0;
	sun_seen = sun;
	shine_scale = outside * mix(0.5, 1.0, soak);
	float scatter = mix(1.0, 0.45, soak) * (1.0 - 0.7 * pool);
	vec3 own = vec3(0.0);
	vec3 white = vec3(1.0, 0.93, 0.82);
	vec3 gear = vec3(0.0, -0.95, 9.0);
	if (lamp_nose > 0.0) {
		own += white * (lamp_nose > 1.5 ? beam(gear, vec3(0.0, -0.06, 1.0), 0.997, 0.955) * 2.4
				: beam(gear, vec3(0.0, -0.11, 1.0), 0.985, 0.88) * 1.35);
	}
	if (lamp_turnoff > 0.0) {
		own += white * (beam(gear, vec3(0.7, -0.13, 0.7), 0.975, 0.80) + beam(gear, vec3(-0.7, -0.13, 0.7), 0.975, 0.80));
	}
	own += white * 1.8 * (lamp_landing.x * beam(vec3(2.6, 0.1, -3.0), vec3(0.03, -0.045, 1.0), 0.997, 0.962)
			+ lamp_landing.y * beam(vec3(-2.6, 0.1, -3.0), vec3(-0.03, -0.045, 1.0), 0.997, 0.962));
	if (lamp_wing > 0.0) {
		own += white * 0.8 * (beam(vec3(2.1, 1.0, 2.0), vec3(0.8, -0.35, -0.5), 0.95, 0.7)
				+ beam(vec3(-2.1, 1.0, 2.0), vec3(-0.8, -0.35, -0.5), 0.95, 0.7));
	}
	if (lamp_beacon > 0.001) {
		vec2 off = at.xz - vec2(0.0, -4.0);
		own += vec3(1.0, 0.05, 0.02) * lamp_beacon * 2.2 / (1.0 + dot(off, off) * 0.006);
	}
	if (lamp_strobe > 0.001) {
		vec2 left = at.xz - vec2(17.0, -5.0);
		vec2 right = at.xz - vec2(-17.0, -5.0);
		own += vec3(0.85, 0.9, 1.0) * lamp_strobe * 3.0 * (1.0 / (1.0 + dot(left, left) * 0.008)
				+ 1.0 / (1.0 + dot(right, right) * 0.008));
	}
	EMISSION = col * (lamp * 0.048 * night + own * lamp_dark * 0.5) * scatter;
	if (soak > 0.001 && (CAMERA_VISIBLE_LAYERS & FULL) != 0u) {
		vec3 up = normalize(vec3(n.x, 1.0, n.z) * vec3(1.0, 1.0, 1.0));
		vec3 back = reflect(rd, up);
		back.y = max(back.y, 0.004);
		// where the ray meets the front of the terminal, or the sky above it
		vec3 look = back;
		float t = (33.4 - at.z) / max(back.z, 0.001);
		float h = at.y + back.y * t;
		if (back.z > 0.02 && at.z < 33.0) {
			float solid = 1.0 - smoothstep(9.6, 10.4, h);
			vec3 hit = at + back * min(t, 400.0);
			look = mix(normalize(back), normalize(hit - here), solid);
		}
		float blur = mix(3.6, 0.0, pool) + raining * 0.7;
		vec3 image = textureLod(seen_here, look, blur).rgb;
		// damp ground draws the image out towards the viewer
		image = mix(textureLod(seen_here, normalize(look + vec3(0.0, 0.10, 0.0)), 4.2).rgb, image, 0.35 + 0.65 * pool);
		float fres = 0.02 + 0.98 * pow(1.0 - clamp(dot(up, -rd), 0.0, 1.0), 5.0);
		EMISSION += image * fres * mix(0.45 * soak, 1.0, pool);
	}
}
//LIT
"""

const PANE := """
shader_type spatial;
render_mode cull_back;
//COMMON
uniform sampler2D rooms : source_color, filter_linear_mipmap, repeat_enable;      // inside.png: four strips, 50.4 m long
uniform samplerCube seen_front : filter_linear_mipmap;                            // taken from in front of the building
uniform vec3 front_at = vec3(2.0, 2.2, 28.0);
uniform vec3 inside_light = vec3(1.0, 0.90, 0.76);
uniform float inside_level = 0.16;
uniform float lamp_nose = 0.0;
uniform float lamp_beacon = 0.0;
uniform float lamp_strobe = 0.0;
uniform float lamp_dark = 1.0;
varying vec3 at;
varying vec3 facing;
varying flat vec3 own;
varying vec4 sky_sun;
varying float open;
varying float sun_seen;
void vertex() {
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	facing = normalize(mat3(MODEL_MATRIX) * NORMAL);
	own = CUSTOM1.rgb;
	sky_sun = COLOR;
	open = CUSTOM0.a;
}
vec4 card(float row, float u, float v) {        // v from 0 at the floor to 1
	vec2 q = vec2(u / 50.4, (row + 1.0 - clamp(v, 0.004, 0.996)) * 0.25);
	return textureLod(rooms, q, max(log2(max(fwidth(u) * 81.0, 0.001)), 0.0));
}
// the hall behind the glass: the ray is followed past the seats and the people to the shops at the back
vec3 hall(vec3 rd, float floor_y, float tall, float shift, bool upper) {
	float deep = upper ? 13.5 : 7.0;
	float z0 = upper ? 33.9 : 35.9;
	vec3 inv = 1.0 / vec3(rd.x, abs(rd.y) < 0.0005 ? 0.0005 : rd.y, max(rd.z, 0.02));
	float t_end = (z0 + deep - at.z) * inv.z;
	float t_up = (rd.y > 0.0 ? floor_y + tall - at.y : floor_y - at.y) * inv.y;
	vec3 room;
	float far = min(t_end, t_up);
	vec3 p = at + rd * far;
	float u = shift - p.x;
	if (t_end <= t_up) {
		room = card(upper ? 2.0 : 3.0, u, (p.y - floor_y) / tall).rgb * 0.95;
	} else if (rd.y > 0.0) {          // ceiling: pale panels, long lamps running away from the glass
		float lamp = smoothstep(0.05, 0.035, abs(fract(p.x / 3.7) - 0.5));
		float beam_ = seam(p.z / 3.6, 0.045);
		room = mix(vec3(0.36, 0.35, 0.33) * (1.0 - 0.35 * beam_), vec3(4.2, 3.9, 3.4), lamp * (1.0 - beam_));
	} else {                          // polished stone floor, with the shops standing in it
		vec3 q = p + vec3(rd.x, -rd.y, rd.z) * ((z0 + deep - p.z) * inv.z);
		vec3 mirror = card(upper ? 2.0 : 3.0, shift - q.x, (q.y - floor_y) / tall).rgb;
		room = vec3(0.17, 0.165, 0.155) * (0.9 + 0.2 * hash(floor(p.xz / 0.9))) * (1.0 - 0.3 * max(seam(p.x / 0.9, 0.01), seam(p.z / 0.9, 0.01))) + mirror * 0.20;
	}
	room *= mix(1.0, 0.72, clamp((p.z - z0) / deep, 0.0, 1.0) * 0.6);
	if (upper) {
		for (int k = 1; k >= 0; k--) {
			float z = z0 + (k == 1 ? 7.2 : 2.1);
			float t = (z - at.z) * inv.z;
			if (t > 0.0 && t < far) {
				vec3 c = at + rd * t;
				vec4 s = card(float(k), shift * (k == 1 ? 1.0 : 1.7) - c.x, (c.y - floor_y) / tall);
				room = mix(room, s.rgb * (k == 0 ? 0.62 : 0.85), s.a);
			}
		}
	}
	return room;
}
void fragment() {
	vec3 n = normalize(facing);
	vec3 t = normalize(cross(vec3(0.0, 1.0, 0.0), n));
	vec3 b = cross(n, t);
	int which = int(own.b * 4.0 + 0.5);          // 0 departures, 1 ground floor, 2 the new wing, 3 the tower
	vec3 rd = normalize(at - CAMERA_POSITION_WORLD);
	// no two panes hang quite alike, and none is quite flat
	vec2 bow = vec2(sin(UV.x * 3.4 + own.r * 40.0), sin(UV.y * 2.1 + own.g * 50.0)) * 0.0035
			+ (vec2(noise(UV * 1.3 + own.rg * 90.0), noise(UV * 1.3 + 7.0 + own.gr * 70.0)) - 0.5) * 0.010;
	vec2 tilt = (own.rg - 0.5) * 0.016 + bow;
	float soak = wet * smoothstep(0.04, 0.5, open);
	float runs = 0.0;
	if (soak > 0.01) {                            // rain running down the glass
		vec2 q = vec2(UV.x * 26.0 + noise(vec2(UV.x * 9.0, UV.y * 2.0)) * 1.5, UV.y * 1.6 + now * 1.5 * raining);
		runs = smoothstep(0.55, 0.85, noise(q)) * soak;
		tilt += vec2((noise(q + vec2(0.35, 0.0)) - noise(q - vec2(0.35, 0.0))) * 0.10, 0.0) * soak;
	}
	vec3 bent = normalize(n + t * tilt.x + b * tilt.y);
	float cosine = clamp(dot(-rd, bent), 0.0, 1.0);
	float fres = 0.085 + 0.915 * pow(1.0 - cosine, 5.0);
	// ---- what is behind it
	vec3 room;
	float bay = floor(at.x / 24.0);
	if (which == 0) room = hall(rd, 2.47, 6.3, 21.0, true);
	else if (which == 1) room = hall(rd, -2.40, 4.6, 8.0, false);
	else if (which == 2) room = vec3(0.30, 0.25, 0.18) * (0.5 + 0.8 * hash(floor(vec2(UV.x / 1.9, UV.y / 3.0))));
	else room = vec3(0.05, 0.075, 0.09);
	vec3 body = (which == 3 ? vec3(0.32, 0.50, 0.62) : vec3(0.52, 0.68, 0.63)) * (1.0 - fres);
	vec3 through = room * body * inside_light * inside_level * (which == 3 ? 0.35 : 1.0);
	// a little of the sun reaches the floor and the seats just inside
	through += room * body * sky_sun.a * sky_low * 0.10 * outside * (1.0 - night);
	// ---- what it mirrors: the apron, our own aircraft on it, and whatever stands on the horizon
	vec3 image = vec3(0.0);
	for (int k = 0; k < 2; k++) {                 // both faces of the double glazing, a hair apart
		vec3 back = reflect(rd, k == 0 ? bent : normalize(bent + t * 0.004 * (own.g - 0.3) + b * 0.003));
		vec3 look = back;
		if (n.z < -0.3) {
			float d = back.y < -0.001 ? (GROUND - at.y) / back.y : 1000.0;
			vec3 hit = at + back * min(d, 1000.0);
			// the noses of the aircraft stand nearer than the ground behind them
			float t_nose = (11.0 - at.z) / min(back.z, -0.001);
			if (t_nose < d) {
				vec3 nose = at + back * t_nose;
				float side = nose.x > -22.0 ? 0.0 : -45.0;
				vec2 q = nose.xy - vec2(side, 1.45);
				if (dot(q, q) < 4.6 || (abs(q.x) < 0.7 && q.y < 0.0) || (abs(q.y + 0.6) < 1.5 && abs(q.x) < 18.0)) hit = nose;
			}
			look = hit - front_at;
		}
		image += textureLod(seen_front, look, 0.4 + 2.2 * runs + soak * 0.8).rgb * (k == 0 ? 0.62 : 0.38);
	}
	if ((CAMERA_VISIBLE_LAYERS & FULL) == 0u) image = mix(sky_low, sky_high, 0.3) * 0.6;
	vec3 col = through + image * fres;
	// our own lamps come back at us out of the glass
	if (lamp_dark * (lamp_nose + lamp_beacon + lamp_strobe) > 0.001) {
		vec3 back = reflect(rd, bent);
		vec3 a = normalize(vec3(0.0, -0.95, 8.4) - at);
		col += vec3(1.0, 0.93, 0.82) * lamp_nose * lamp_dark * 0.9 * exp(-(1.0 - dot(back, a)) * 26000.0) * 6.0;
		a = normalize(vec3(0.0, 3.7, 0.0) - at);
		col += vec3(1.0, 0.04, 0.02) * lamp_beacon * lamp_dark * (exp(-(1.0 - dot(back, a)) * 9000.0) * 5.0 + 0.012);
		col += vec3(0.85, 0.9, 1.0) * lamp_strobe * lamp_dark * 0.03;
	}
	// rain and dirt on the outer face scatter the daylight
	float dirt = 0.012 + 0.03 * smoothstep(0.5, 0.9, noise(vec2(UV.x * 7.0, UV.y * 0.5))) + 0.05 * runs;
	ALBEDO = vec3(0.35) * dirt * 4.0 * outside;
	EMISSION = col;
	ROUGHNESS = 0.06;
	SPECULAR = 0.0;
	METALLIC = 0.0;
	AO = sky_sun.a;
	NORMAL = normalize((VIEW_MATRIX * vec4(bent, 0.0)).xyz);
	sun_seen = dot(sky_sun.rgb, when);
}
void light() {
	float shade = LIGHT_IS_DIRECTIONAL ? sun_seen : 1.0;
	float nl = max(dot(NORMAL, LIGHT), 0.0);
	DIFFUSE_LIGHT += nl * ATTENUATION * shade * LIGHT_COLOR / PI;
	vec3 h = normalize(LIGHT + VIEW);
	float nh = max(dot(NORMAL, h), 0.0);
	SPECULAR_LIGHT += pow(nh, 5200.0) * 14.0 * nl * shade * ATTENUATION * LIGHT_COLOR * 0.1;
}
"""

const TUNNEL := """
shader_type spatial;
render_mode cull_back;
//COMMON
uniform samplerCube seen_past : filter_linear_mipmap;     // the view from the flight deck without our own bridge
uniform samplerCube seen_here : filter_linear_mipmap;
varying vec3 at;
varying vec3 facing;
varying flat vec3 own;
varying vec4 sky_sun;
varying vec4 lamps;
varying float sun_seen;
void vertex() {
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	facing = normalize(mat3(MODEL_MATRIX) * NORMAL);
	own = CUSTOM1.rgb;
	sky_sun = COLOR;
	lamps = CUSTOM0;
}
void fragment() {
	vec3 n = normalize(facing);
	vec3 t = normalize(cross(vec3(0.0, 1.0, 0.0), n));
	vec3 b = cross(n, t);
	vec3 rd = normalize(at - CAMERA_POSITION_WORLD);
	bool cab = own.g > 0.8;
	float soak = wet * smoothstep(0.04, 0.5, lamps.a);
	vec2 tilt = (vec2(noise(UV * 2.2 + own.r * 60.0), noise(UV * 2.2 + 9.0 + own.r * 40.0)) - 0.5) * 0.016;
	float runs = 0.0;
	if (soak > 0.01) {
		vec2 q = vec2(UV.x * 34.0 + noise(vec2(UV.x * 9.0, UV.y * 3.0)) * 1.4, UV.y * 2.2 + now * 1.6 * raining);
		runs = smoothstep(0.52, 0.82, noise(q)) * soak;
		tilt.x += (noise(q + vec2(0.35, 0.0)) - noise(q - vec2(0.35, 0.0))) * 0.12 * soak;
	}
	vec3 bent = normalize(n + t * tilt.x + b * tilt.y);
	float cosine = clamp(dot(-rd, bent), 0.0, 1.0);
	float fres = 0.08 + 0.92 * pow(1.0 - cosine, 5.0);
	// ---- through this side, across the walkway, and out through the other
	float wide = cab ? 3.2 : own.b * 4.0 - 0.1;
	float tall = 2.55;
	vec3 r = vec3(dot(rd, t), dot(rd, b), -dot(rd, n));
	float t_side = wide / max(r.z, 0.02);
	float y = UV.y;
	float t_up = (r.y > 0.0 ? tall - y : -y) / (abs(r.y) < 0.0005 ? 0.0005 : r.y);
	vec3 green = vec3(0.56, 0.70, 0.66);
	vec3 beyond;
	float day = sky_sun.a * outside * (1.0 - night * 0.9);
	if (t_side < t_up) {
		vec2 q = vec2(UV.x + r.x * t_side, y + r.y * t_side);
		float step_ = 1.4;
		float s = q.x / step_;
		float post = seam(s, 0.045);
		float zig = abs(fract(s * 0.5) * 2.0 - 1.0) * tall;
		float brace = 1.0 - smoothstep(0.03, 0.03 + fwidth(q.y) + 0.004, abs(q.y - zig) * 0.5);
		float rails = 1.0 - smoothstep(0.03, 0.045, abs(q.y - 1.0));
		float edge = max(1.0 - smoothstep(0.10, 0.13, q.y), smoothstep(tall - 0.14, tall - 0.11, q.y));
		float bars = clamp(post + brace + rails + edge, 0.0, 1.0);
		beyond = textureLod(seen_past, rd, 0.6 + 2.0 * runs).rgb * green;
		beyond = mix(beyond, (sky_low * 0.10 * day + inside_lamp(q.y, tall)) * vec3(0.5), cab ? 1.0 : bars);
	} else if (r.y > 0.0) {
		vec2 q = vec2(UV.x + r.x * t_up, r.z * t_up / wide);
		float lamp = smoothstep(0.10, 0.07, abs(q.y - 0.5)) * step(0.35, fract(q.x / 2.6));
		beyond = vec3(0.32) * (0.10 * day * sky_low + 0.05) + vec3(1.0, 0.92, 0.78) * lamp * mix(0.35, 1.6, night);
	} else {
		beyond = vec3(0.055, 0.060, 0.070) * (sky_low * 0.9 * day + inside_lamp(0.0, tall) * 2.5);
	}
	vec3 image = textureLod(seen_here, reflect(rd, bent), 0.8 + 2.0 * runs + soak).rgb;
	if ((CAMERA_VISIBLE_LAYERS & FULL) == 0u) { image = sky_low * 0.6; beyond = sky_low * 0.10 * green * (1.0 - 0.8 * night) + vec3(0.10, 0.09, 0.07) * night; }
	float dirt = 0.03 + 0.05 * smoothstep(0.4, 0.9, noise(vec2(UV.x * 6.0, UV.y * 1.2))) + 0.06 * smoothstep(0.35, 0.0, UV.y) + 0.06 * runs;
	EMISSION = beyond * green * (1.0 - fres) + image * fres + dirt * lamps.rgb * lamps.rgb * 8.0 * 0.048 * night;
	ALBEDO = vec3(0.5) * dirt * outside;
	ROUGHNESS = 0.08;
	SPECULAR = 0.0;
	AO = sky_sun.a;
	NORMAL = normalize((VIEW_MATRIX * vec4(bent, 0.0)).xyz);
	sun_seen = dot(sky_sun.rgb, when);
}
void light() {
	float shade = LIGHT_IS_DIRECTIONAL ? sun_seen : 1.0;
	float nl = max(dot(NORMAL, LIGHT), 0.0);
	DIFFUSE_LIGHT += nl * ATTENUATION * shade * LIGHT_COLOR / PI;
	vec3 h = normalize(LIGHT + VIEW);
	SPECULAR_LIGHT += pow(max(dot(NORMAL, h), 0.0), 4200.0) * 1.3 * nl * shade * ATTENUATION * LIGHT_COLOR;
}
"""

const TREES := """
shader_type spatial;
render_mode cull_disabled, shadows_disabled;
//COMMON
uniform sampler2D leaves : source_color, filter_linear_mipmap, repeat_disable;
uniform float sway = 0.3;
varying flat float part;
varying float height;
varying vec3 out_of;
varying float shade_own;
void vertex() {
	part = INSTANCE_CUSTOM.x;
	shade_own = 0.75 + 0.45 * INSTANCE_CUSTOM.y;
	height = 1.0 - UV.y;
	vec3 root = MODEL_MATRIX[3].xyz;
	VERTEX.x += sin(now * 1.1 + root.x * 0.13) * 0.004 * height * height * sway;
	out_of = normalize(mat3(MODEL_MATRIX) * vec3((UV.x - 0.5) * 2.0, 0.55, 0.35));
	NORMAL = vec3(0.0, 1.0, 0.0);
}
void fragment() {
	vec4 c = texture(leaves, vec2((part + clamp(UV.x, 0.01, 0.99)) * 0.25, UV.y));
	ALPHA = clamp((c.a - 0.5) / max(fwidth(c.a), 0.0001) + 0.5, 0.0, 1.0);
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	NORMAL = normalize((VIEW_MATRIX * vec4(out_of, 0.0)).xyz);
	ALBEDO = mix(c.rgb, vec3(dot(c.rgb, vec3(0.3, 0.6, 0.1))), 0.35) * vec3(0.98, 0.92, 0.95) * shade_own * 0.62 * outside * (0.40 + 0.70 * height) * (1.0 - 0.25 * wet);
	ROUGHNESS = 1.0;
	SPECULAR = 0.1;
	EMISSION = c.rgb * vec3(0.045, 0.036, 0.025) * night * height;
}
"""

const AD := """
shader_type spatial;
render_mode cull_back;
uniform sampler2D picture : source_color, filter_linear_mipmap_anisotropic;
uniform vec3 when = vec3(0.0, 0.0, 1.0);
uniform float outside = 1.0;
uniform float night = 0.0;
uniform float wet = 0.0;
uniform float raining = 0.0;
uniform float now = 0.0;
uniform vec3 sky_low : source_color = vec3(0.6);
uniform vec3 sky_high : source_color = vec3(0.3);
void fragment() {
	vec3 c = texture(picture, UV).rgb;
	ALBEDO = c * outside * 0.85;
	ROUGHNESS = mix(0.38, 0.14, wet);
	// lit from inside the tunnel after dark, as printed film on glass is
	EMISSION = c * night * 0.30;
}
"""


static func code(name: String) -> String:
	var text: String = {"solid": SOLID, "ground": GROUND, "pane": PANE, "tunnel": TUNNEL, "trees": TREES}[name]
	text = text.replace("//COMMON", COMMON + ("""
vec3 inside_lamp(float y, float tall) { return vec3(1.0, 0.92, 0.78) * mix(0.03, 0.16, night) * (0.5 + 0.5 * y / tall); }
""" if name == "tunnel" else ""))
	return text.replace("//LIT", LIT)
