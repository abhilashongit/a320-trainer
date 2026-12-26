extends Node3D
## The aircraft's own outside lights, as far as they are seen from the flight deck: the nose, runway turn-off,
## landing and wing lights on the apron (and in the falling rain), the red beacon and the strobes.

# nose gear leg, about five metres behind the nose and a metre and a half above the ground
const NOSE := Vector3(0.0, -0.95, 9.0)

var _bridge: Node
var _apron: ShaderMaterial
var _rain: Node
var _airport: Node
var _spot: SpotLight3D
var _time := 0.0
var _night := 0.0
## What each light is doing, for the self-test.
var levels := {"nose": 0.0, "turnoff": 0.0, "landing": Vector2.ZERO, "wing": 0.0, "beacon": 0.0, "strobe": 0.0}


func setup(bridge: Node, apron: ShaderMaterial, rain: Node, airport: Node = null) -> void:
	_airport = airport
	_bridge = bridge
	_apron = apron
	_rain = rain
	# the nose light also reaches the buildings ahead
	_spot = SpotLight3D.new()
	_spot.position = NOSE
	_spot.rotation = Vector3(deg_to_rad(-3.0), PI, 0.0)
	_spot.spot_range = 170.0
	_spot.spot_attenuation = 0.35
	_spot.spot_angle_attenuation = 1.4
	_spot.light_color = Color(1.0, 0.93, 0.82)
	_spot.light_specular = 0.3
	_spot.light_bake_mode = Light3D.BAKE_DISABLED
	# not the apron, which works its own light out, and not the window glass
	_spot.light_cull_mask = 1 | 64 | 256
	_spot.visible = false
	add_child(_spot)


## How dark it is outside, 0 by day to 1 at night: the lamps hardly show against daylight.
func night(value: float) -> void:
	_night = value


func _process(delta: float) -> void:
	if _bridge == null:
		return
	_time += delta
	var powered: bool = _bridge.value("ELEC_AC_1_BUS_IS_POWERED") > 0.5 \
			or _bridge.value("ELEC_AC_2_BUS_IS_POWERED") > 0.5
	# the selectors: nose 0 take-off, 1 taxi, 2 off; landing 0 on; strobe 0 on, 1 automatic (off on the ground)
	var nose := 0.0
	var landing := Vector2.ZERO
	var turnoff := 0.0
	var wing := 0.0
	var beacon := 0.0
	var strobe := 0.0
	if powered and _bridge.values.has("LIGHTING_LANDING_1"):
		var selected := int(_bridge.value("LIGHTING_LANDING_1"))
		nose = 2.0 if selected == 0 else (1.0 if selected == 1 else 0.0)
		landing = Vector2(float(_bridge.value("LIGHTING_LANDING_2") < 0.5),
				float(_bridge.value("LIGHTING_LANDING_3") < 0.5))
		turnoff = float(_bridge.value("LIGHT TAXI:2") > 0.5)
		wing = float(_bridge.value("LIGHT WING:0") > 0.5)
		if _bridge.value("LIGHT BEACON") > 0.5:
			var at := fmod(_time, 1.15)
			beacon = exp(-pow((at - 0.09) / 0.06, 2.0))
		if _bridge.value("LIGHTING_STROBE_0") < 0.5:
			var at := fmod(_time + 0.4, 1.2)
			strobe = maxf(float(at < 0.05), float(at > 0.12 and at < 0.17))
	levels = {"nose": nose, "turnoff": turnoff, "landing": landing, "wing": wing, "beacon": beacon, "strobe": strobe}
	var dark := lerpf(0.12, 1.0, _night)
	for key: String in levels:
		_apron.set_shader_parameter("lamp_" + key, levels[key])
	_apron.set_shader_parameter("lamp_dark", dark)
	if _airport != null:
		_airport.own_lights(levels, dark)
	_spot.visible = nose > 0.0
	_spot.spot_angle = 17.0 if nose > 1.5 else 24.0
	_spot.light_energy = (7.0 if nose > 1.5 else 3.5) * dark
	if _rain != null:
		_rain.catch(nose * dark, beacon * dark)
