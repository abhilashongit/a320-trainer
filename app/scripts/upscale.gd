extends Node
## Smart upscaling. The cockpit is drawn a little smaller than the window and sharpened back to size (MetalFX), with
## every light, shadow and reflection kept. How much smaller follows the machine: when frames take longer than the
## target allows (a warm fanless Mac, the lamps at night, rain, a large window) it is drawn smaller still, and larger
## again once there is time to spare. The size changes in small steps and not often, so that it is hard to notice.
##
## If anything else sets the size (a test, say), it is left alone until the quality level is chosen again.

const TARGET := 1.0 / 49.95            # seconds a frame
# smallest and largest share of the window's width and height, for High, Balanced and Fast
const RANGES := [Vector2(0.58, 0.72), Vector2(0.52, 0.64), Vector2(0.50, 0.50)]
const STEP := 0.035
const LOOK := 1.5                      # seconds of frames each decision rests on
const USUAL_PIXELS := 1440.0 * 900.0   # the window the trainer opens with

var on := true          # off: the cockpit is drawn at the window's full size
var _level := 0
var _set := -1.0
var _range := Vector2(0.58, 0.72)
var _sum := 0.0
var _count := 0
var _spare := 0                        # how many looks in a row have had time to spare
var _wait := 10.0                      # let start-up, or the last change, settle
var _no_larger := 0.0                  # seconds for which a larger size is not tried again
var _since_larger := 1000.0


func _ready() -> void:
	get_viewport().size_changed.connect(func() -> void: start(_level))


## Begins at the largest size of this quality level.
func start(level: int) -> void:
	_level = level
	_range = RANGES[level]
	if is_inside_tree():
		# a large window has many more pixels to fill: it starts, and may go, lower
		var window: Vector2 = get_viewport().get_visible_rect().size
		var share := clampf(sqrt(USUAL_PIXELS / maxf(window.x * window.y, 1.0)), 0.72, 1.0)
		_range = Vector2(maxf(_range.x * share, 0.45), maxf(_range.y * share, 0.5))
		_apply(_range.y if on else 1.0)
	_spare = 0
	_no_larger = 0.0
	_wait = maxf(_wait, 2.0)


## The size now in use, as a share of the window.
func size_now() -> float:
	return _set


func _apply(value: float) -> void:
	get_viewport().scaling_3d_scale = value
	_set = get_viewport().scaling_3d_scale
	_sum = 0.0
	_count = 0


func _process(delta: float) -> void:
	if not on or _set < 0.0 or not is_equal_approx(get_viewport().scaling_3d_scale, _set):
		return
	# a window in the background is slowed down by the system, and a single long frame says nothing about the load
	if not DisplayServer.window_is_focused() or delta > 0.1:
		return
	if _wait > 0.0:
		_wait -= delta
		return
	_sum += delta
	_count += 1
	if _sum < LOOK:
		return
	var mean := _sum / _count
	_no_larger = maxf(_no_larger - _sum, 0.0)
	_since_larger += _sum
	_sum = 0.0
	_count = 0
	if mean > TARGET * 1.02:
		_spare = 0
		if _set > _range.x + 0.001:
			# a larger size that had to be taken back at once is not tried again for a while
			if _since_larger < 12.0:
				_no_larger = 60.0
			_apply(maxf(_set - (STEP * 2.0 if mean > TARGET * 1.25 else STEP), _range.x))
			_wait = 0.5
	elif mean < TARGET * 0.89:
		_spare += 1
		if _spare >= 4 and _no_larger <= 0.0 and _set < _range.y - 0.001:
			_spare = 0
			_since_larger = 0.0
			_apply(minf(_set + STEP, _range.y))
			_wait = 0.5
	else:
		_spare = 0
