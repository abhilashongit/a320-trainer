extends Node
## The world around a parked aircraft, as heard from the closed flight deck: the airport's distant rumble, the
## ground power unit at the nose, aircraft taxiing by, ground vehicles crossing the apron, and the small ticks
## and creaks of the airframe. These are heard in cold and dark too, and are masked once the avionics fans,
## the packs and the engines run, as on the aircraft. Each comes from its own place, so it stays put as the
## head turns, and spreads round all the speakers of a surround system.

const Hearing := preload("res://scripts/hearing.gd")
const FOLDER := "res://audio/ambience/"
const BUS := "Outside"
# where things are, in the cockpit model's space: +x captain's side, +y up, +z towards the nose
const BEDS := [Vector3(14, 0, 30), Vector3(-14, 0, 30), Vector3(18, 0, -20), Vector3(-18, 0, -20)]
const GPU_AT := Vector3(-3.0, -3.2, 15.5)          # beside the nose wheel, first officer's side
const BED_DB := -27.0
const GPU_DB := -31.0
const PASS_DB := -21.0
const TUG_DB := -23.0
const CREAK_DB := -31.0

var _bridge: Node
var _cockpit: Node3D
var _beds: Array[AudioStreamPlayer3D] = []
var _gpu: AudioStreamPlayer3D
var _mover: AudioStreamPlayer3D        # a passing aircraft or vehicle
var _path := []                          # start, end, seconds, time
var _creaker: AudioStreamPlayer3D
var _next_pass := 25.0
var _next_creak := 12.0
var _clock := 0.0
var _gpu_level := 0.0
var ok := false
## How often each kind of sound has been started, for the self-test.
var started := {}


func setup(bridge: Node, cockpit: Node3D) -> void:
	_bridge = bridge
	_cockpit = cockpit
	if not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(FOLDER)):
		return
	var names := ["a", "b", "c", "d"]
	for i in 4:
		# four decorrelated recordings of the same air, one from each corner: no single direction, and no
		# phasing when the head turns
		var bed := _player(_loop("apron_%s.wav" % names[i]), BED_DB, 0.75)
		bed.position = BEDS[i]
		bed.play(randf() * 10.0)
		_beds.append(bed)
	_gpu = _player(_loop("gpu.wav"), -80.0, 0.9)
	_gpu.position = GPU_AT
	_gpu.play()
	_mover = _player(null, PASS_DB, 1.0)
	_creaker = _player(null, CREAK_DB, 1.0)
	ok = true


static func variables() -> Array[String]:
	return ["ELEC_EXT_PWR_POTENTIAL"]


func _player(stream: AudioStream, db: float, spread: float) -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.stream = Hearing.fit(stream)
	p.volume_db = db
	# the levels here are set by hand for the cockpit: no fall-off with distance on top
	p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
	p.panning_strength = spread
	p.bus = BUS
	_cockpit.add_child(p)
	return p


func _load(file: String) -> AudioStreamWAV:
	return AudioStreamWAV.load_from_file(ProjectSettings.globalize_path(FOLDER + file))


func _loop(file: String) -> AudioStreamWAV:
	var s := _load(file)
	if s != null:
		s.loop_mode = AudioStreamWAV.LOOP_FORWARD
		s.loop_begin = 0
		s.loop_end = s.data.size() / 2
	return s


func _process(delta: float) -> void:
	if not ok:
		return
	_clock += delta
	# the ground power unit runs while it is plugged in and delivering
	var gpu_on := 1.0 if _bridge.value("ELEC_EXT_PWR_POTENTIAL") > 50.0 else 0.0
	_gpu_level = move_toward(_gpu_level, gpu_on, delta / 3.0)
	_gpu.volume_db = lerpf(-80.0, GPU_DB, sqrt(_gpu_level))
	# something passing by: it moves along its path, so it is heard to go past
	if not _path.is_empty():
		_path[3] += delta
		var share: float = clampf(_path[3] / _path[2], 0.0, 1.0)
		_mover.position = (_path[0] as Vector3).lerp(_path[1], share)
		if not _mover.playing:
			_path = []
	_next_pass -= delta
	if _next_pass <= 0.0 and _path.is_empty():
		_start_pass()
		_next_pass = randf_range(45.0, 140.0)
	_next_creak -= delta
	if _next_creak <= 0.0:
		_creak()
		_next_creak = randf_range(14.0, 50.0)


func _start_pass() -> void:
	var tug := randf() < 0.4
	var file := "tug_pass_%d.wav" % randi_range(1, 2) if tug else "jet_pass_%d.wav" % randi_range(1, 3)
	var stream := _load(file)
	if stream == null:
		return
	var seconds := stream.get_length()
	var from: Vector3
	var to: Vector3
	if tug:
		# across the apron in front of the nose, either way
		var z := randf_range(22.0, 45.0)
		from = Vector3(-35.0, -3.0, z)
		to = Vector3(35.0, -3.0, z)
		_mover.volume_db = TUG_DB
	else:
		# along the taxiway behind the stand, or on the far side of the apron
		var z := -70.0 if randf() < 0.6 else 160.0
		from = Vector3(-130.0, 0.0, z)
		to = Vector3(130.0, 0.0, z)
		_mover.volume_db = PASS_DB
	if randf() < 0.5:
		var swap := from
		from = to
		to = swap
	_mover.stream = Hearing.fit(stream)
	_mover.position = from
	_mover.play()
	_path = [from, to, seconds, 0.0]
	started[file] = started.get(file, 0) + 1


func _creak() -> void:
	var file := ("tick_%d.wav" if randf() < 0.6 else "creak_%d.wav") % randi_range(1, 4)
	var stream := _load(file)
	if stream == null:
		return
	# somewhere in the flight deck's shell: the side walls, the overhead, the windscreen frame
	_creaker.position = Vector3(randf_range(-1.0, 1.0), randf_range(1.7, 2.6), randf_range(10.0, 12.2))
	_creaker.stream = Hearing.fit(stream)
	_creaker.volume_db = CREAK_DB + randf_range(-5.0, 2.0)
	_creaker.pitch_scale = randf_range(0.9, 1.1)
	_creaker.play()
	started["creak"] = started.get("creak", 0) + 1
