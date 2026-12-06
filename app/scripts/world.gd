extends Node3D
## Daylight, sky, a simple parking apron (still a stand-in scene) and the rendering quality levels.

const CabinRain := preload("res://scripts/cabin_rain.gd")
const Daylight := preload("res://scripts/daylight.gd")
const Upscale := preload("res://scripts/upscale.gd")
const Ljubljana := preload("res://scripts/ljubljana.gd")
const APRON_ALBEDO := 0.2
# how much of the old fixed all-round light is kept, and how much follows what comes in at the windows
const FILL_SHARE := 0.36
const FILL_FROM_OUTSIDE := 0.1
const QUALITY := ["High", "Balanced", "Fast"]
const SKY := """
shader_type sky;
render_mode use_half_res_pass;

uniform vec3 zenith : source_color;
uniform vec3 horizon : source_color;
uniform vec3 sunward : source_color;     // the colour the horizon takes on under the sun
uniform vec3 cloud_lit : source_color;
uniform vec3 cloud_shade : source_color;
uniform vec3 hills_far : source_color;
uniform vec3 hills_near : source_color;
uniform vec3 land : source_color;
uniform float cover = 0.5;
uniform float stars = 0.0;
uniform float disc = 6.0;
uniform float overcast = 0.0;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
float fbm(vec2 p) {
	float v = 0.0; float a = 0.5;
	for (int k = 0; k < 5; k++) { v += a * noise(p); p = p * 2.03 + vec2(1.7, 9.2); a *= 0.5; }
	return v;
}
// cumulus: a warped field of rounded, cauliflower-edged heaps
float heaps(vec2 p) {
	vec2 q = p + 0.32 * vec2(fbm(p * 0.7 + 3.1), fbm(p * 0.7 + 7.7));
	float v = 0.0; float a = 0.55;
	for (int k = 0; k < 6; k++) {
		float n = noise(q);
		v += a * mix(n, 1.0 - abs(n * 2.0 - 1.0), 0.6);
		q = q * 2.07 + vec2(1.7, 9.2);
		a *= 0.47;
	}
	return v;
}
float ridged(vec2 p) {
	float v = 0.0; float a = 0.5;
	for (int k = 0; k < 5; k++) { v += a * (1.0 - abs(noise(p) * 2.0 - 1.0)); p = p * 2.1 + vec2(3.1, 1.3); a *= 0.5; }
	return v;
}

// the clouds in one direction: colour and how much of the sky behind they hide
vec4 clouds(vec3 d, vec3 toward, vec3 low) {
	if (d.y < -0.02) return vec4(0.0);
	float s = max(dot(d, toward), 0.0);
	float h = max(d.y, 0.0);
	// a flat layer seen in perspective: heaps shrink and crowd towards the horizon
	vec2 p = d.xz / (h + 0.05) * 2.3;
	float shape = heaps(p);
	float edge0 = 0.80 - cover * 0.40;
	float dens = smoothstep(edge0, edge0 + 0.07, shape);
	// light through the cloud from the sun's side: a few steps towards the sun
	vec2 sun2 = normalize(toward.xz + 0.0001) * 0.12;
	float depth = 0.0;
	for (int k = 1; k <= 3; k++) {
		depth += smoothstep(edge0, edge0 + 0.25, heaps(p + sun2 * float(k)));
	}
	float high_sun = smoothstep(0.05, 0.5, toward.y);
	float shadow = exp(-depth * (0.25 + 0.65 * high_sun));
	float thick = smoothstep(edge0 + 0.02, edge0 + 0.22, shape);    // seen from below, thick heaps have dark bases
	// the billows' own relief: each bulge lit on its sun side
	float relief = heaps(p * 2.6 + 11.0) - heaps(p * 2.6 + 11.0 + sun2 * 0.6);
	// with a low sun the clouds are lit from the side and below: no dark bases then
	float lit = shadow * (1.0 - 0.72 * thick * high_sun - 0.2 * thick) + 0.3 * (1.0 - dens) + relief * 0.9;
	vec3 col = mix(cloud_shade * 0.85, cloud_lit, clamp(lit, 0.0, 1.0));
	col += zenith * 0.12;
	// thin edges near the sun glow: light scattered forwards through them
	float phase = 0.08 * (1.0 - 0.36) / pow(1.0 + 0.36 - 1.2 * s, 1.5);
	col += cloud_lit * phase * (1.0 - thick) * 2.2 * (1.0 - overcast);
	// far clouds sink into the haze
	col = mix(col, low, (1.0 - smoothstep(0.0, 0.25, h)) * 0.7);
	float a = dens * smoothstep(0.015, 0.11, d.y) * 0.97;
	// high cirrus: fine streaks, stretched along the wind
	vec2 c = d.xz / (h + 0.12) * 0.35;
	c = vec2(c.x * 0.94 + c.y * 0.34, -c.x * 0.34 + c.y * 0.94);
	float wisp = smoothstep(0.6, 0.85, fbm(vec2(c.x * 5.0, c.y * 0.8) + fbm(c * 2.0)));
	wisp *= (1.0 - overcast) * smoothstep(0.03, 0.25, d.y) * 0.28 * (0.3 + 0.7 * smoothstep(0.1, 0.6, cover));
	vec3 cirrus = mix(low, cloud_lit, 0.85);
	col = mix(cirrus, col, clamp(a / max(a + wisp * (1.0 - a), 0.001), 0.0, 1.0));
	a = a + wisp * (1.0 - a);
	// an overcast deck: lumpy grey undersides, lighter where it thins
	if (overcast > 0.0) {
		float lump = fbm(p * 0.45 + 2.0) * 0.6 + fbm(p * 1.7) * 0.4;
		vec3 deck = mix(cloud_shade, cloud_lit, 0.2 + 0.45 * lump);
		deck = mix(deck, low, (1.0 - smoothstep(0.0, 0.3, h)) * 0.5);
		float o = overcast * smoothstep(-0.02, 0.05, d.y);
		col = mix(col, deck, o * (1.0 - a * 0.5));
		a = max(a, o);
	}
	return vec4(col, a);
}

void sky() {
	vec3 d = EYEDIR;
	float up = max(d.y, 0.0);
	vec3 toward = LIGHT0_ENABLED ? LIGHT0_DIRECTION : vec3(0.0, 1.0, 0.0);
	float s = max(dot(d, toward), 0.0);
	float round_sun = max(dot(normalize(d.xz + 0.0001), normalize(toward.xz + 0.0001)), 0.0);
	vec3 low = mix(horizon, sunward, pow(round_sun, 3.0));
	if (AT_HALF_RES_PASS) {
		// the clouds are worked out at half resolution, which they do not need more than
		vec4 c = clouds(d, toward, low);
		COLOR = c.rgb;
		ALPHA = c.a;
	} else {
		vec3 col = mix(low, zenith, pow(up, 0.5));
		if (stars > 0.0 && d.y > 0.0) {
			vec2 cell = floor(vec2(atan(d.x, d.z) * 260.0, d.y * 260.0));
			col += vec3(step(0.9965, hash(cell)) * stars * (0.35 + 0.65 * hash(cell + 7.0)) * smoothstep(0.03, 0.25, d.y));
		}
		vec4 cl = AT_CUBEMAP_PASS ? clouds(d, toward, low) : HALF_RES_COLOR;
		col = mix(col, cl.rgb, cl.a);
		if (LIGHT0_ENABLED) {
			col += LIGHT0_COLOR * (1.0 - overcast) * (pow(s, 1400.0) * disc * (1.0 - cl.a * 0.85)
					+ pow(s, 14.0) * 0.16 * min(disc, 2.0) * (1.0 - cl.a * 0.4));
		}
		float az = atan(d.x, d.z);
		float north = smoothstep(-0.55, 0.55, cos(az));       // the Kamnik Alps and Karavanke stand to the north, beyond the terminal
		float peaks = ridged(vec2(az * 5.0, 5.0));
		float far_ridge = 0.02 + 0.03 * fbm(vec2(az * 4.0, 3.0)) + north * (0.02 + 0.035 * fbm(vec2(az * 2.5, 9.0)) + 0.1 * peaks * peaks * peaks);
		float near_ridge = 0.008 + 0.022 * fbm(vec2(az * 9.0, 11.0));
		if (d.y < far_ridge) {
			// rock faces lit on the sun's side, with gullies
			float face = ridged(vec2(az * 90.0, d.y * 140.0));
			vec3 rock = mix(hills_far * 0.5, hills_far * 0.95, face);
			// forest on the lower slopes, haze over all of it
			rock = mix(hills_near * 1.3, rock, smoothstep(0.02, 0.05, d.y));
			col = mix(rock, low, 0.22);
			// snow on the high ground, lying in the gullies, broken by rock
			float snow = north * smoothstep(0.065, 0.1, far_ridge) * smoothstep(far_ridge - 0.032, far_ridge - 0.006, d.y);
			snow *= smoothstep(0.5, 0.66, fbm(vec2(az * 70.0, d.y * 260.0)) * 0.6 + face * 0.5);
			col = mix(col, mix(cloud_shade, cloud_lit, 0.8) * 0.97, snow);
		}
		if (d.y < near_ridge) col = hills_near * (1.0 + 0.4 * noise(vec2(az * 180.0, d.y * 600.0)));
		if (d.y < 0.0) col = mix(land, land * 0.62, clamp(-d.y * 3.0, 0.0, 1.0));
		COLOR = col;
	}
}
"""
## The L key goes round these; the trainer opens in the golden hour.
const TIMES := [
	{"name": "golden hour", "sun": Vector3(-16, -123, 0), "colour": Color(1.0, 0.69, 0.39), "energy": 5.0, "outside": 0.42, "overhead": 0.16,
		"ambient": 0.58, "exposure": 1.08, "bounce": 1.5, "fill": 0.11, "fill_colour": Color(0.78, 0.82, 1.0),
		"probe": 0.65, "glow": 0.5, "contrast": 1.07, "screens": 1.0, "glass": 72.0, "night": 0.0,
		"sky": {"zenith": Color(0.15, 0.24, 0.42), "horizon": Color(0.58, 0.52, 0.52), "sunward": Color(1.0, 0.62, 0.30),
			"cloud_lit": Color(1.0, 0.73, 0.48), "cloud_shade": Color(0.27, 0.24, 0.29), "hills_far": Color(0.32, 0.29, 0.36),
			"hills_near": Color(0.12, 0.11, 0.10), "land": Color(0.22, 0.17, 0.13), "cover": 0.74, "stars": 0.0, "disc": 9.0}},
	{"name": "dusk", "sun": Vector3(-5, -128, 0), "colour": Color(1.0, 0.43, 0.22), "energy": 1.9, "outside": 0.5, "overhead": 0.12,
		"ambient": 0.75, "exposure": 1.25, "bounce": 1.35, "fill": 0.09, "fill_colour": Color(0.65, 0.72, 1.0),
		"probe": 0.6, "glow": 0.65, "contrast": 1.05, "screens": 0.9, "glass": 52.0, "night": 0.45,
		"sky": {"zenith": Color(0.05, 0.08, 0.20), "horizon": Color(0.25, 0.20, 0.34), "sunward": Color(0.95, 0.36, 0.16),
			"cloud_lit": Color(0.86, 0.38, 0.26), "cloud_shade": Color(0.10, 0.09, 0.17), "hills_far": Color(0.10, 0.09, 0.17),
			"hills_near": Color(0.035, 0.035, 0.05), "land": Color(0.07, 0.06, 0.07), "cover": 0.58, "stars": 0.15, "disc": 6.0}},
	# after dark the strongest light from outside is the apron's own floodlighting
	{"name": "night", "sun": Vector3(-30, -138, 0), "colour": Color(1.0, 0.76, 0.52), "energy": 0.32, "outside": 0.55, "overhead": 0.035,
		"ambient": 1.6, "exposure": 1.55, "bounce": 1.3, "fill": 0.075, "fill_colour": Color(0.62, 0.70, 1.0),
		"probe": 0.8, "glow": 0.6, "contrast": 1.0, "screens": 0.68, "glass": 30.0, "night": 1.0,
		"sky": {"zenith": Color(0.004, 0.007, 0.018), "horizon": Color(0.035, 0.040, 0.065), "sunward": Color(0.045, 0.050, 0.085),
			"cloud_lit": Color(0.055, 0.058, 0.082), "cloud_shade": Color(0.012, 0.014, 0.025), "hills_far": Color(0.014, 0.017, 0.030),
			"hills_near": Color(0.005, 0.006, 0.009), "land": Color(0.012, 0.012, 0.014), "cover": 0.4, "stars": 0.9, "disc": 0.0}},
	{"name": "day", "sun": Vector3(-33, 38, 0), "colour": Color(1.0, 0.95, 0.86), "energy": 1.85, "outside": 1.0, "overhead": 0.05,
		"ambient": 0.9, "exposure": 1.3, "bounce": 1.9, "fill": 0.28, "fill_colour": Color(0.92, 0.95, 1.0),
		"probe": 0.85, "glow": 0.3, "contrast": 1.0, "screens": 1.0, "glass": 92.0, "night": 0.0,
		"sky": {"zenith": Color(0.17, 0.34, 0.62), "horizon": Color(0.62, 0.70, 0.79), "sunward": Color(0.70, 0.75, 0.80),
			"cloud_lit": Color(0.95, 0.95, 0.96), "cloud_shade": Color(0.70, 0.73, 0.79), "hills_far": Color(0.43, 0.50, 0.60),
			"hills_near": Color(0.19, 0.24, 0.22), "land": Color(0.30, 0.31, 0.30), "cover": 0.45, "stars": 0.0, "disc": 6.0}},
]
## The W key goes round these. "cover" below zero keeps the time of day's own scattered cloud.
## sun: how much of the sunlight gets through; grey: how far the sky loses its colour; light: its brightness;
## rain: millimetres an hour; sight: how far one can see in it, in metres.
const WEATHER := [
	{"name": "clear sky", "cover": 0.05, "sun": 1.1, "grey": 0.0, "light": 1.0, "overcast": 0.0, "soft": 1.0,
		"rain": 0.0, "sight": 0.0},
	{"name": "scattered cloud", "cover": -1.0, "sun": 1.0, "grey": 0.0, "light": 1.0, "overcast": 0.0, "soft": 1.3,
		"rain": 0.0, "sight": 0.0},
	{"name": "broken cloud", "cover": 0.9, "sun": 0.5, "grey": 0.45, "light": 0.9, "overcast": 0.3, "soft": 2.4,
		"rain": 0.0, "sight": 0.0},
	{"name": "overcast", "cover": 1.0, "sun": 0.04, "grey": 0.85, "light": 0.82, "overcast": 1.0, "soft": 4.0,
		"rain": 0.0, "sight": 0.0},
	{"name": "light rain", "cover": 1.0, "sun": 0.03, "grey": 0.9, "light": 0.74, "overcast": 1.0, "soft": 4.5,
		"rain": 1.5, "sight": 900.0},
	{"name": "rain", "cover": 1.0, "sun": 0.02, "grey": 0.94, "light": 0.64, "overcast": 1.0, "soft": 5.0,
		"rain": 6.0, "sight": 520.0},
	{"name": "heavy rain", "cover": 1.0, "sun": 0.01, "grey": 0.97, "light": 0.5, "overcast": 1.0, "soft": 5.0,
		"rain": 20.0, "sight": 260.0},
]
const APRON := """
shader_type spatial;
uniform float night = 0.0;
uniform float outside = 1.0;
uniform float wet = 0.0;        // 0 dry concrete, 1 standing water
uniform float raining = 0.0;
// the aircraft's own lights
uniform float lamp_nose = 0.0;          // 1 taxi, 2 take-off
uniform float lamp_turnoff = 0.0;
uniform vec2 lamp_landing = vec2(0.0);
uniform float lamp_wing = 0.0;
uniform float lamp_beacon = 0.0;
uniform float lamp_strobe = 0.0;
uniform float lamp_dark = 1.0;
varying vec3 at;

// light on the ground from a lamp at "from" pointed "toward"; "narrow" and "wide" are cosines of the beam's edges
float beam(vec3 from, vec3 toward, float narrow, float wide) {
	vec3 v = vec3(at.x, -3.4, at.z) - from;
	float d = length(v);
	vec3 n = v / d;
	return smoothstep(wide, narrow, dot(n, normalize(toward))) * (0.2 + 1.6 * sqrt(max(-n.y, 0.0))) / (1.0 + d * d * 0.0011);
}

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

void vertex() { at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }

void fragment() {
	vec2 slab = at.xz / 7.5;
	float tone = 0.18 + 0.05 * hash(floor(slab)) + 0.06 * noise(at.xz * 0.6) + 0.05 * noise(at.xz * 7.0);
	tone -= 0.07 * smoothstep(0.62, 0.9, noise(at.xz * 0.17 + 4.0));
	vec2 edge = abs(fract(slab) - 0.5);
	float joint = step(0.4975, max(edge.x, edge.y));
	vec3 col = vec3(tone, tone, tone * 0.97) * (1.0 - 0.45 * joint);
	float lead = step(abs(at.x), 0.09) * step(at.z, 48.0);
	float stop = step(abs(at.z - 14.0), 0.12) * step(abs(at.x), 2.2);
	float lane = step(abs(abs(at.x) - 24.0), 0.08);
	// wear: oil and hydraulic stains where aircraft stand, rubber where nose wheels turn onto the lead-in lines,
	// and the odd spill on the open apron
	float stain = 0.0;
	for (int k = 0; k < 3; k++) {
		vec2 o = (at.xz - vec2(float(k - 1) * 48.0, 8.0)) * vec2(0.5, 0.22);
		stain += exp(-dot(o, o)) * (0.5 + 0.7 * noise(at.xz * 1.4 + float(k) * 7.0));
		vec2 e = (vec2(abs(at.x - float(k - 1) * 48.0) - 5.7, at.z - 1.5)) * vec2(0.7, 0.45);
		stain += 0.6 * exp(-dot(e, e)) * noise(at.xz * 2.1);
	}
	stain += smoothstep(0.66, 0.9, noise(at.xz * 0.55 + 31.0)) * smoothstep(0.4, 0.8, noise(at.xz * 3.0)) * 0.6;
	float tyre = 0.0;
	for (int k = 0; k < 3; k++) {
		float x = at.x - float(k - 1) * 48.0;
		tyre += (step(abs(abs(x) - 0.45), 0.16) * step(at.z, 40.0) * step(0.0, at.z)) * (0.4 + 0.6 * noise(at.xz * vec2(9.0, 0.6)));
	}
	col *= 1.0 - 0.42 * clamp(stain, 0.0, 1.0) - 0.2 * clamp(tyre, 0.0, 1.0);
	col = mix(col, vec3(0.78, 0.58, 0.05), max(lead, stop));
	col = mix(col, vec3(0.8, 0.8, 0.78), lane);
	// water darkens the concrete and lies in its low places, where it mirrors the lights
	float puddle = smoothstep(0.44, 0.74, noise(at.xz * 0.23 + 11.0) * 0.65 + noise(at.xz * 1.1) * 0.3
			+ noise(at.xz * 4.7) * 0.08 + joint * 0.2);
	ALBEDO = col * outside * mix(1.0, mix(0.55, 0.40, puddle), wet);
	ROUGHNESS = mix(0.92, mix(0.32, 0.03, puddle), wet);
	SPECULAR = mix(0.5, 0.65, wet);
	// rings where drops strike the water
	if (raining > 0.0 && puddle > 0.1) {
		vec2 cell = floor(at.xz * 2.2);
		float when = TIME * (0.9 + 0.4 * hash(cell)) + hash(cell + 3.0);
		vec2 from = (cell + 0.2 + 0.6 * vec2(hash(cell + floor(when)), hash(cell + floor(when) + 9.0))) / 2.2;
		vec2 off = at.xz - from;
		float far = length(off);
		float age = fract(when);
		float ring = sin((far - age * 0.2) * 190.0) * smoothstep(0.035, 0.0, abs(far - age * 0.2)) * (1.0 - age);
		vec2 slope = off / max(far, 0.001) * ring * 0.35 * puddle * wet;
		NORMAL = normalize((VIEW_MATRIX * vec4(normalize(vec3(-slope.x, 1.0, -slope.y)), 0.0)).xyz);
	}
	// pools of light under the floodlight masts
	float pool = 0.0;
	float masts[4] = {-70.0, -28.0, 34.0, 78.0};
	for (int k = 0; k < 4; k++) {
		vec2 off = at.xz - vec2(masts[k], 46.0);
		pool += exp(-dot(off, off) / 900.0);
	}
	vec2 here = at.xz - vec2(0.0, 18.0);
	pool += 0.35 * exp(-dot(here, here) / 500.0);
	// standing water mirrors light away instead of scattering it back
	float scatter = mix(1.0, mix(0.42, 0.16, puddle), wet);
	vec3 own = vec3(0.0);
	vec3 white = vec3(1.0, 0.93, 0.82);
	vec3 gear = vec3(0.0, -2.0, 9.5);
	if (lamp_nose > 0.0) {
		float far_beam = lamp_nose > 1.5 ? beam(gear, vec3(0.0, -0.06, 1.0), 0.997, 0.955) * 2.4
				: beam(gear, vec3(0.0, -0.11, 1.0), 0.985, 0.88) * 1.35;
		own += white * far_beam;
	}
	if (lamp_turnoff > 0.0) {
		own += white * (beam(gear, vec3(0.7, -0.13, 0.7), 0.975, 0.80) + beam(gear, vec3(-0.7, -0.13, 0.7), 0.975, 0.80));
	}
	own += white * 1.8 * (lamp_landing.x * beam(vec3(7.5, -1.4, -3.0), vec3(0.03, -0.045, 1.0), 0.997, 0.962)
			+ lamp_landing.y * beam(vec3(-7.5, -1.4, -3.0), vec3(-0.03, -0.045, 1.0), 0.997, 0.962));
	if (lamp_wing > 0.0) {
		own += white * 0.8 * (beam(vec3(2.1, 0.3, 2.0), vec3(0.8, -0.35, -0.5), 0.95, 0.7)
				+ beam(vec3(-2.1, 0.3, 2.0), vec3(-0.8, -0.35, -0.5), 0.95, 0.7));
	}
	if (lamp_beacon > 0.001) {
		vec2 off = at.xz - vec2(0.0, -4.0);
		own += vec3(1.0, 0.05, 0.02) * lamp_beacon * 2.2 / (1.0 + dot(off, off) * 0.006);
	}
	if (lamp_strobe > 0.001) {
		vec2 left = at.xz - vec2(17.0, -9.0);
		vec2 right = at.xz - vec2(-17.0, -9.0);
		own += vec3(0.85, 0.9, 1.0) * lamp_strobe * 3.0 * (1.0 / (1.0 + dot(left, left) * 0.008)
				+ 1.0 / (1.0 + dot(right, right) * 0.008));
	}
	EMISSION = col * (vec3(1.0, 0.72, 0.42) * pool * night * 0.55 + own * lamp_dark * 0.5) * scatter;
	// after dark the lit windows and the floodlight heads stand in the water, drawn out towards the viewer
	if (wet > 0.0 && night > 0.01) {
		vec3 view = normalize(at - CAMERA_POSITION_WORLD);
		float ripple = noise(at.xz * vec2(3.1, 1.3)) - 0.5;
		float shake = noise(at.xz * vec2(1.7, 0.55) + 5.0) - 0.5;
		vec3 back = normalize(vec3(view.x + ripple * 0.012, -view.y + shake * mix(0.07, 0.025, puddle), view.z));
		float mirror = (0.03 + 0.97 * pow(1.0 - clamp(back.y, 0.0, 1.0), 5.0)) * mix(0.35, 1.0, puddle) * wet * night;
		vec3 seen = vec3(0.0);
		if (back.z > 0.05) {
			vec3 hit = at + back * ((66.0 - at.z) / back.z);
			float band = max(smoothstep(-3.0, -2.4, hit.y) * smoothstep(1.4, 0.8, hit.y),
					smoothstep(1.9, 2.5, hit.y) * smoothstep(11.0, 10.4, hit.y));
			float panes = smoothstep(0.03, 0.12, abs(fract(hit.x / 1.55 + 0.5) - 0.5));
			seen += vec3(1.0, 0.76, 0.44) * band * panes * step(-105.0, hit.x) * step(hit.x, 105.0) * 0.55;
			for (int k = 0; k < 4; k++) {
				vec3 head = vec3(masts[k], 26.2, 50.0);
				vec3 miss = head - at - back * max(dot(head - at, back), 0.0);
				seen += vec3(1.0, 0.82, 0.55) * 5.0 * exp(-(miss.x * miss.x + miss.z * miss.z) / 1.4 - miss.y * miss.y / 30.0);
			}
		}
		EMISSION += seen * mirror;
	}
}
"""

var environment := Environment.new()
var quality := 1
var time_of_day := 0
var weather := 1
var daylight: Daylight
var lamps: Node3D
var _now: Dictionary = {}
var _changes := 0
var _fill_energy := 0.0
var _look_up := 0.0
var _gi: VoxelGI
var _probe: ReflectionProbe
var upscale := Upscale.new()
var _fill: OmniLight3D
var _sun: DirectionalLight3D
var _sky: ShaderMaterial
var _apron: ShaderMaterial
var _lamps_outside: Array = []      # [material, colour, strength at night]
var _scenery: Array = []            # [material, its colour in plain daylight]
var _airport: Node3D


func _ready() -> void:
	_sky = ShaderMaterial.new()
	_sky.shader = _shader(SKY)
	var sky := Sky.new()
	sky.sky_material = _sky
	sky.radiance_size = Sky.RADIANCE_SIZE_256
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.tonemap_white = 5.0
	environment.ssao_radius = 0.07
	environment.ssao_intensity = 3.0
	environment.ssao_power = 1.6
	environment.ssao_light_affect = 0.2     # contact shading stays in the corners under direct lamp light too
	environment.ssil_radius = 0.35
	environment.ssil_intensity = 0.7
	environment.ssr_max_steps = 56
	environment.ssr_depth_tolerance = 0.04
	environment.glow_enabled = true
	environment.glow_bloom = 0.0
	environment.glow_hdr_threshold = 1.5
	var world := WorldEnvironment.new()
	world.environment = environment
	add_child(world)

	var sun := DirectionalLight3D.new()
	_sun = sun
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 6.0
	sun.directional_shadow_fade_start = 0.95
	sun.shadow_bias = 0.012
	sun.shadow_normal_bias = 0.6
	sun.shadow_blur = 1.3
	sun.shadow_caster_mask &= ~2       # breakers: far smaller than the sun's shadow map can draw
	add_child(sun)
	RenderingServer.directional_shadow_atlas_set_size(8192, false)
	RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_HIGH)
	_build_apron()
	set_time(time_of_day)


## Bounced light and reflections are measured once the cockpit is in place.
func light_the_cockpit(cockpit: Node3D) -> void:
	_gi = VoxelGI.new()
	_gi.size = Vector3(3.8, 2.8, 4.4)
	_gi.position = Vector3(0.0, 1.85, 10.9)
	_gi.subdiv = VoxelGI.SUBDIV_128
	add_child(_gi)
	var started := Time.get_ticks_msec()
	_gi.bake(cockpit, false)
	if _gi.data != null:
		_gi.data.interior = false
		_gi.data.use_two_bounces = true
		_gi.data.propagation = 0.75
		_gi.data.bias = 1.5
		_gi.data.normal_bias = 1.2
	print("bounce light measured in %.1f s, ok: %s" % [(Time.get_ticks_msec() - started) / 1000.0, _gi.data != null])

	var probe := ReflectionProbe.new()
	probe.position = Vector3(0.0, 1.9, 11.0)
	probe.size = Vector3(3.6, 2.6, 4.2)
	probe.box_projection = true
	probe.ambient_mode = ReflectionProbe.AMBIENT_DISABLED
	probe.update_mode = ReflectionProbe.UPDATE_ONCE
	probe.max_distance = 600.0
	probe.mesh_lod_threshold = 4.0     # reflections need far less detail than the direct view
	probe.cull_mask &= ~CabinRain.LAYER
	add_child(probe)
	_probe = probe
	# a soft fill, as the eye would see it: keeps the overhead and footwells readable in daylight
	var fill := OmniLight3D.new()
	fill.position = Vector3(0.0, 1.75, 10.85)
	fill.omni_range = 2.6
	# no highlight of its own: on the glossy displays it showed as a lamp behind the crew that does not exist
	fill.light_specular = 0.0
	fill.light_bake_mode = Light3D.BAKE_DISABLED
	add_child(fill)
	_fill = fill
	daylight = Daylight.new()
	add_child(daylight)
	daylight.setup(cockpit.panes())
	print("window panes found: %d" % daylight.panes.size())
	set_quality(quality)
	set_time(time_of_day)


func time_name() -> String:
	return TIMES[time_of_day]["name"]


func weather_name() -> String:
	return WEATHER[weather]["name"]


## The settings of the present time of day, as the weather leaves them.
func now() -> Dictionary:
	return _now if not _now.is_empty() else TIMES[time_of_day]


func set_weather(index: int) -> void:
	weather = posmod(index, WEATHER.size())
	set_time(time_of_day)


func _under_weather(t: Dictionary, sky_now: Dictionary) -> Dictionary:
	var out := t.duplicate(true)
	var night := float(t["night"])
	# after dark the strongest "sun" is the floodlighting, which no cloud stands in front of
	var through := lerpf(float(sky_now["sun"]), 1.0, night * night)
	out["energy"] = float(t["energy"]) * through
	out["glass"] = float(t["glass"]) * lerpf(1.0, float(sky_now["light"]) * lerpf(0.55, 1.0, minf(through, 1.0)), 1.0 - night)
	var sky: Dictionary = out["sky"]
	if float(sky_now["cover"]) >= 0.0:
		sky["cover"] = sky_now["cover"]
	# a closed sky is an even, bright grey with only a hint of the hour's colour
	var level := ((sky["horizon"] as Color).get_luminance() + (sky["cloud_lit"] as Color).get_luminance()) / 2.0 \
			* float(sky_now["light"])
	var flat := Color(level * 0.97, level * 0.99, level * 1.03)
	for key: String in ["zenith", "horizon", "sunward", "cloud_lit", "cloud_shade", "hills_far"]:
		var grey: float = sky_now["grey"]
		var to := flat
		if key == "cloud_shade":
			to = flat * 0.72
		elif key == "zenith":
			to = flat * 0.9
		elif key == "hills_far":
			to = flat * 0.62
		to.a = 1.0
		sky[key] = (sky[key] as Color).lerp(to, grey)
	sky["overcast"] = sky_now["overcast"]
	# a closed sky spreads the light it lets through: more of it comes from all round
	out["ambient"] = float(t["ambient"]) * (1.0 + 0.7 * float(sky_now["overcast"]) * (1.0 - night))
	sky["disc"] = float(sky["disc"])
	return out


## The apron's material, which the aircraft's own lights are drawn on.
func apron() -> ShaderMaterial:
	return _apron


## How hard it rains, in millimetres an hour.
func rain_rate() -> float:
	return WEATHER[weather]["rain"]


## The light outside that drops of water catch: its colour and its strength (about 1 by day).
func outside_light() -> Array:
	var t := now()
	var night: float = t["night"]
	var sky: Dictionary = t["sky"]
	var day := (sky["horizon"] as Color).lerp(sky["cloud_lit"], 0.5)
	# after dark the apron's floodlights are what the water catches
	return [day.lerp(Color(1.0, 0.72, 0.45), night), lerpf(1.0, 0.42, night)]


## Which way the sun (or the moon) is, from the aircraft.
func sun_toward() -> Vector3:
	return _sun.global_transform.basis.z.normalized()


func set_time(index: int) -> void:
	time_of_day = posmod(index, TIMES.size())
	_now = _under_weather(TIMES[time_of_day], WEATHER[weather])
	var t := now()
	_sun.shadow_blur = WEATHER[weather]["soft"]
	_sun.rotation_degrees = t["sun"]
	_sun.light_color = t["colour"]
	_sun.light_energy = t["energy"]
	for key: String in t["sky"]:
		_sky.set_shader_parameter(key, t["sky"][key])
	environment.ambient_light_energy = t["ambient"]
	environment.tonemap_exposure = t["exposure"]
	environment.glow_intensity = t["glow"]
	# rain veils the distance; the flight deck is far inside the clear part
	var air: Dictionary = WEATHER[weather]
	environment.fog_enabled = float(air["sight"]) > 0.0
	environment.fog_mode = Environment.FOG_MODE_DEPTH
	environment.fog_depth_begin = 20.0
	environment.fog_depth_end = maxf(air["sight"], 100.0)
	environment.fog_depth_curve = 0.7
	environment.fog_density = 0.9
	environment.fog_sky_affect = 0.25
	environment.fog_light_color = (t["sky"]["horizon"] as Color) * lerpf(1.0, 1.6, float(t["night"]))
	_apron.set_shader_parameter("wet", clampf(float(air["rain"]) / 3.0 + 0.35, 0.0, 1.0) if float(air["rain"]) > 0.0 else 0.0)
	_apron.set_shader_parameter("raining", 1.0 if float(air["rain"]) > 0.0 else 0.0)
	environment.adjustment_enabled = true
	environment.adjustment_contrast = t["contrast"]
	_apron.set_shader_parameter("night", t["night"])
	# the low sun is made strong for the flight deck; the scenery is toned down so that it does not glare
	_apron.set_shader_parameter("outside", t["outside"])
	for thing: Array in _scenery:
		(thing[0] as StandardMaterial3D).albedo_color = (thing[1] as Color) * float(t["outside"])
	if _airport != null:
		_airport.light(float(t["outside"]), float(t["night"]))
	for lamp: Array in _lamps_outside:
		var material: StandardMaterial3D = lamp[0]
		material.emission_energy_multiplier = lamp[2] * float(t["night"])
	if _gi != null and _gi.data != null:
		_gi.data.energy = t["bounce"]
	_light_inside(t)
	if _probe != null:
		_probe.intensity = t["probe"]
		retake_reflections()


## The lamps inside: their shadows follow the quality level, and the reflections follow them.
func add_lamps(added: Node3D) -> void:
	lamps = added
	lamps.reflections_stale = retake_reflections
	lamps.set_quality(quality)
	lamps.set_night(now()["night"])


## Reflections are only taken when asked: moving the probe a hair makes them be taken again.
func retake_reflections() -> void:
	_changes += 1
	if _probe != null:
		_probe.position = Vector3(0.0005 * (_changes % 8), 1.9, 11.0)


## The window lights, and the faint all-round light that takes its colour from them.
func _light_inside(t: Dictionary) -> void:
	if daylight == null:
		return
	var sun := Basis.from_euler((t["sun"] as Vector3) * (PI / 180.0)).z
	var sky: Dictionary = t["sky"]
	# what the apron throws back: its concrete lit by the sun and the open sky, and after dark by its floodlights
	var sunlight := (t["colour"] as Color).srgb_to_linear() * (float(t["energy"]) * maxf(sun.y, 0.0))
	var open_sky: Color = Daylight.sky_light(sky, sun, Vector3(0.0, 0.8, 0.6).normalized()) * float(t["ambient"])
	var ground: Color = (sunlight + open_sky) * (APRON_ALBEDO * float(t["outside"])) \
			+ Color(1.0, 0.48, 0.17) * (0.03 * float(t["night"]))
	daylight.set_night(t["night"])
	var incoming: Color = daylight.light(sky, sun, ground)
	var peak := maxf(maxf(incoming.r, incoming.g), maxf(incoming.b, 0.00001))
	# the eye partly takes the tint of the light for white, so the all-round light is only half as coloured
	var tint := Color(incoming.r / peak, incoming.g / peak, incoming.b / peak).linear_to_srgb()
	_fill.light_color = tint.lerp(Color.WHITE, 0.35)
	_fill_energy = float(t["fill"]) * FILL_SHARE + minf(incoming.get_luminance() * FILL_FROM_OUTSIDE, 0.12)
	_fill.light_energy = _fill_energy + _look_up * float(t["overhead"]) * FILL_SHARE


## The eye opens up when it looks into the shade overhead. "pitch" is how far up the view is tilted.
func adapt(pitch: float) -> void:
	var up := smoothstep(0.1, 0.6, pitch)
	# with the lamps on after dark the eye closes down again
	var lit: float = lamps.brightness * float(now()["night"]) if lamps != null else 0.0
	environment.tonemap_exposure = float(now()["exposure"]) * (1.0 + 0.7 * up * (1.0 - 0.7 * lit)) * (1.0 - 0.08 * lit)
	_look_up = up
	if _fill != null:
		_fill.light_energy = _fill_energy + up * float(now()["overhead"]) * FILL_SHARE


func set_quality(level: int) -> void:
	quality = level % QUALITY.size()
	var viewport := get_viewport()
	var metal := RenderingServer.get_current_rendering_driver_name() == "metal"
	# Nothing may be blended from one frame into the next: the displays change their picture without moving, so
	# temporal smoothing left the old figures trailing behind the new ones. Edges are smoothed within each frame.
	if metal:
		viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_METALFX_SPATIAL
		if upscale.get_parent() == null:
			add_child(upscale)
		upscale.start(quality)
	viewport.use_taa = false
	viewport.msaa_3d = [Viewport.MSAA_4X, Viewport.MSAA_2X, Viewport.MSAA_2X][quality]
	viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_SMAA
	viewport.texture_mipmap_bias = -0.6
	# room in the shadow maps for every lamp at once: the first quarters hold the larger, nearer shadows
	viewport.positional_shadow_atlas_size = [4096, 4096, 2048][quality]
	for q in 4:
		viewport.set_positional_shadow_atlas_quadrant_subdiv(q, Viewport.SHADOW_ATLAS_QUADRANT_SUBDIV_4 if q < 2
				else Viewport.SHADOW_ATLAS_QUADRANT_SUBDIV_16)
	if lamps != null:
		lamps.set_quality(quality)
	environment.ssao_enabled = quality < 2
	environment.ssil_enabled = false    # it gathers light from the previous frame, which trails on the displays
	environment.ssr_enabled = quality < 2
	if _gi != null:
		_gi.visible = quality < 2
	if daylight != null:
		daylight.set_shadows(quality < 2)


func _shader(code: String) -> Shader:
	var shader := Shader.new()
	shader.code = code
	return shader


func _build_apron() -> void:
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(3000, 3000)
	var concrete := ShaderMaterial.new()
	concrete.shader = _shader(APRON)
	plane.material = concrete
	_apron = concrete
	ground.mesh = plane
	ground.position.y = -3.4
	ground.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	ground.layers = 8
	add_child(ground)
	# Ljubljana's terminal, its stand and its apron furniture
	_airport = Ljubljana.new()
	add_child(_airport)
	_airport.build()


## Something outside that is lit up after dark.
func _glows(material: StandardMaterial3D, colour: Color, strength: float) -> void:
	material.emission_enabled = true
	material.emission = colour
	material.emission_energy_multiplier = 0.0
	_lamps_outside.append([material, colour, strength])


func _box(at: Vector3, size: Vector3, colour: Color, roughness: float, metallic: float) -> StandardMaterial3D:
	var box := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	var material := StandardMaterial3D.new()
	material.albedo_color = colour
	_scenery.append([material, colour])
	material.roughness = roughness
	material.metallic = metallic
	mesh.material = material
	box.mesh = mesh
	box.position = at
	box.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	box.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(box)
	return material
