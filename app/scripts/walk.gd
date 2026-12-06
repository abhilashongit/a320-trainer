extends RefCounted
## Moving about the flight deck with the arrow keys: up and down step forward and back, left and right step
## sideways, and with Shift the up and down keys raise and lower the head. The head is a small ball that cannot
## pass through any part of the cockpit, and it stays inside the flight deck.

const SPEED := 0.55                    # metres a second
const PICKUP := 12.0                   # how quickly the head gets up to speed and comes to rest, per second
const HEAD := 0.045                    # metres from the eye to anything solid
const STRIDE := 0.008                  # the longest single move that is checked
# the space the head may be in; model space: +x captain's side, +y up, +z nose
const LOW := Vector3(-0.98, 1.42, 9.85)
const HIGH := Vector3(0.98, 2.62, 11.62)

var camera: Camera3D
var velocity := Vector3.ZERO
var _ball := SphereShape3D.new()


func setup(eye: Camera3D) -> void:
	camera = eye


## Arrow keys now held, as their own key events reported them: keycode -> true. Kept here rather than read from
## the global key state, which can be left believing a modifier is still down (Command or Option released while
## another app had the keyboard), and would then hold the head still.
static var arrows := {}


## Records an arrow key event. True if it was one.
static func note(event: InputEventKey) -> bool:
	if not event.keycode in [KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT]:
		return false
	if event.pressed and (event.alt_pressed or event.meta_pressed or event.ctrl_pressed):
		arrows.erase(event.keycode)   # with these the arrows turn the head instead, or belong to the system
		return true
	if event.pressed:
		arrows[event.keycode] = true
	else:
		arrows.erase(event.keycode)
	return true


static func release_all() -> void:
	arrows.clear()


## The way the keys now held point: x sideways to the right, y up, z forward; zero if none are held.
static func held() -> Vector3:
	var along := float(arrows.has(KEY_UP)) - float(arrows.has(KEY_DOWN))
	var across := float(arrows.has(KEY_RIGHT)) - float(arrows.has(KEY_LEFT))
	if Input.is_key_pressed(KEY_SHIFT):
		return Vector3(across, along, 0.0)
	return Vector3(across, 0.0, along)


## Moves the head for one frame. "wish" is the direction asked for, as held() gives it. True if the head moved.
func step(delta: float, wish: Vector3) -> bool:
	var yaw := Basis(Vector3.UP, camera.rotation.y)
	var target := yaw * Vector3(wish.x, 0.0, -wish.z) + Vector3(0.0, wish.y, 0.0)
	target = target.limit_length(1.0) * SPEED
	var time := minf(delta, 0.05)
	velocity = velocity.lerp(target, 1.0 - exp(-time * PICKUP))
	if wish == Vector3.ZERO and velocity.length() < 0.01:
		velocity = Vector3.ZERO
		return false
	var from := camera.position
	var to := _slide(from, velocity * time)
	camera.position = to
	return from.distance_to(to) > 0.00001


## As far along "motion" as the head can go, in strides too short to step over a panel. Where something is in the
## way it slides along it, one direction at a time, so that a pilot brushing a panel is not stopped dead.
func _slide(from: Vector3, motion: Vector3) -> Vector3:
	var strides := maxi(int(ceil(motion.length() / STRIDE)), 1)
	var part := motion / strides
	var at := from
	for i in strides:
		var next := _try(at, part)
		if next == at and part.y == 0.0:
			# something low in the way (the headrest beside a pilot's ear): the head rides up over it
			next = _try(at, part + Vector3.UP * part.length())
		elif next == at and part.y < 0.0 and part.x == 0.0 and part.z == 0.0:
			# ducking onto the headrest behind: the head first comes forward, clear of it, and then goes down
			next = _try(at, Vector3.BACK * part.length())
		if next == at:
			for axis: Vector3 in [Vector3.RIGHT, Vector3.UP, Vector3.BACK]:
				var side := axis * part.dot(axis)
				if side.length() > 0.000001:
					next = _try(next, side)
		at = next
	return at


## One stride: where it ends, or "from" if it cannot be taken.
func _try(from: Vector3, motion: Vector3) -> Vector3:
	# never further out of bounds than the head already is (a panel view may start just outside)
	var to := (from + motion).clamp(LOW.min(from), HIGH.max(from))
	if to.distance_to(from) < 0.000001:
		return from
	# a close-up view can begin nearer to a panel than the head's own size: it may then come no nearer still
	for share: float in [1.0, 0.8, 0.6, 0.4, 0.2]:
		if _clear(from, HEAD * share):
			return to if _clear(to, HEAD * share) else from
	# touching something: move only if nothing lies across the path
	var ray := PhysicsRayQueryParameters3D.create(from, to + (to - from).normalized() * HEAD * 0.5, 1)
	return to if camera.get_world_3d().direct_space_state.intersect_ray(ray).is_empty() else from


func _clear(at: Vector3, radius: float) -> bool:
	_ball.radius = radius
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = _ball
	query.transform = Transform3D(Basis.IDENTITY, at)
	query.collision_mask = 1
	return camera.get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty()
