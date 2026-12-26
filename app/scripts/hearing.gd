extends Node
## How the flight deck reaches your ears: through two speakers, a surround system, or headphones.
##
##   - Surround (3.1, 5.1, 7.1): found by itself from the sound output. Sounds are panned more tightly than Godot does
##     (its spread leaves a sound 15 dB down in the speakers behind you; here it is 49 dB down), and the subwoofer channel
##     gets only what belongs in it.
##   - Headphones: every sound passes through the ears of a measured head, so it can be heard in front, behind, above
##     and to either side. Off unless chosen: through loudspeakers it would sound wrong.
##   - A test noise in each speaker in turn, and a swap for outputs that number the side and rear pairs the other way.
##
## The work is done by bin/libears (source/ears). Without it the app sounds as Godot alone would.

const LIBRARY := "res://bin/ears.gdextension"
const FILTERS := "res://data/ears.bin"
const TIGHT := 4.0                       # exponent of the panning law in surround, for a sound that is a point
const NAMES := {2: ["Left", "Right"], 4: ["Front left", "Front right", "Centre", "Subwoofer"],
	6: ["Front left", "Front right", "Centre", "Subwoofer", "Surround left", "Surround right"],
	8: ["Front left", "Front right", "Centre", "Subwoofer", "Rear left", "Rear right", "Side left", "Side right"]}
const ROUND := {2: [0, 1], 4: [0, 2, 1, 3], 6: [0, 2, 1, 5, 4, 3], 8: [0, 2, 1, 7, 5, 4, 6, 3]}   # the test goes round the room

static var ready_ := false
static var headphones := false
static var bed: AudioEffect              # on the master bus
static var _wrapped := {}                # stream -> the same stream for headphones

var camera: Camera3D
var testing := -1                        # where in ROUND the speaker test is, or -1
var _players: Array[AudioStreamPlayer3D] = []
var _left := 0.0
var _waker: AudioStreamPlayer            # keeps every channel of the master bus awake during the speaker test
signal test_moved(name: String)


## Before any sound is made: loads the library, and sets the panning, which each player reads when it is born.
static func prepare() -> void:
	if ready_:
		return
	if AudioServer.get_speaker_mode() != AudioServer.SPEAKER_MODE_STEREO:
		ProjectSettings.set_setting("audio/general/3d_panning_strength", TIGHT * 0.5)
	if not FileAccess.file_exists(LIBRARY) or not FileAccess.file_exists(FILTERS):
		return
	if not GDExtensionManager.is_extension_loaded(LIBRARY):
		if GDExtensionManager.load_extension(LIBRARY) != GDExtensionManager.LOAD_STATUS_OK:
			push_warning("hearing: bin/ears could not be loaded; surround and headphones sound as Godot makes them")
			return
	var count: int = ClassDB.class_call_static("BinauralStream", "load_ears", FileAccess.get_file_as_bytes(FILTERS), AudioServer.get_mix_rate())
	ready_ = count > 0
	if AudioServer.get_speaker_mode() != AudioServer.SPEAKER_MODE_STEREO:
		_add_bed()


static func _add_bed() -> void:
	if bed == null and ready_:
		bed = ClassDB.instantiate("SpeakerBed")
		AudioServer.add_bus_effect(0, bed, 0)          # ahead of the limiter


static func channels() -> int:
	return 2 + 2 * int(AudioServer.get_speaker_mode())


## The stream a player should be given: itself, or its headphone version.
static func fit(stream: AudioStream) -> AudioStream:
	if not headphones or not ready_ or stream == null or stream.get_class() == "BinauralStream":
		return stream
	if not _wrapped.has(stream):
		if _wrapped.size() > 400:
			_wrapped.clear()
		var made: AudioStream = ClassDB.instantiate("BinauralStream")
		made.call("set_inner", stream)
		_wrapped[stream] = made
	return _wrapped[stream]


static func plain(stream: AudioStream) -> AudioStream:
	return stream.call("get_inner") if stream != null and stream.get_class() == "BinauralStream" else stream


func setup(listener: Camera3D) -> void:
	camera = listener
	process_priority = 1000                 # after everything that starts or moves a sound
	for p: Node in get_tree().root.find_children("*", "AudioStreamPlayer3D", true, false):
		_meet(p)
	get_tree().node_added.connect(_meet)


func _meet(node: Node) -> void:
	if node is AudioStreamPlayer3D:
		_players.append(node)


func can_wear_headphones() -> bool:
	return ready_ and channels() == 2


func wear_headphones(on: bool) -> void:
	on = on and can_wear_headphones()
	if on == headphones:
		return
	headphones = on
	_sweep()
	for p in _players:
		if not on and p.has_meta("spread"):
			p.panning_strength = p.get_meta("spread")
			p.remove_meta("spread")
		if p.stream == null:
			continue
		# a paused player does not say that it is playing: the quiet engine layers wait like that
		var paused := p.stream_paused
		var was := p.playing or paused
		p.stream_paused = false
		var at := p.get_playback_position() if was else 0.0
		p.stream = fit(p.stream) if on else plain(p.stream)
		if was:
			p.play(at)
			p.stream_paused = paused
	if not on:
		_wrapped.clear()
	_aim()


func _sweep() -> void:
	var alive: Array[AudioStreamPlayer3D] = []
	for p: Variant in _players:
		if is_instance_valid(p) and not (p as Node).is_queued_for_deletion():
			alive.append(p)
	_players = alive


func _process(delta: float) -> void:
	if headphones:
		_aim()
	if testing >= 0:
		_left -= delta
		if _left <= 0.0:
			testing += 1
			if testing >= channels():
				stop_test()
			else:
				_play_test()


## Tells every sound that is heard where it now is from the head.
func _aim() -> void:
	if not headphones or camera == null:
		return
	_sweep()
	var head := camera.global_transform.affine_inverse()
	for p in _players:
		if not p.playing or p.stream_paused:
			continue
		if p.panning_strength > 0.0:
			p.set_meta("spread", p.panning_strength)
			p.panning_strength = 0.0
		var playback := p.get_stream_playback()
		if playback != null and playback.get_class() == "BinauralPlayback":
			var d := head * p.global_position
			playback.call("aim", d.normalized() if d.length() > 0.001 else Vector3.FORWARD, float(p.get_meta("spread", 1.0)))


# ---------------------------------------------------------------- the speakers

func start_test() -> void:
	_add_bed()
	if bed == null:
		return
	if _waker == null:
		# Godot leaves out channels nothing is played in, effects and all
		var hush := AudioStreamWAV.new()
		hush.format = AudioStreamWAV.FORMAT_16_BITS
		hush.mix_rate = 44100
		var bytes := PackedByteArray()
		bytes.resize(8192)
		for i in 4096:
			bytes.encode_s16(i * 2, i % 2)
		hush.data = bytes
		hush.loop_mode = AudioStreamWAV.LOOP_FORWARD
		hush.loop_end = 4000
		_waker = AudioStreamPlayer.new()
		_waker.stream = hush
		_waker.mix_target = AudioStreamPlayer.MIX_TARGET_SURROUND
		add_child(_waker)
	_waker.play()
	testing = 0
	_play_test()


func _play_test() -> void:
	var channel: int = ROUND[channels()][testing]
	# the output numbers the side and rear pairs the other way round: the name must still match the speaker
	bed.call("set_test", (channel + 2 if channel < 6 else channel - 2) if swapped() and channel >= 4 else channel)
	_left = 1.6
	test_moved.emit(NAMES[channels()][channel])


func stop_test() -> void:
	testing = -1
	if bed != null:
		bed.call("set_test", -1)
	if _waker != null:
		_waker.stop()
	test_moved.emit("")


func swap_sides(on: bool) -> void:
	if bed != null:
		bed.call("set_swap", on)


func swapped() -> bool:
	return bed != null and bool(bed.call("get_swap"))
