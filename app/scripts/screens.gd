extends Node
## Runs the display helper and turns its pictures into textures for the cockpit screens.

# name -> [width, height, checks per second]
const SCREENS := {
	"PFD_L": [768, 768, 20.0], "PFD_R": [768, 768, 10.0], "SCREEN_ISIS": [512, 512, 10.0],
	"SCREEN_CLOCK": [256, 256, 4.0], "FCU": [1280, 640, 10.0], "RMP": [432, 512, 8.0],
	"XPDR": [316, 128, 8.0], "RTPI": [338, 128, 4.0], "BAT": [256, 128, 5.0],
	"MCDU_L": [512, 512, 10.0], "MCDU_R": [512, 512, 10.0],
	"ND_L": [768, 768, 15.0], "ND_R": [768, 768, 8.0], "EFB": [1430, 1000, 24.0],
	"ECAM_EWD": [768, 768, 10.0], "ECAM_SD": [768, 768, 8.0],
}

var textures: Dictionary = {}
var dark: Texture2D             # what a screen without power shows
var frames: Dictionary = {}     # name -> number of pictures received
var light: Dictionary = {}      # name -> the light its picture gives off on average (linear)
var _folder := ""
var _pid := -1
var _wait: Dictionary = {}
var _sequence: Dictionary = {}
var _port := 47320
var _since_launch := 0.0
var _helper := PacketPeerUDP.new()
var _attention: Dictionary = {}
var _since_told := 0.0
var skip := ""                  # displays the helper should leave out; only the speed measurement uses this


func _init() -> void:
	var black := Image.create_empty(4, 4, false, Image.FORMAT_RGBA8)
	black.fill(Color.BLACK)
	dark = ImageTexture.create_from_image(black)
	for name in SCREENS:
		var image := Image.create_empty(SCREENS[name][0], SCREENS[name][1], false, Image.FORMAT_RGBA8)
		image.fill(Color.BLACK)
		image.generate_mipmaps()
		textures[name] = ImageTexture.create_from_image(image)
		frames[name] = 0
		_wait[name] = 0.0
		_sequence[name] = 0


func start(port: int) -> void:
	_port = port
	_helper.set_dest_address("127.0.0.1", port + 1)
	_folder = OS.get_user_data_dir().path_join("screens")
	DirAccess.make_dir_recursive_absolute(_folder)
	_launch()


func restart() -> void:
	_stop()
	for name in SCREENS:
		var image := Image.create_empty(SCREENS[name][0], SCREENS[name][1], false, Image.FORMAT_RGBA8)
		image.fill(Color.BLACK)
		image.generate_mipmaps()
		textures[name].update(image)
	light.clear()
	_launch()


func _launch() -> void:
	for name in SCREENS:
		DirAccess.remove_absolute(_folder.path_join(name + ".rgba"))
		_sequence[name] = 0
	_since_launch = 0.0
	var exe := ProjectSettings.globalize_path("res://bin/a320_screens")
	if not FileAccess.file_exists(exe):
		push_warning("Display helper not built yet; screens stay dark. Run setup.sh.")
		return
	var args := ["--site", ProjectSettings.globalize_path("res://displays"),
			"--out", _folder, "--port", str(_port), "--parent", str(OS.get_process_id())]
	if skip != "":
		args.append_array(["--skip", skip])
	_pid = OS.create_process(exe, args)


## Tells the display helper which screens are in sight (0 to 1 each), so that it spends its effort on those.
func attend(levels: Dictionary) -> void:
	if levels == _attention and _since_told < 2.0:
		return
	_attention = levels
	_since_told = 0.0
	_helper.put_packet(JSON.stringify({"rates": levels}).to_utf8_buffer())


func hold(on: bool) -> void:
	_helper.put_packet(JSON.stringify({"pause": on}).to_utf8_buffer())


func _stop() -> void:
	if _pid > 0 and OS.is_process_running(_pid):
		OS.kill(_pid)
	_pid = -1


func _process(delta: float) -> void:
	_since_launch += delta
	_since_told += delta
	if _pid > 0 and _since_launch > 5.0 and not OS.is_process_running(_pid):
		push_warning("Display helper stopped; starting it again.")
		_launch()
	for name: String in SCREENS:
		_wait[name] -= delta
		if _wait[name] > 0.0:
			continue
		_wait[name] = 1.0 / SCREENS[name][2]
		var file := FileAccess.open(_folder.path_join(name + ".rgba"), FileAccess.READ)
		if file == null:
			continue
		var header := file.get_buffer(16)
		if header.size() < 16 or header.decode_u32(4) == _sequence[name]:
			continue
		var w: int = SCREENS[name][0]
		var h: int = SCREENS[name][1]
		var pixels := file.get_buffer(w * h * 4)
		if pixels.size() != w * h * 4:
			continue
		_sequence[name] = header.decode_u32(4)
		var image := Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, pixels)
		image.generate_mipmaps()
		(textures[name] as ImageTexture).update(image)
		frames[name] += 1
		light[name] = _mean(pixels, w * h)


## The average colour of a picture, from a few hundred points spread over it.
func _mean(pixels: PackedByteArray, count: int) -> Vector3:
	var step := maxi(count / 600, 1) | 1     # odd, so the points do not line up in columns
	var sum := Vector3.ZERO
	var taken := 0
	for i in range(step / 2, count, step):
		var c := Vector3(pixels[i * 4], pixels[i * 4 + 1], pixels[i * 4 + 2]) / 255.0
		sum += c * c      # close enough to linear light
		taken += 1
	return sum / maxf(taken, 1.0)


func _exit_tree() -> void:
	_stop()
