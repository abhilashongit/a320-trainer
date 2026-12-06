extends Node3D
## Ljubljana Jože Pučnik Airport, as seen from stand 5 in front of the passenger terminal: the central glass
## hall with the airport's name in tall serif letters along its roof and "Ljubljana Airport" on the glass, the
## weathering-steel (Cor-ten) blocks either side, the louvred wings, glazed bridge links with their service
## stairs and yellow stand numbers, telescopic bridges carrying advertising wraps, the apron road with its BUS
## lane and parked vans, red-and-white floodlight masts with their platforms, the white control tower with
## its glass cab, a maintenance hangar and another A320 on the next stand. The Kamnik Alps rise behind the terminal (in the
## sky). Simple shapes and one shader per material keep it cheap to draw: nothing here casts a shadow.
## Model space: +x the captain's side, +z ahead of the nose; the ground is at y = -3.4.

const GROUND := -3.4
const FRONT := 66.0                    # the terminal's glass front, metres ahead of the cockpit
const DEPTH := 30.0
const WIDTH := 210.0
const HEIGHT := 17.0
const UPPER := 1.6                     # first floor level (5 m above the apron)
# the Cor-ten panels along the front: centre x, width
const PANELS := [[-80.0, 10.0], [-28.0, 12.0], [39.0, 12.0], [92.0, 8.0]]
# the central glass hall, carrying the name: its two ends in x
const HALL := [-22.0, 33.0]
const HALL_TOP := 12.6                 # roof edge of the hall, where the letters stand
# the passenger bridges: the user's glass jetway model (rotunda, two telescopic tunnels, cab on a wheel bogie),
# and the Revolut advertisement used with their permission for this personal trainer
const JETWAY := "res://models/jetway.glb"
const REVOLUT := ["image", "res://models/ad_revolut.jpg"]
const FLOOR := 0.89                    # the flight deck and cabin floor, so the forward left door's sill
const DOOR_X := 1.98                   # the fuselage side at the forward left door (captain's side)
const DOOR_Z := 8.0                    # the forward left door, just aft of the flight deck
# in the model: the cab's pivot along the tunnel, the cab's length to its bellows, the height of its floor
# above the ground, and the tunnels' pitch hinge on the rotunda
const CAB_PIVOT := 10.76
const CAB_LENGTH := 4.9
const CAB_FLOOR := 4.16
const HINGE := Vector3(2.1, 5.33, 0.0)
const APPROACH := Vector3(-0.55, 0.0, -0.83)   # the way the tunnels run, from the rotunda out to the cab
# advertising on the bridges' tunnels: invented local firms, not real brands
const ADS := [["BISTRA BANKA", "varčujte pametno", Color(0.05, 0.32, 0.55), Color(0.55, 0.85, 0.35)],
	["LIPA mobil", "5G po vsej Sloveniji", Color(0.42, 0.72, 0.18), Color(1.0, 1.0, 1.0)],
	["Gorska voda", "iz Kamniških Alp", Color(0.85, 0.92, 0.97), Color(0.05, 0.35, 0.65)]]
# floodlight masts: x, z (their pools of light are drawn on the apron)
const MASTS := [[-70.0, 50.0], [-28.0, 50.0], [34.0, 50.0], [78.0, 50.0]]

const FACADE := """
shader_type spatial;
render_mode cull_back;
uniform float outside = 1.0;
uniform float night = 0.0;
uniform float upper = 1.6;
uniform float top = 13.6;
uniform float front = 66.0;
varying vec3 at;
varying vec3 normal_w;
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
void vertex() { at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; normal_w = (MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz; }
void fragment() {
	// the roof and the ends: plain light cladding
	if (abs(normal_w.z) < 0.5) {
		float roof = step(0.5, normal_w.y);
		ALBEDO = mix(vec3(0.42, 0.43, 0.44), vec3(0.62, 0.63, 0.64), roof) * outside;
		ROUGHNESS = 0.8;
	} else {
		float x = at.x;
		float y = at.y;
		float pane = 1.55;
		float mull = step(fract(x / pane), 0.035) + step(0.965, fract(x / pane));
		float floors = step(abs(y - upper), 0.18) + step(abs(y - (upper + 4.6)), 0.09);
		vec2 cell = vec2(floor(x / pane), floor((y - upper) / 4.6));
		if (y < upper) {
			// the apron level: service doors and roller shutters under the canopy, darker glazing between
			float bay = fract(x / 9.3);
			float shutter = step(0.08, bay) * step(bay, 0.55) * step(y, upper - 1.4);
			vec3 ribs = vec3(0.40, 0.41, 0.41) * (0.85 + 0.15 * step(0.5, fract(y * 6.0)));
			vec3 dark = vec3(0.07, 0.10, 0.11);
			vec3 col = mix(dark, ribs, shutter);
			col = mix(col, vec3(0.30, 0.31, 0.32), step(fract(x / 9.3), 0.025));
			ALBEDO = col * outside;
			ROUGHNESS = mix(0.12, 0.6, shutter);
			METALLIC = 0.2;
			float lit = (1.0 - shutter) * step(0.5, hash(cell + 7.0));
			EMISSION = vec3(1.0, 0.80, 0.55) * 0.22 * night * lit;
		} else if (y > top - 2.6) {
			// the louvred band along the top: grey aluminium slats over the dark glass
			float slat = smoothstep(0.35, 0.45, fract(y * 3.2)) * (1.0 - smoothstep(0.75, 0.85, fract(y * 3.2)));
			vec3 col = mix(vec3(0.06, 0.09, 0.10), vec3(0.58, 0.60, 0.61), slat);
			col = mix(col, vec3(0.35, 0.36, 0.37), mull);
			ALBEDO = col * outside;
			ROUGHNESS = mix(0.1, 0.45, slat);
			METALLIC = mix(0.3, 0.7, slat);
		} else {
			// the glass curtain wall: green-tinted, mirroring the sky, with slim grey mullions, and the hall
			// behind it seen through it with real depth (each bay is a room the view ray is followed into)
			float m = clamp(mull + floors, 0.0, 1.0);
			vec3 rd = normalize(at - CAMERA_POSITION_WORLD);
			vec3 room = vec3(0.0);
			float bay = pane * 8.0;
			float storey = 4.6;
			if (rd.z > 0.002) {
				vec3 q = vec3(fract(x / bay) * bay, fract((y - upper) / storey) * storey, 0.0);
				float tx = rd.x > 0.0 ? (bay - q.x) / rd.x : -q.x / min(rd.x, -0.0001);
				float ty = rd.y > 0.0 ? (storey - q.y) / rd.y : -q.y / min(rd.y, -0.0001);
				float deep = 9.0 + 6.0 * hash(cell * 0.125);
				float tz = deep / rd.z;
				float t = min(min(tx, ty), tz);
				vec3 hit = q + rd * t;
				vec2 bayid = vec2(floor(x / bay), cell.y);
				if (t == tz) {
					// the far wall: shop fronts, signs and people-height bands
					float band = step(0.9, hit.y) * step(hit.y, 3.0);
					room = mix(vec3(0.30, 0.30, 0.29), vec3(0.55, 0.45, 0.32) * (0.6 + 0.8 * hash(bayid + floor(hit.x / 3.0))), band);
				} else if (t == ty) {
					// a light ceiling with rows of lamps, a pale stone floor
					room = rd.y > 0.0 ? vec3(0.62, 0.62, 0.60) * (0.8 + 0.5 * step(0.8, fract(hit.z / 2.4))) : vec3(0.42, 0.40, 0.37);
				} else {
					room = vec3(0.36, 0.36, 0.35);
				}
				room *= 0.45 + 0.55 * exp(-t * 0.06);
			}
			vec3 tint = vec3(0.55, 0.74, 0.70);
			vec3 frame = vec3(0.42, 0.44, 0.45);
			ALBEDO = mix(vec3(0.012, 0.02, 0.02), frame * outside, m);
			ROUGHNESS = mix(0.03, 0.45, m);
			METALLIC = mix(0.0, 0.6, m);
			SPECULAR = mix(0.75, 0.5, m);
			// what is behind the glass is lit by its own lamps: dimmer than daylight, the brighter side at night
			float lamps = hash(cell + 3.0) < 0.15 ? 0.25 : 1.0;
			EMISSION = room * tint * (1.0 - m) * (0.13 * outside + 0.55 * night * lamps);
		}
	}
}
"""

const CORTEN := """
shader_type spatial;
uniform float outside = 1.0;
varying vec3 at;
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
void vertex() { at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	// weathering steel: warm orange-brown, darker streaks running down from the top, faint panel joints
	vec2 p = vec2(at.x + at.z, at.y);
	float streak = noise(vec2(p.x * 3.0, p.y * 0.15)) * 0.6 + noise(p * 1.7) * 0.4;
	float joint = step(0.985, fract(at.y / 3.0)) + step(0.99, fract((at.x + at.z) / 2.4));
	vec3 rust = mix(vec3(0.50, 0.21, 0.07), vec3(0.36, 0.14, 0.05), streak);
	rust = mix(rust, vec3(0.62, 0.30, 0.10), 0.25 * noise(p * 9.0));
	ALBEDO = rust * (1.0 - 0.35 * clamp(joint, 0.0, 1.0)) * outside;
	ROUGHNESS = 0.82;
}
"""

const BANDS := """
shader_type spatial;
uniform float outside = 1.0;
uniform float band = 3.0;
uniform vec3 one : source_color = vec3(0.75, 0.08, 0.06);
uniform vec3 two : source_color = vec3(0.85, 0.85, 0.83);
varying float height;
void vertex() { height = (MODEL_MATRIX * vec4(VERTEX, 1.0)).y; }
void fragment() {
	ALBEDO = mix(one, two, step(0.5, fract(height / band))) * outside;
	ROUGHNESS = 0.55;
}
"""

const TUBE := """
shader_type spatial;
uniform float outside = 1.0;
uniform float glazed = 0.0;   // 1: the fixed walkway, glass with a diagonal truss; 0: a ribbed steel tunnel
varying vec3 local;
void vertex() { local = VERTEX; }
void fragment() {
	float along = local.z;
	if (glazed > 0.5) {
		float truss = step(abs(fract((along + local.y * 1.6) / 3.2) - 0.5), 0.03)
				+ step(abs(fract((along - local.y * 1.6) / 3.2) - 0.5), 0.03);
		float rails = step(0.42, abs(local.y) / 1.6);
		float m = clamp(truss + rails, 0.0, 1.0);
		ALBEDO = mix(vec3(0.05, 0.08, 0.09), vec3(0.32, 0.34, 0.35), m) * outside;
		ROUGHNESS = mix(0.05, 0.5, m);
		SPECULAR = 0.9;
	} else {
		float rib = step(0.9, fract(along / 0.55));
		ALBEDO = vec3(0.72, 0.73, 0.73) * (1.0 - 0.18 * rib) * outside;
		ROUGHNESS = 0.6;
		METALLIC = 0.3;
	}
}
"""

var _materials: Array[ShaderMaterial] = []
var _plain: Array = []          # [StandardMaterial3D, colour]
var _lamps: Array = []          # [StandardMaterial3D, colour, strength]
var _signs: Array[Label3D] = []
var _jetway: Node3D                 # loaded once; each stand's copy shares its meshes and textures


func build() -> void:
	_terminal()
	_road()
	_vehicles()
	_stand_marks()
	for m: Array in MASTS:
		_mast(Vector3(m[0], GROUND, m[1]))
	# the stand's own bridge, parked clear of the nose, and the next stand's
	# our stand's bridge is docked at the forward left door; the next stand's at its A320's; stand 6 is empty
	_bridge(Vector3(17.0, UPPER, FRONT), Vector3(DOOR_X, FLOOR, DOOR_Z), true, "5", REVOLUT)
	_bridge(Vector3(-36.0, UPPER, FRONT), Vector3(-48.0 + DOOR_X, FLOOR, DOOR_Z), true, "4", ADS[1])
	_bridge(Vector3(68.0, UPPER, FRONT), Vector3(55.0, FLOOR, 16.0), false, "6", ADS[2])
	_tower(Vector3(26.0, GROUND, 112.0))
	_hangar(Vector3(-190.0, GROUND, 110.0))
	_airliner(Vector3(-48.0, 0.9, 14.5))
	light(1.0, 0.0)


## Daylight and darkness, from the world's time of day.
func light(outside: float, night: float) -> void:
	for m: ShaderMaterial in _materials:
		m.set_shader_parameter("outside", outside)
		if m.shader.code.contains("uniform float night"):
			m.set_shader_parameter("night", night)
	for p: Array in _plain:
		(p[0] as StandardMaterial3D).albedo_color = (p[1] as Color) * outside
	for lamp: Array in _lamps:
		(lamp[0] as StandardMaterial3D).emission_energy_multiplier = lamp[2] * night
	for s: Label3D in _signs:
		s.modulate = Color(1, 1, 1) * clampf(outside * 1.4 + night, 0.5, 1.0)


func _shader(code: String) -> ShaderMaterial:
	var shader := Shader.new()
	shader.code = code
	var m := ShaderMaterial.new()
	m.shader = shader
	_materials.append(m)
	return m


func _mesh(mesh: Mesh, at: Transform3D, material: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = material
	mi.transform = at
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	add_child(mi)
	return mi


func _box(centre: Vector3, size: Vector3, material: Material, turn := Basis()) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	return _mesh(mesh, Transform3D(turn, centre), material)


func _plain_material(colour: Color, roughness := 0.7, metallic := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = colour
	m.roughness = roughness
	m.metallic = metallic
	_plain.append([m, colour])
	return m


func _lamp(colour: Color, strength: float) -> StandardMaterial3D:
	var m := _plain_material(Color(0.2, 0.2, 0.22), 0.5, 0.6)
	m.emission_enabled = true
	m.emission = colour
	m.emission_energy_multiplier = 0.0
	_lamps.append([m, colour, strength])
	return m


# ---------------------------------------------------------------- the terminal

func _terminal() -> void:
	var facade := _shader(FACADE)
	facade.set_shader_parameter("upper", UPPER)
	facade.set_shader_parameter("top", GROUND + HEIGHT)
	_box(Vector3(0.0, GROUND + HEIGHT / 2.0, FRONT + DEPTH / 2.0), Vector3(WIDTH, HEIGHT, DEPTH), facade)
	# the canopy over the apron-level doors
	var slab := _plain_material(Color(0.78, 0.79, 0.80), 0.6)
	_box(Vector3(0.0, UPPER + 0.25, FRONT - 1.6), Vector3(WIDTH, 0.5, 3.2), slab)
	_box(Vector3(0.0, UPPER - 0.1, FRONT - 3.15), Vector3(WIDTH, 0.25, 0.12), _plain_material(Color(0.25, 0.27, 0.28), 0.4, 0.6))
	# Cor-ten panels standing proud of the glass, full height above the canopy, and its roof-edge capping
	var corten := _shader(CORTEN)
	for p: Array in PANELS:
		_box(Vector3(p[0], (UPPER + GROUND + HEIGHT) / 2.0 + 0.25, FRONT - 0.45),
				Vector3(p[1], GROUND + HEIGHT - UPPER + 0.5, 0.9), corten)
	_box(Vector3(0.0, GROUND + HEIGHT + 0.25, FRONT + 0.2), Vector3(WIDTH + 0.6, 0.5, 1.2),
			_plain_material(Color(0.30, 0.32, 0.33), 0.5, 0.5))
	# the central hall stands forward of the wings, with a white fascia along its roof edge, and on it the name in
	# tall white serif letters; "Ljubljana Airport" across its glass (the airport's swoosh logo is left out)
	var hall_mid := (HALL[0] + HALL[1]) / 2.0
	var hall_w: float = HALL[1] - HALL[0]
	_box(Vector3(hall_mid, (UPPER + HALL_TOP) / 2.0, FRONT - 1.0), Vector3(hall_w, HALL_TOP - UPPER, 1.6), facade)
	_box(Vector3(hall_mid, HALL_TOP + 0.35, FRONT - 1.4), Vector3(hall_w + 0.4, 0.7, 2.6), _plain_material(Color(0.82, 0.84, 0.85), 0.5, 0.2))
	var serif := SystemFont.new()
	serif.font_names = PackedStringArray(["Times New Roman", "Times", "Georgia", "DejaVu Serif", "serif"])
	serif.font_weight = 600
	_sign("Letališče Jožeta Pučnika Ljubljana", Vector3(hall_mid, HALL_TOP + 2.4, FRONT - 2.0), 0.0285, serif)
	_sign("Ljubljana Airport", Vector3(hall_mid + 3.0, 7.0, FRONT - 1.84), 0.019, null)
	# a lower annex at the east end, and roof plant
	_box(Vector3(WIDTH / 2.0 + 20.0, GROUND + 5.0, FRONT + 14.0), Vector3(40.0, 10.0, 26.0),
			_plain_material(Color(0.80, 0.78, 0.72), 0.85))
	for x: float in [-60.0, -20.0, 25.0, 70.0]:
		_box(Vector3(x, GROUND + HEIGHT + 1.2, FRONT + 15.0), Vector3(9.0, 2.4, 5.0), _plain_material(Color(0.55, 0.56, 0.57), 0.7, 0.3))


func _sign(text: String, at: Vector3, size: float, font: Font) -> void:
	var label := Label3D.new()
	label.text = text
	if font != null:
		label.font = font
		# a faint dark edge keeps the white letters readable against bright cloud, as the real ones stay
		label.outline_size = 10
		label.outline_modulate = Color(0.25, 0.27, 0.3, 0.55)
	else:
		label.outline_size = 0
	label.pixel_size = size
	label.font_size = 96
	label.modulate = Color.WHITE
	label.shaded = false
	label.double_sided = false
	label.alpha_cut = Label3D.ALPHA_CUT_OPAQUE_PREPASS
	label.position = at
	label.rotation = Vector3(0.0, PI, 0.0)       # it faces the apron
	label.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(label)
	_signs.append(label)


## The apron road in front of the terminal: lane lines, the kerb and the painted BUS lane.
func _road() -> void:
	var paint := _plain_material(Color(0.86, 0.86, 0.84), 0.75)
	var y := GROUND + 0.012
	for z: float in [FRONT - 12.0, FRONT - 3.6]:
		_box(Vector3(0.0, y, z), Vector3(WIDTH, 0.02, 0.18), paint)
	# dashed centre line
	var dash := BoxMesh.new()
	dash.size = Vector3(3.0, 0.02, 0.15)
	var dashes := MultiMesh.new()
	dashes.transform_format = MultiMesh.TRANSFORM_3D
	dashes.mesh = dash
	dashes.instance_count = 35
	for i in 35:
		dashes.set_instance_transform(i, Transform3D(Basis(), Vector3(-102.0 + i * 6.0, y, FRONT - 7.8)))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = dashes
	mmi.material_override = paint
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)
	# the BUS lane: its box and the word painted on the ground, read from the bus driver's way
	for x: float in [-24.0, -12.0]:
		_box(Vector3(x, y, FRONT - 5.7), Vector3(0.15, 0.02, 4.2), paint)
	var word := Label3D.new()
	word.outline_size = 0
	word.text = "BUS"
	word.font_size = 128
	word.pixel_size = 0.018
	word.modulate = Color(0.86, 0.86, 0.84)
	word.shaded = true
	word.position = Vector3(-18.0, y + 0.01, FRONT - 5.7)
	word.rotation = Vector3(-PI / 2.0, PI / 2.0, 0.0)
	word.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(word)
	# a kerb along the terminal
	_box(Vector3(0.0, GROUND + 0.1, FRONT - 3.35), Vector3(WIDTH, 0.2, 0.3), _plain_material(Color(0.6, 0.6, 0.58), 0.9))


# ---------------------------------------------------------------- apron furniture

## A floodlight mast: red and white bands, a red ring platform near the top, and a cluster of lamp heads.
func _mast(base: Vector3) -> void:
	var height := 30.0
	var pole := CylinderMesh.new()
	pole.top_radius = 0.35
	pole.bottom_radius = 0.55
	pole.height = height
	pole.radial_segments = 10
	var bands := _shader(BANDS)
	bands.set_shader_parameter("band", 3.0)
	_mesh(pole, Transform3D(Basis(), base + Vector3(0.0, height / 2.0, 0.0)), bands)
	var ring := TorusMesh.new()
	ring.inner_radius = 2.6
	ring.outer_radius = 2.85
	ring.rings = 24
	ring.ring_segments = 6
	_mesh(ring, Transform3D(Basis(), base + Vector3(0.0, height - 1.2, 0.0)), _plain_material(Color(0.72, 0.08, 0.06), 0.5))
	for k in 6:
		var angle := k * TAU / 6.0 + 0.3
		var where := base + Vector3(cos(angle) * 1.6, height - 0.4, sin(angle) * 1.6)
		var head := _box(where, Vector3(1.0, 0.25, 0.7), _lamp(Color(1.0, 0.9, 0.75), 5.0))
		head.basis = Basis(Vector3.UP, -angle) * Basis(Vector3.RIGHT, deg_to_rad(-25.0))


## A passenger bridge: a glazed fixed walkway from the terminal's first floor to the rotunda, then the
## telescopic tunnel down to the cab, parked on its wheels clear of the aircraft.
## A passenger bridge: the glazed fixed link from the terminal's first floor out to the rotunda, then the jetway
## model. A docked bridge has its cab square to the fuselage at the forward left door, its floor level with the
## door sill: the tunnels are tipped on their hinge to bring it there, and the cab and wheel bogie stay level.
func _bridge(from: Vector3, cab_at: Vector3, docked: bool, stand: String, ad: Array) -> void:
	var model := _jetway_copy()
	var along := APPROACH.normalized()
	# where the cab's pivot must be: outboard of the door by the cab's length when docked
	var pivot := cab_at + (Vector3(CAB_LENGTH, 0.0, 0.0) if docked else Vector3.ZERO)
	var rotunda := Vector3(pivot.x, GROUND, pivot.z) - along * CAB_PIVOT
	var heading := atan2(-along.z, along.x)
	if model != null:
		model.transform = Transform3D(Basis(Vector3.UP, heading), rotunda)
		add_child(model)
		# tip the tunnels so the cab floor meets the door sill
		var rise := (cab_at.y - GROUND) - CAB_FLOOR
		var reach := CAB_PIVOT - HINGE.x
		var tilt := asin(clampf(rise / reach, -0.2, 0.2))
		var hinge := model.find_child("EmptyPitch_36", true, false) as Node3D
		var cab := model.find_child("Pivot_25", true, false) as Node3D
		var ground := model.find_child("GroundEmpty_32", true, false) as Node3D
		if hinge != null:
			hinge.basis = hinge.basis * Basis(Vector3.BACK, tilt)
		var yaw := 0.0
		if docked:
			# the cab turns on its pivot to face the fuselage square on
			var face := Vector3(-1.0, 0.0, 0.0)
			yaw = atan2(along.cross(face).y, along.dot(face))
		if cab != null:
			cab.basis = cab.basis * Basis(Vector3.BACK, -tilt) * Basis(Vector3.UP, yaw)
		if ground != null:
			# the wheel bogie stays upright and on the apron
			ground.basis = ground.basis * Basis(Vector3.BACK, -tilt)
			ground.position.y -= (7.59 - HINGE.x) * sin(tilt)
		_advert(model, ad)
		if stand != "5":
			for mi in model.find_children("*", "GeometryInstance3D", true, false):
				(mi as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# the fixed glazed link from the terminal to the back of the rotunda
	var glass := _shader(TUBE)
	glass.set_shader_parameter("glazed", 1.0)
	var link_end := rotunda - along * 2.6 + Vector3(0.0, HINGE.y + 1.3, 0.0)
	_tube(from + Vector3(0.0, 1.3, -0.5), link_end, Vector2(2.6, 3.0), glass)
	var leg := CylinderMesh.new()
	leg.top_radius = 0.35
	leg.bottom_radius = 0.4
	leg.height = link_end.y - GROUND - 1.5
	var mid := from.lerp(link_end, 0.5)
	_mesh(leg, Transform3D(Basis(), Vector3(mid.x, GROUND + leg.height / 2.0, mid.z)), _plain_material(Color(0.62, 0.62, 0.6), 0.8))
	# the stand number: a yellow board with black figures, high on the glazed link where crews look for it
	var board_at := from.lerp(link_end, 0.15) + Vector3(0.0, 3.3, 0.0)
	_box(board_at, Vector3(1.6, 1.6, 0.12), _plain_material(Color(0.98, 0.80, 0.05), 0.5))
	var figure := Label3D.new()
	figure.outline_size = 0
	figure.text = stand
	figure.font_size = 160
	figure.pixel_size = 0.008
	figure.modulate = Color(0.05, 0.05, 0.05)
	figure.position = board_at + Vector3(0.0, 0.0, -0.08)
	figure.rotation = Vector3(0.0, PI, 0.0)
	figure.shaded = true
	figure.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(figure)


## A copy of the jetway model, loaded from its file the first time: the copies share their meshes and textures.
func _jetway_copy() -> Node3D:
	if _jetway == null:
		var path := ProjectSettings.globalize_path(JETWAY)
		if not FileAccess.file_exists(path):
			return null
		var doc := GLTFDocument.new()
		var state := GLTFState.new()
		if doc.append_from_file(path, state) != OK:
			return null
		_jetway = doc.generate_scene(state)       # kept as a clean template, never shown itself
		# the file's own camera, view target and door animations are not needed
		for extra in _jetway.find_children("*", "Camera3D", true, false) + _jetway.find_children("*", "AnimationPlayer", true, false):
			extra.free()
		for mi in _jetway.find_children("*", "GeometryInstance3D", true, false):
			(mi as GeometryInstance3D).gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	return _jetway.duplicate() as Node3D


## An advertisement on both sides of the outer tunnel, as a printed film on its glass: a picture when one is given,
## otherwise a coloured panel with a name and a line under it. It rides with the tunnel.
func _advert(model: Node3D, ad: Array) -> void:
	var size := Vector2(5.2, 2.62)
	for side: float in [1.0, -1.0]:
		var at := Transform3D(Basis(Vector3.UP, 0.0 if side > 0.0 else PI), Vector3(6.4, 5.2, side * 1.13))
		var holder := model.find_child("Boarding_Big_1", true, false) as Node3D
		var parent: Node3D = holder if holder != null else model
		if ad[0] == "image":
			var image := Image.load_from_file(ProjectSettings.globalize_path(ad[1]))
			if image == null:
				continue
			var quad := QuadMesh.new()
			quad.size = size
			var paint := StandardMaterial3D.new()
			paint.albedo_texture = ImageTexture.create_from_image(image)
			paint.roughness = 0.35
			paint.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
			var mi := MeshInstance3D.new()
			mi.mesh = quad
			mi.material_override = paint
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			parent.add_child(mi)
			mi.global_transform = model.global_transform * at
		else:
			var panel := MeshInstance3D.new()
			var box := BoxMesh.new()
			box.size = Vector3(size.x, size.y, 0.02)
			panel.mesh = box
			panel.material_override = _plain_material(ad[2], 0.5)
			panel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			parent.add_child(panel)
			panel.global_transform = model.global_transform * at
			for k in 2:
				var words := Label3D.new()
				words.text = ad[k]
				words.font_size = 120 if k == 0 else 64
				words.pixel_size = 0.009
				words.modulate = ad[3]
				words.outline_size = 0
				words.shaded = true
				words.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				parent.add_child(words)
				words.global_transform = model.global_transform * at * Transform3D(Basis(), Vector3(0.0, 0.35 if k == 0 else -0.55, 0.02))


func _tube(a: Vector3, b: Vector3, size: Vector2, material: Material) -> void:
	var mesh := BoxMesh.new()
	mesh.size = Vector3(size.x, size.y, a.distance_to(b))
	var turn := Basis.looking_at((b - a).normalized(), Vector3.UP)
	_mesh(mesh, Transform3D(turn, (a + b) / 2.0), material)


## The control tower: a pale grey shaft with a glazed stair core, two balconies, the glass cab with its dark
## roof, and a lattice of antennas and a radar dish on top.
func _tower(base: Vector3) -> void:
	var pale := _plain_material(Color(0.84, 0.85, 0.86), 0.6, 0.1)
	var dark_glass := _plain_material(Color(0.05, 0.08, 0.10), 0.06, 0.4)
	var shaft := CylinderMesh.new()
	shaft.top_radius = 3.0
	shaft.bottom_radius = 3.3
	shaft.height = 30.0
	shaft.radial_segments = 20
	_mesh(shaft, Transform3D(Basis(), base + Vector3(0.0, 15.0, 0.0)), pale)
	# the glazed stair core on the apron side
	_box(base + Vector3(0.0, 15.0, -3.0), Vector3(2.4, 30.0, 1.0), dark_glass)
	var deck := CylinderMesh.new()
	deck.top_radius = 4.6
	deck.bottom_radius = 4.6
	deck.height = 0.5
	deck.radial_segments = 20
	for h: float in [24.5, 30.2]:
		_mesh(deck, Transform3D(Basis(), base + Vector3(0.0, h, 0.0)), pale)
		var rail := TorusMesh.new()
		rail.inner_radius = 4.5
		rail.outer_radius = 4.6
		rail.rings = 24
		rail.ring_segments = 4
		_mesh(rail, Transform3D(Basis(), base + Vector3(0.0, h + 1.0, 0.0)), _plain_material(Color(0.7, 0.72, 0.73), 0.4, 0.6))
	var cab := CylinderMesh.new()
	cab.top_radius = 4.3
	cab.bottom_radius = 3.6
	cab.height = 4.2
	cab.radial_segments = 8
	_mesh(cab, Transform3D(Basis(), base + Vector3(0.0, 32.6, 0.0)), dark_glass)
	var roof := CylinderMesh.new()
	roof.top_radius = 4.0
	roof.bottom_radius = 4.8
	roof.height = 0.8
	roof.radial_segments = 8
	_mesh(roof, Transform3D(Basis(), base + Vector3(0.0, 35.1, 0.0)), _plain_material(Color(0.25, 0.27, 0.28), 0.5, 0.4))
	for k in 5:
		_box(base + Vector3(-2.4 + k * 1.2, 37.5, 0.5 * (k % 2)), Vector3(0.1, 4.0 + (k % 3), 0.1), _plain_material(Color(0.75, 0.75, 0.75), 0.4, 0.7))
	_box(base + Vector3(0.0, 39.8, 0.0), Vector3(0.35, 0.35, 0.35), _lamp(Color(1.0, 0.1, 0.05), 6.0))
	var dish := SphereMesh.new()
	dish.radius = 0.9
	dish.height = 0.7
	_mesh(dish, Transform3D(Basis(Vector3.RIGHT, 1.2), base + Vector3(3.2, 34.0, -2.5)), pale)


func _hangar(base: Vector3) -> void:
	_box(base + Vector3(0.0, 11.0, 0.0), Vector3(95.0, 22.0, 60.0), _plain_material(Color(0.78, 0.79, 0.80), 0.75, 0.2))
	# the big doors, facing the apron
	_box(base + Vector3(0.0, 9.5, -30.1), Vector3(88.0, 18.0, 0.3), _plain_material(Color(0.60, 0.62, 0.64), 0.6, 0.4))
	_box(base + Vector3(0.0, 20.0, -30.2), Vector3(95.0, 2.0, 0.4), _plain_material(Color(0.12, 0.25, 0.55), 0.6))


## Another A320 on the next stand, nose in, in plain white: fuselage, wings, engines and tail.
func _airliner(nose: Vector3) -> void:
	var white := _plain_material(Color(0.93, 0.94, 0.95), 0.45, 0.0)
	var grey := _plain_material(Color(0.55, 0.57, 0.58), 0.5, 0.4)
	var body := CapsuleMesh.new()
	body.radius = 1.98
	body.height = 37.6
	body.radial_segments = 24
	var along := Basis(Vector3.RIGHT, PI / 2.0)
	var centre := nose - Vector3(0.0, 0.0, 18.8)
	_mesh(body, Transform3D(along, centre), white)
	# windscreen band
	_box(nose + Vector3(0.0, 0.55, -2.4), Vector3(2.0, 0.45, 1.4), _plain_material(Color(0.05, 0.06, 0.07), 0.1, 0.2))
	# wings, swept back 25 degrees, and the engines below them
	for side: float in [1.0, -1.0]:
		var sweep := Basis(Vector3.UP, side * deg_to_rad(25.0))
		_box(centre + Vector3(side * 9.0, -1.2, -2.0), Vector3(16.5, 0.35, 4.6), white, sweep)
		var nacelle := CylinderMesh.new()
		nacelle.top_radius = 1.05
		nacelle.bottom_radius = 0.9
		nacelle.height = 4.2
		_mesh(nacelle, Transform3D(along, centre + Vector3(side * 5.75, -2.1, 2.8)), grey)
		_box(centre + Vector3(side * 6.0, 2.6, -17.5), Vector3(5.6, 0.25, 2.4), white, Basis(Vector3.UP, side * deg_to_rad(30.0)))
	_box(centre + Vector3(0.0, 5.0, -16.5), Vector3(0.3, 6.0, 4.2), white, Basis(Vector3.RIGHT, deg_to_rad(-35.0)))
	# landing gear
	for at: Vector3 in [nose + Vector3(0.0, -2.6, -5.0), centre + Vector3(3.8, -2.6, -1.5), centre + Vector3(-3.8, -2.6, -1.5)]:
		_box(Vector3(at.x, (at.y + GROUND) / 2.0 + 0.3, at.z), Vector3(0.6, at.y - GROUND, 1.1), _plain_material(Color(0.1, 0.1, 0.1), 0.9))


## An advertising wrap along a telescopic tunnel, on the side the aircraft and the terminal see: a coloured
## panel with the firm's name and slogan. The firms are invented.
func _wrap(a: Vector3, b: Vector3, ad: Array) -> void:
	var along := (b - a)
	var turn := Basis.looking_at(along.normalized(), Vector3.UP)
	var length := along.length() * 0.72
	for side: float in [1.0, -1.0]:
		var centre := (a + b) / 2.0 + turn.x * side * 1.27
		_box(centre, Vector3(0.04, 2.5, length), _plain_material(ad[2], 0.5), turn)
		var title := Label3D.new()
		title.text = ad[0]
		title.font_size = 120
		title.pixel_size = 0.009
		title.modulate = ad[3]
		title.outline_size = 0
		title.shaded = true
		title.position = centre + turn.x * side * 0.04 + Vector3(0.0, 0.35, 0.0)
		title.basis = turn * Basis(Vector3.UP, side * PI / 2.0)
		title.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(title)
		var line := title.duplicate() as Label3D
		line.text = ad[1]
		line.font_size = 64
		line.position = centre + turn.x * side * 0.04 + Vector3(0.0, -0.55, 0.0)
		add_child(line)


## A steel service stair from a bridge down to the apron: treads, stringers and a handrail.
func _stairs(top: Vector3, bottom_y: float, out: Vector3) -> void:
	var rise := top.y - bottom_y
	var steps := int(ceil(rise / 0.18))
	var run := steps * 0.27
	var tread := BoxMesh.new()
	tread.size = Vector3(1.1, 0.04, 0.28)
	var treads := MultiMesh.new()
	treads.transform_format = MultiMesh.TRANSFORM_3D
	treads.mesh = tread
	treads.instance_count = steps
	var turn := Basis.looking_at(out, Vector3.UP)
	for i in steps:
		var at := top + out * (0.27 * i) - Vector3(0.0, rise * i / steps, 0.0)
		treads.set_instance_transform(i, Transform3D(turn, at))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = treads
	var metal := _plain_material(Color(0.55, 0.57, 0.58), 0.6, 0.5)
	mmi.material_override = metal
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)
	var slope := Vector3(out * run - Vector3(0.0, rise, 0.0))
	for side: float in [-0.58, 0.58]:
		var off := turn.x * side
		_tube(top + off + Vector3(0.0, -0.1, 0.0), top + off + slope + Vector3(0.0, -0.1, 0.0), Vector2(0.06, 0.25), metal)
		_tube(top + off + Vector3(0.0, 0.95, 0.0), top + off + slope + Vector3(0.0, 0.95, 0.0), Vector2(0.05, 0.05), metal)


## Vans, a taxi, a baggage tractor with its carts and a catering truck along the apron road, as in the photos.
func _vehicles() -> void:
	var y := GROUND
	var white := _plain_material(Color(0.92, 0.93, 0.94), 0.35, 0.1)
	var yellow := _plain_material(Color(0.93, 0.72, 0.08), 0.35, 0.1)
	var navy := _plain_material(Color(0.12, 0.16, 0.30), 0.35, 0.1)
	var glass := _plain_material(Color(0.04, 0.05, 0.06), 0.1, 0.3)
	var tyre := _plain_material(Color(0.05, 0.05, 0.05), 0.9)
	var z := FRONT - 5.5
	for v: Array in [[-58.0, white, "van"], [-51.0, white, "van"], [-12.0, yellow, "car"], [-6.0, navy, "van"],
			[44.0, white, "van"], [50.5, white, "van"], [86.0, white, "truck"]]:
		var x: float = v[0]
		var long := 5.2 if v[2] == "van" else (4.4 if v[2] == "car" else 7.5)
		var tall := 2.0 if v[2] == "van" else (1.45 if v[2] == "car" else 3.2)
		_box(Vector3(x, y + 0.45 + tall / 2.0, z), Vector3(long, tall, 1.95), v[1])
		_box(Vector3(x - long / 2.0 + 0.6, y + 0.45 + tall * 0.68, z), Vector3(0.9, tall * 0.42, 1.97), glass)
		_box(Vector3(x, y + 0.45 + tall * 0.7, z - 0.99), Vector3(long * 0.7, tall * 0.3, 0.02), glass)
		for wx: float in [-long / 2.0 + 0.9, long / 2.0 - 0.9]:
			_box(Vector3(x + wx, y + 0.34, z), Vector3(0.68, 0.68, 2.0), tyre)
	# a baggage tractor towing three covered carts, on the apron near the next stand
	var tug_at := Vector3(-24.0, y, 30.0)
	_box(tug_at + Vector3(0.0, 0.8, 0.0), Vector3(1.3, 1.0, 2.6), yellow)
	_box(tug_at + Vector3(0.0, 1.7, 0.4), Vector3(1.2, 0.08, 1.2), yellow)
	for k in 3:
		var cart := tug_at + Vector3(0.0, 0.0, -3.0 - k * 3.1)
		_box(cart + Vector3(0.0, 1.0, 0.0), Vector3(1.4, 1.4, 2.6), _plain_material(Color(0.55, 0.58, 0.60), 0.5, 0.3))
		_box(cart + Vector3(0.0, 1.74, 0.0), Vector3(1.5, 0.08, 2.7), _plain_material(Color(0.20, 0.35, 0.55), 0.6))


## Paint and wear on the stand ahead: the docking guidance board on the terminal face, the red equipment
## restraint line, and the stand number at the start of the next stand's lead-in line.
func _stand_marks() -> void:
	# the visual docking guidance system, in line with the lead-in line at the pilots' eye height
	var vdgs := Vector3(0.0, 2.4, FRONT - 3.5)
	_box(vdgs, Vector3(1.7, 2.6, 0.6), _plain_material(Color(0.12, 0.12, 0.13), 0.6, 0.3))
	_box(vdgs + Vector3(0.0, 0.25, -0.31), Vector3(1.3, 1.7, 0.02), _plain_material(Color(0.02, 0.02, 0.02), 0.1, 0.2))
	var shows := Label3D.new()
	shows.outline_size = 0
	shows.text = "A320\n5"
	shows.font_size = 96
	shows.pixel_size = 0.006
	shows.modulate = Color(1.0, 0.72, 0.18)
	shows.shaded = false
	shows.position = vdgs + Vector3(0.0, 0.3, -0.33)
	shows.rotation = Vector3(0.0, PI, 0.0)
	shows.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(shows)
	_signs.append(shows)
	_box(vdgs + Vector3(0.0, -2.4, 0.0), Vector3(0.25, 2.2, 0.25), _plain_material(Color(0.4, 0.4, 0.42), 0.6, 0.4))
	var red := _plain_material(Color(0.70, 0.08, 0.06), 0.8)
	var y := GROUND + 0.012
	# equipment restraint area: no vehicle may stand inside it while the aircraft comes in
	for x: float in [-15.0, 15.0]:
		_box(Vector3(x, y, 25.5), Vector3(0.18, 0.02, 23.0), red)
	_box(Vector3(0.0, y, 37.0), Vector3(30.0, 0.02, 0.18), red)
	var number := Label3D.new()
	number.outline_size = 0
	number.text = "4"
	number.font_size = 200
	number.pixel_size = 0.02
	number.modulate = Color(0.85, 0.66, 0.06)
	number.shaded = true
	number.position = Vector3(-48.0, y + 0.01, 46.0)
	number.rotation = Vector3(-PI / 2.0, PI, 0.0)
	number.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(number)
	var lead := _plain_material(Color(0.85, 0.66, 0.06), 0.8)
	_box(Vector3(-48.0, y, 30.0), Vector3(0.16, 0.02, 30.0), lead)


func _exit_tree() -> void:
	if _jetway != null:
		_jetway.free()
		_jetway = null
