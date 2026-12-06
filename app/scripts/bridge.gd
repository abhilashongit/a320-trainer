extends Node
## Starts the FlyByWire systems process and talks to it over local UDP.

signal light(node: String, value: float)
signal motion(node: String, value: float)
signal shown(node: String, visible: bool)
signal sound(name: String, node: String)

const PORT := 47320
const WATCH: Array[String] = [
	"ELEC_DC_BAT_BUS_IS_POWERED", "ELEC_DC_ESS_BUS_IS_POWERED", "ELEC_DC_1_BUS_IS_POWERED",
	"ELEC_AC_1_BUS_IS_POWERED", "ELEC_AC_2_BUS_IS_POWERED", "ELEC_AC_ESS_BUS_IS_POWERED",
	"ELEC_BAT_1_POTENTIAL", "ELEC_BAT_2_POTENTIAL", "EXT_PWR_AVAIL:1", "APU_N_RAW",
	"OVHD_ELEC_BAT_1_PB_IS_AUTO", "OVHD_ELEC_BAT_2_PB_IS_AUTO", "OVHD_ELEC_EXT_PWR_PB_IS_ON",
	"OVHD_APU_MASTER_SW_PB_IS_ON", "OVHD_APU_START_PB_IS_AVAILABLE", "OVHD_ADIRS_ON_BAT_IS_ILLUMINATED",
	"LIGHT CABIN", "CONFIG_ADIRS_IR_ALIGN_TIME", "OVHD_COND_PACK_1_PB_IS_ON", "OVHD_COND_PACK_2_PB_IS_ON",
	"VENTILATION_BLOWER_TOGGLE", "ELEC_AC_ESS_SHED_BUS_IS_POWERED",
	# the dimmers of the lamps whose brightness no lens reports
	"ELEC_DC_2_BUS_IS_POWERED", "LIGHT POTENTIOMETER:8", "LIGHT POTENTIOMETER:9", "LIGHT POTENTIOMETER:76",
	# the wiper selectors
	"CIRCUIT ON:77", "CIRCUIT ON:80", "CIRCUIT POWER SETTING:77", "CIRCUIT POWER SETTING:80",
	# the outside lights
	"LIGHTING_LANDING_1", "LIGHTING_LANDING_2", "LIGHTING_LANDING_3", "LIGHTING_STROBE_0", "LIGHT BEACON",
	"LIGHT TAXI:2", "LIGHT WING:0",
	# the weather the rain recordings follow
	"AMBIENT PRECIP RATE", "AMBIENT PRECIP STATE",
]

var values: Dictionary = {}
var connected := false
var _udp := PacketPeerUDP.new()
var _pid := -1
var _extra: Array[String] = []
var _since_hello := 1.0
var _since_data := 99.0
var _since_launch := 0.0
var _greeted := 0
var _last_frame := 0


func start(extra: Array[String] = []) -> void:
	_extra = extra
	_udp.connect_to_host("127.0.0.1", PORT)
	_launch()


## Back to a cold and dark aircraft.
func restart() -> void:
	if _pid > 0 and OS.is_process_running(_pid):
		OS.kill(_pid)
	connected = false
	_launch()


func _launch() -> void:
	values.clear()
	_since_launch = 0.0
	_since_data = 99.0
	_greeted = 0
	var exe := ProjectSettings.globalize_path("res://bin/a320_bridge")
	_pid = OS.create_process(exe, ["--port", str(PORT)])
	if _pid < 0:
		push_error("Could not start the systems process: " + exe)


func value(name: String) -> float:
	return values.get(name, 0.0)


func send(text: String) -> void:
	if _udp.is_socket_connected():
		_udp.put_packet(text.to_utf8_buffer())


func set_value(name: String, v: float) -> void:
	values[name] = v
	send("set %f %s" % [v, name])


## One gesture on a cockpit control: down, up, cw, ccw, flip, push or pull.
func act(action: String, node: String) -> void:
	send("act %s %s" % [action, node])


func _process(delta: float) -> void:
	if not _udp.is_socket_connected():
		return
	_since_hello += delta
	_since_data += delta
	# after a long stall, messages may have been lost: ask for the whole cockpit picture again
	var now := Time.get_ticks_msec()
	if _last_frame > 0 and now - _last_frame > 350:
		_greeted = mini(_greeted, 1)
	_last_frame = now
	var budget := 400
	while budget > 0 and _udp.get_available_packet_count() > 0:
		budget -= 1
		var text := _udp.get_packet().get_string_from_utf8()
		for line in text.split("\n", false):
			_read(line)
			_since_data = 0.0
	connected = _since_data < 1.0
	if _since_hello >= 0.4:
		_since_hello = 0.0
		var lines := PackedStringArray(["ping"])
		# ask for the full cockpit picture twice, in case the first answer is lost
		if connected and _greeted < 2:
			lines.append("hello")
			_greeted += 1
		var size := 0
		for s in WATCH + _extra:
			lines.append("sub " + s)
			size += s.length() + 5
			# macOS limits the size of one local message
			if size > 7000:
				send("\n".join(lines))
				lines.clear()
				size = 0
		send("\n".join(lines))
	# restart the systems if they stopped, for example after a long stall
	_since_launch += delta
	if not connected and _pid > 0 and _since_launch > 3.0 and not OS.is_process_running(_pid):
		push_warning("Systems process stopped; starting it again.")
		_launch()


func _read(line: String) -> void:
	var parts := line.split("\t")
	if not line.begins_with("@"):
		if parts.size() == 2:
			values[parts[1]] = parts[0].to_float()
		return
	if parts.size() < 2:
		return
	match parts[0]:
		"@L":
			light.emit(parts[1], parts[2].to_float())
		"@A":
			motion.emit(parts[1], parts[2].to_float())
		"@V":
			shown.emit(parts[1], parts[2].to_float() > 0.5)
		"@S":
			sound.emit(parts[1], parts[2] if parts.size() > 2 else "")


func _exit_tree() -> void:
	send("quit")
