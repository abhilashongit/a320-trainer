extends Node
## Plays FlyByWire's recordings: switch clicks from the controls, and the ambient systems sounds from the
## same triggers, volume curves and pitch curves as the aircraft's sound project.

const Rain := preload("res://scripts/rain.gd")
const Ambience := preload("res://scripts/ambience.gd")
const Hearing := preload("res://scripts/hearing.gd")
const FOLDER := "res://audio/fbw/"
# approximate extra distance from the captain's head to where each sound comes from, in decibels
const DISTANCE := {"SOUND_FWD_GALLEY": -9.0, "SOUND_PACK_OUTFLOW_LEFT": -14.0, "SOUND_PACK_OUTFLOW_RIGHT": -14.0,
	"LIGHT_ASOBO_NAVIGATIONTAILRIGHT": -12.0, "SOUND_AFT_GALLEY": -18.0, "SOUND_DOOR_FWD_LEFT": -12.0,
	"SOUND_BLOWER_EXTRACT": -14.0, "WING_BONE_LEFT_01": -12.0, "WING_BONE_RIGHT_01": -12.0, "WHEELS_L": -8.0,
	"WHEELS_C": -8.0, "BASE_LEFT": -10.0, "BASE_RIGHT": -10.0, "HublotIn": -10.0, "HublotIn002": -10.0}
const GUARD := 64    # samples kept beyond a loop end
const SILENT := -70.0   # decibels below which a looping layer is left paused
const QUIET := 32    # in 16-bit steps: about -60 dB
# loud warning recordings: never boosted far enough to flatten them against the ceiling
const LOUDEST := {"CRC": -3.0, "cchordloop": -3.0, "mechhorn": -3.0, "cavcharge": -3.0, "aural_stall_new": -3.0}
# Where the sound project's emitters are, for those not in the cockpit model, in its space: +x captain's side,
# +y up, +z nose (eye about 0.6, 2.1, 11.0; nose about 14.5; ground at -3.4). With the spread: 1 a point,
# lower for sounds that reach the flight deck through the structure and come from everywhere a little.
const SOURCES := {
	"SOUND_ENGINE_LEFT": [Vector3(5.75, -1.5, 3.0), 0.8], "SOUND_ENGINE_RIGHT": [Vector3(-5.75, -1.5, 3.0), 0.8],
	"LIGHT_ASOBO_NAVIGATIONTAILRIGHT": [Vector3(0.0, 0.0, -24.0), 0.6],        # the APU, in the tail
	"FUSES01": [Vector3(0.0, 0.6, 9.6), 0.5],                                  # contactors, avionics bay
	"PEDALS_LEFT": [Vector3(0.2, 0.7, 10.6), 0.45],                            # avionics fans below the floor
	"SOUND_FWD_GALLEY": [Vector3(0.0, 2.0, 8.2), 0.8], "SOUND_DOOR_FWD_LEFT": [Vector3(1.8, 2.0, 7.6), 0.9],
	"SOUND_AFT_GALLEY": [Vector3(0.0, 2.0, -20.0), 0.6],
	"SOUND_PACK_OUTFLOW_LEFT": [Vector3(0.8, -1.4, -1.0), 0.5], "SOUND_PACK_OUTFLOW_RIGHT": [Vector3(-0.8, -1.4, -1.0), 0.5],
	"WING_BONE_LEFT_01": [Vector3(3.0, -1.0, -2.0), 0.7], "WING_BONE_RIGHT_01": [Vector3(-3.0, -1.0, -2.0), 0.7],
	"BASE_LEFT": [Vector3(3.8, -2.5, -3.1), 0.8], "BASE_RIGHT": [Vector3(-3.8, -2.5, -3.1), 0.8],
	"WHEELS_L": [Vector3(3.8, -2.5, -3.1), 0.8], "WHEELS_C": [Vector3(0.0, -2.5, 9.5), 0.8],
	"HublotIn002": [Vector3(5.0, -0.8, -6.0), 0.7], "HublotIn": [Vector3(5.0, -0.8, -6.0), 0.7],
	"WIPER_BASE_L": [Vector3(0.55, 2.0, 12.3), 1.0], "WIPER_BASE_R": [Vector3(-0.55, 2.0, 12.3), 1.0],
	# the flight deck loudspeakers, either side of the glareshield
	"SOUND_SPEAKER_LEFT": [Vector3(0.0, 1.95, 11.75), 0.5], "": [Vector3(0.0, 1.95, 11.75), 0.5],
}
const ALIAS := {"autopilot_knob_push_button_on": "pulloutknob", "autopilot_knob_push_button_off": "pulloutknob"}

var muted := false
var ok := false
var started: Dictionary = {}   # event -> how often it has been started, for the self-test
var _bridge: Node
var _speakers: Array = []           # what now sounds from the flight deck loudspeakers
var _left_dead := false
var _cockpit: Node3D
var _events: Dictionary = {}
var _triggers: Array = []
var _parameters: Dictionary = {}
var _names: Dictionary = {}    # lower case -> event name
var _streams: Dictionary = {}
var _state: Array = []         # one per trigger
var _pool: Array[AudioStreamPlayer3D] = []
var _next := 0
var _warm := 0.0
var _owed := 0.0               # time not yet passed on to the triggers: they are looked at every other frame
var _turn := false
var _kinds: Dictionary = {}    # variable name -> how it is read (0 as reported, 1 to 3 worked out)
var ambience: Node


func setup(bridge: Node, cockpit: Node3D, _camera: Camera3D) -> void:
	_bridge = bridge
	_cockpit = cockpit
	# a ceiling on the final mix, so stacked sounds can never overdrive the speakers
	var limited := false
	for i in AudioServer.get_bus_effect_count(0):
		limited = limited or AudioServer.get_bus_effect(0, i) is AudioEffectHardLimiter
	if not limited:
		var limiter := AudioEffectHardLimiter.new()
		limiter.ceiling_db = -1.0
		AudioServer.add_bus_effect(0, limiter)
	_buses()
	ambience = Ambience.new()
	add_child(ambience)
	ambience.setup(bridge, cockpit)
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/sounds.json"))
	if not data is Dictionary:
		push_warning("No sound set found. Run setup.sh to build it.")
		return
	_events = data["events"]
	_triggers = data["triggers"]
	_parameters = data["parameters"]
	for name: String in _events:
		_names[name.to_lower()] = name
	for t: Dictionary in _triggers:
		_state.append({"active": false, "seen": false, "players": [], "last": 0.0, "moved": 99.0, "values": {},
				"rates": {}, "known": false})
	for i in 12:
		var player := AudioStreamPlayer3D.new()
		player.unit_size = 3.0
		player.max_db = 3.0
		player.max_polyphony = 2
		player.attenuation_filter_cutoff_hz = 20500.0
		player.bus = "Cockpit"
		add_child(player)
		_pool.append(player)
	ok = true


## Every variable the triggers need from the systems process.
func watch() -> Array[String]:
	var wanted := {}
	for t: Dictionary in _triggers:
		wanted[t["when"]["var"]] = true
		for r: Dictionary in t["requires"]:
			wanted[r["var"]] = true
		for p: Dictionary in (t["params"] as Dictionary).values():
			wanted[p["var"]] = true
	for name: String in Ambience.variables():
		wanted[name] = true
	wanted["APU_BLEED_AIR_VALVE_OPEN"] = true
	wanted["PNEU_ENG_1_PR_VALVE_OPEN"] = true
	wanted["PNEU_ENG_2_PR_VALVE_OPEN"] = true
	var out: Array[String] = []
	for name: Variant in wanted:
		if name != null:
			out.append(name)
	return out


## Forget what was heard, for example after returning to cold and dark.
func reset() -> void:
	_warm = 0.0
	for s: Dictionary in _state:
		_stop(s, 0.0)
		s["active"] = false
		s["seen"] = false


func toggle_mute() -> bool:
	muted = not muted
	AudioServer.set_bus_mute(0, muted)
	return muted


## A sound with no place in the cockpit: asked for by a computer, heard over the cockpit loudspeakers.
func announce(name: String) -> void:
	var event: String = _names.get(name.to_lower(), "")
	if not ok or event == "":
		return
	for layer: Dictionary in _events[event]:
		var stream := _stream(layer, false)
		if stream == null:
			continue
		var player := _placed("")
		player.stream = Hearing.fit(stream)
		player.volume_db = clampf(layer["volume"] + _curves(layer, {}, "volume"), -80.0, LOUDEST.get(event, 0.0))
		player.pitch_scale = clampf(pow(2.0, (layer["pitch"] + _curves(layer, {}, "pitch")) / 1200.0), 0.25, 4.0)
		player.finished.connect(player.queue_free)
		if layer["delay"] > 0.02:
			get_tree().create_timer(layer["delay"]).timeout.connect(player.play)
		else:
			player.play()
	started[event] = started.get(event, 0) + 1


## A control was operated.
func control(name: String, node: String) -> void:
	if node == "":
		announce(name)
		return
	if not ok:
		return
	var event: String = _names.get((ALIAS.get(name, name) as String).to_lower(), "")
	if event == "":
		return
	var at: Vector3 = _cockpit.world_position(node) if _cockpit.ok else Vector3.ZERO
	for layer: Dictionary in _events[event]:
		if layer["delay"] > 0.02:
			get_tree().create_timer(layer["delay"]).timeout.connect(_click.bind(layer, at))
		else:
			_click(layer, at)
	started[event] = started.get(event, 0) + 1


func _click(layer: Dictionary, at: Vector3) -> void:
	var stream := _stream(layer, false)
	if stream == null:
		return
	var player := _pool[_next]
	_next = (_next + 1) % _pool.size()
	player.stream = Hearing.fit(stream)
	player.global_position = at
	player.volume_db = layer["volume"] + _curves(layer, {}, "volume")
	player.pitch_scale = pow(2.0, (layer["pitch"] + _curves(layer, {}, "pitch")) / 1200.0)
	player.play()


func _stream(layer: Dictionary, looping: bool) -> AudioStreamWAV:
	var choices: Array = layer["choices"]
	if choices.is_empty():
		return null
	var choice: Dictionary = choices[randi() % choices.size()]
	var file: String = choice["file"]
	var shortened: bool = looping and choice.get("looped") != null
	if shortened:
		file = choice["looped"]
	var key := file + ("#loop" if looping else "")
	if not _streams.has(key):
		var path := ProjectSettings.globalize_path(FOLDER + file)
		if not FileAccess.file_exists(path):
			return null
		var stream := AudioStreamWAV.load_from_file(path)
		if stream != null and looping:
			var points: Variant = choice.get("loop")
			var marked: bool = points is Array and not shortened
			make_loop(stream, int(points[0]) if marked else 0, int(points[1]) if marked else -1)
		_streams[key] = stream
	return _streams[key]


## Loops a recording between two sample positions (-1: to the end).
## The engine reads a few samples beyond the loop end when it blends across the join. Past the end of a file
## that is whatever lies in memory, heard as a harsh buzz, so the first samples of the loop are written
## after its end. A silent loop region is the sound project's way of saying "play once".
static func make_loop(stream: AudioStreamWAV, begin: int, end: int) -> void:
	assert(stream.format == AudioStreamWAV.FORMAT_16_BITS)
	var width := 4 if stream.stereo else 2
	var bytes := stream.data
	var frames: int = bytes.size() / width
	end = frames if end < 0 else clampi(end, 0, frames)
	begin = clampi(begin, 0, end)
	var silent := true
	for at in range(begin * width, end * width, 2):
		if absi(bytes.decode_s16(at)) > QUIET:
			silent = false
			break
	if silent:
		return
	var looped := bytes.slice(0, end * width)
	var left := GUARD
	while left > 0:
		var piece := mini(left, end - begin)
		looped.append_array(bytes.slice(begin * width, (begin + piece) * width))
		left -= piece
	stream.data = looped
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_begin = begin
	stream.loop_end = end


# ---------------------------------------------------------------- curves

static func _bend(t: float, shape: String) -> float:
	match shape:
		"Constant":
			return 0.0
		"Log3":
			return 1.0 - pow(1.0 - t, 3.0)
		"Log1":
			return 1.0 - pow(1.0 - t, 1.41)
		"Exp3":
			return pow(t, 3.0)
		"Exp1":
			return pow(t, 1.41)
		"SCurve":
			return t * t * (3.0 - 2.0 * t)
	return t


static func curve(points: Array, x: float) -> float:
	if x <= points[0][0]:
		return points[0][1]
	for i in range(points.size() - 1):
		var a: Array = points[i]
		var b: Array = points[i + 1]
		if x <= b[0]:
			var span: float = b[0] - a[0]
			if span <= 0.0:
				return b[1]
			return lerpf(a[1], b[1], _bend((x - a[0]) / span, a[2]))
	return points[-1][1]


func _curves(layer: Dictionary, values: Dictionary, property: String) -> float:
	var total := 0.0
	for c: Dictionary in layer["curves"]:
		if c["prop"] != property:
			continue
		var name: String = c["param"]
		var x: float = values.get(name, (_parameters.get(name, [0.0]) as Array)[0])
		total += curve(c["points"], x)
	return total


# ---------------------------------------------------------------- triggers

func _read(name: Variant) -> float:
	if name == null:
		return 0.0
	var text: String = name
	var kind: int = _kinds.get(text, -1)
	if kind < 0:
		kind = 1 if text.begins_with("ELECTRICAL MAIN BUS VOLTAGE") else 2 if text.begins_with("FUELSYSTEM PUMP ACTIVE") \
				else 3 if text.begins_with("COND_PACK_FLOW_VALVE") else 0
		_kinds[text] = kind
	if kind == 0:
		return _bridge.value(text)
	# values the simulator would provide, worked out from the electrical system
	if kind == 1:
		return 28.5 if _bridge.value("ELEC_DC_1_BUS_IS_POWERED") > 0.5 \
				or _bridge.value("ELEC_DC_ESS_BUS_IS_POWERED") > 0.5 else 0.0
	if kind == 2:
		var fed: bool = _bridge.value("ELEC_AC_1_BUS_IS_POWERED") > 0.5 or _bridge.value("ELEC_AC_2_BUS_IS_POWERED") > 0.5
		return _bridge.value(text) if fed else 0.0
	# the packs are heard only with air to feed them: APU bleed, or a running engine's bleed valve open
	var air: bool = _bridge.value("APU_BLEED_AIR_VALVE_OPEN") > 0.5 \
			or _bridge.value("PNEU_ENG_1_PR_VALVE_OPEN") > 0.5 or _bridge.value("PNEU_ENG_2_PR_VALVE_OPEN") > 0.5
	return _bridge.value(text) if air else 0.0


## Nothing is decided before the systems have reported the values concerned.
func _known(t: Dictionary) -> bool:
	for condition: Dictionary in [t["when"]] + t["requires"]:
		var name: Variant = condition["var"]
		if name != null and not (name as String).begins_with("ELECTRICAL MAIN") and not _bridge.values.has(name):
			return false
	return true


func _holds(condition: Dictionary) -> bool:
	var v := _read(condition["var"])
	if condition.has("min") and v < condition["min"] - 0.0001:
		return false
	if condition.has("max") and v > condition["max"] + 0.0001:
		return false
	return true


func _parameter_values(t: Dictionary, s: Dictionary, delta: float) -> Dictionary:
	var out: Dictionary = s["values"]
	var params: Dictionary = t["params"]
	for name: String in params:
		var p: Dictionary = params[name]
		var now := _read(p["var"])
		var known: Array = _parameters.get(name, [0.0, 0.0, 0.0])
		if p["derived"]:
			var last: float = s["rates"].get(name, now)
			s["rates"][name] = now
			now = (now - last) / maxf(delta, 0.001)
		var before: float = out.get(name, now)
		var time: float = p["attack"] if now > before else p["release"]
		if time <= 0.0 and known.size() > 1:
			time = known[1]
		# values arrive in steps, so rates of change need smoothing
		if p["derived"]:
			time = maxf(time, 0.4)
		out[name] = now if time <= 0.0 else before + (now - before) * minf(1.0, delta / time)
	return out


func _stop(s: Dictionary, fade: float) -> void:
	for entry: Dictionary in s["players"]:
		var player: Node = entry["player"]
		if fade > 0.0:
			var tween := player.create_tween()
			tween.tween_property(player, "volume_db", -60.0, fade)
			tween.tween_callback(player.queue_free)
		else:
			player.queue_free()
	s["players"] = []


func _start(t: Dictionary, s: Dictionary, values: Dictionary) -> void:
	var event: String = t["event"]
	started[event] = started.get(event, 0) + 1
	for layer: Dictionary in _events[event]:
		var looping: bool = t["continuous"] and layer["loop"]
		var stream := _stream(layer, looping)
		if stream == null:
			continue
		var player := _placed(t["node"] if t["node"] != null else "")
		player.stream = Hearing.fit(stream)
		var entry := {"player": player, "layer": layer, "wait": maxf(layer["delay"], 0.0), "looping": looping}
		s["players"].append(entry)
		_adjust(t, entry, values)


func _adjust(t: Dictionary, entry: Dictionary, values: Dictionary) -> void:
	var layer: Dictionary = entry["layer"]
	var player: AudioStreamPlayer3D = entry["player"]
	var volume: float = layer["volume"] + _curves(layer, values, "volume") + DISTANCE.get(t["node"], 0.0)
	player.volume_db = clampf(volume, -80.0, LOUDEST.get(t["event"], 6.0))
	player.pitch_scale = clampf(pow(2.0, (layer["pitch"] + _curves(layer, values, "pitch")) / 1200.0), 0.25, 4.0)
	# the engine sounds have many layers, most of them silent at any one thrust: a silent loop is not mixed
	# (a paused player does not report that it is playing, so this goes by the layer's own record)
	if entry["looping"] and entry["wait"] < 0.0 and player.stream_paused != (volume < SILENT):
		player.stream_paused = volume < SILENT


func _process(delta: float) -> void:
	if not ok or not _bridge.connected:
		return
	_warm += delta
	_watch_speakers()
	# the triggers are looked at every other frame, with the time that has passed
	_owed += delta
	_turn = not _turn
	if _turn:
		return
	delta = _owed
	_owed = 0.0
	for i in _triggers.size():
		var t: Dictionary = _triggers[i]
		var s: Dictionary = _state[i]
		if not s["known"]:
			if not _known(t):
				continue
			s["known"] = true
		# a wiper without current neither runs nor parks: neither its stroke nor its parking is heard, and
		# nothing new is heard when the current returns to a selector left off
		var node: String = t["node"] if t["node"] != null else ""
		if node.begins_with("WIPER_BASE") and (t["event"] as String).begins_with("wiper") \
				and not Rain.powered(_bridge, 77 if node.ends_with("_L") else 80):
			_stop(s, 0.0)
			s["active"] = not t["continuous"] and _holds(t["when"])
			continue
		var when: Dictionary = t["when"]
		var active := true
		if when.has("min") or when.has("max"):
			active = _holds(when)
		else:
			# no window given: it sounds while the value is moving
			var now := _read(when["var"])
			var changed: bool = s["seen"] and absf(now - s["last"]) > 0.0005
			s["moved"] = 0.0 if changed else s["moved"] + delta
			s["last"] = now
			active = s["moved"] < maxf(t["settle"], 0.35)
		for r: Dictionary in t["requires"]:
			active = active and _holds(r)
		if not active and not s["active"] and (s["players"] as Array).is_empty():
			# nothing is running and nothing is to start: no sound parameters to work out. A sound that
			# starts later takes its parameters from the values of that moment.
			if not (s["values"] as Dictionary).is_empty():
				s["values"] = {}
				s["rates"] = {}
			s["seen"] = true
			continue
		var values := _parameter_values(t, s, delta)
		# the first moments only record the starting state, so nothing "switches" at start-up
		var quiet := _warm < 2.0
		if active and not s["active"]:
			if t["continuous"] or not quiet:
				_stop(s, 0.0)
				_start(t, s, values)
		elif not active and s["active"] and t["continuous"]:
			_stop(s, t["fade"])
		s["active"] = active
		s["seen"] = true
		var players: Array = s["players"]
		for k in range(players.size() - 1, -1, -1):
			var entry: Dictionary = players[k]
			var player: AudioStreamPlayer3D = entry["player"]
			_adjust(t, entry, values)
			if entry["wait"] >= 0.0:
				entry["wait"] -= delta
				if entry["wait"] < 0.0:
					player.play()
			elif not player.playing and not entry["looping"]:
				player.queue_free()
				players.remove_at(k)


## Names of the systems sounds currently running, for the self-test.
func playing() -> PackedStringArray:
	var out := PackedStringArray()
	for i in _state.size():
		for entry: Dictionary in _state[i]["players"]:
			var player: AudioStreamPlayer3D = entry["player"]
			if player.playing and player.volume_db > -55.0:
				out.append("%s %d dB" % [_triggers[i]["event"], int(player.volume_db)])
	return out


# ---------------------------------------------------------------- where sounds come from

## A player at the place a sound comes from, so that it stays there as the head turns, and is spread over the
## speakers of a surround system as it would reach a pilot's ears. The sound project's levels already allow
## for distance, so the player adds no fall-off of its own.
func _placed(node: String) -> AudioStreamPlayer3D:
	var player := AudioStreamPlayer3D.new()
	player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
	player.attenuation_filter_db = 0.0
	player.max_polyphony = 1
	player.bus = "Cockpit"
	var place: Array = SOURCES.get(node, [])
	if not place.is_empty():
		player.position = place[0]
		player.panning_strength = place[1]
		if node == "" or node == "SOUND_SPEAKER_LEFT":
			_one_speaker(player)
	elif _cockpit.ok and node != "":
		player.position = _cockpit.to_local(_cockpit.world_position(node))
		player.panning_strength = 1.0
	else:
		player.position = SOURCES[""][0]
		player.panning_strength = 0.5
		_one_speaker(player)
	_cockpit.add_child(player)
	return player


## With the captain's loudspeaker off (DC ESS or breaker F10), what is announced comes from the first officer's
## side alone. A sound already running moves too.
func _one_speaker(player: AudioStreamPlayer3D) -> void:
	_speakers.append(player)
	_seat_speaker(player)


func _seat_speaker(player: AudioStreamPlayer3D) -> void:
	var place: Array = [Vector3(-0.75, 1.95, 11.55), 1.0] if _left_dead else SOURCES[""]
	player.position = place[0]
	player.panning_strength = place[1]


func _watch_speakers() -> void:
	var dead: bool = _bridge.values.has("TRAINER_FEED_SPEAKER_L") and _bridge.value("TRAINER_FEED_SPEAKER_L") < 0.5
	_speakers = _speakers.filter(func(p: Variant) -> bool: return is_instance_valid(p))
	if dead != _left_dead:
		_left_dead = dead
		for player: AudioStreamPlayer3D in _speakers:
			_seat_speaker(player)


## The flight deck is a small, hard-walled room: a short, quiet reflection on everything heard inside it. Sounds
## from outside come through the hull, which keeps only their low end, and from a wider space.
func _buses() -> void:
	if AudioServer.get_bus_index("Cockpit") >= 0:
		return
	for spec: Array in [["Cockpit", 0.14, 0.55, 0.07, 6.0], ["Outside", 0.5, 0.7, 0.12, 18.0]]:
		var at := AudioServer.bus_count
		AudioServer.add_bus(at)
		AudioServer.set_bus_name(at, spec[0])
		AudioServer.set_bus_send(at, "Master")
		var room := AudioEffectReverb.new()
		room.room_size = spec[1]
		room.damping = spec[2]
		room.wet = spec[3]
		room.dry = 1.0
		room.predelay_msec = spec[4]
		room.spread = 1.0
		room.hipass = 0.15
		if spec[0] == "Outside":
			var hull := AudioEffectLowPassFilter.new()
			hull.cutoff_hz = 1400.0
			hull.resonance = 0.5
			AudioServer.add_bus_effect(at, hull)
		AudioServer.add_bus_effect(at, room)


## The speaker layout the Mac's sound output offers: the 3D sounds use every channel of it.
static func layout() -> String:
	return ["stereo", "3.1", "5.1", "7.1"][AudioServer.get_speaker_mode()]
