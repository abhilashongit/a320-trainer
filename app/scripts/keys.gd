extends RefCounted
## The keys that can be changed in the main menu. The trainer's own code goes on matching the original keys: a key
## press is first turned into the original key of whatever it is now bound to. Choosing a key that is already in use
## swaps the two, so that no two actions ever share one.

# [group, [[original key, what it does]]]
const GROUPS := [
	["Views", [
		[KEY_1, "Captain's seat"], [KEY_2, "First officer's seat"], [KEY_3, "Overhead panel"],
		[KEY_4, "Captain PFD and ND"], [KEY_5, "F/O PFD and ND"], [KEY_6, "Flight control unit"],
		[KEY_7, "ECAM displays"], [KEY_8, "Central console"], [KEY_9, "Captain EFB"], [KEY_0, "F/O EFB"]]],
	["Thrust and movement", [
		[KEY_F4, "Both levers up"], [KEY_F5, "Both levers down"], [KEY_F6, "Lever 1 (Shift: down)"],
		[KEY_F7, "Lever 2 (Shift: down)"], [KEY_UP, "Step forward"], [KEY_DOWN, "Step back"],
		[KEY_LEFT, "Step left"], [KEY_RIGHT, "Step right"]]],
	["Trainer", [
		[KEY_L, "Time of day"], [KEY_W, "Weather"], [KEY_Q, "Graphics quality"], [KEY_M, "Sound on or off"],
		[KEY_T, "ADIRS alignment speed"], [KEY_H, "Power-up guide"], [KEY_I, "Instructor panel"],
		[KEY_R, "Cold and dark (twice)"], [KEY_F1, "Help"]]],
]
## Keys that keep their own job and cannot be given to anything else.
const RESERVED := [KEY_ESCAPE, KEY_ENTER, KEY_KP_ENTER, KEY_TAB, KEY_SHIFT, KEY_CTRL, KEY_ALT, KEY_META,
		KEY_CAPSLOCK, KEY_EQUAL, KEY_PLUS, KEY_MINUS]

var bound := {}    # original key -> the key now bound to that action, only where they differ


func key_for(action: int) -> int:
	return bound.get(action, action)


func name_of(action: int) -> String:
	var key := key_for(action)
	var arrows := {KEY_UP: "Up", KEY_DOWN: "Down", KEY_LEFT: "Left", KEY_RIGHT: "Right"}
	return arrows.get(key, OS.get_keycode_string(key))


func actions() -> Array:
	var out := []
	for group: Array in GROUPS:
		for row: Array in group[1]:
			out.append(row[0])
	return out


func label_of(action: int) -> String:
	for group: Array in GROUPS:
		for row: Array in group[1]:
			if row[0] == action:
				return row[1]
	return ""


## The original key of whatever the pressed key now does; KEY_NONE if it was moved away and does nothing now.
func original(pressed: int) -> int:
	if bound.is_empty():
		return pressed
	var all := actions()
	for action: int in all:
		if key_for(action) == pressed:
			return action
	return KEY_NONE if pressed in all else pressed


## The same event with the original key in it.
func translate(event: InputEventKey) -> InputEventKey:
	var key := original(event.keycode)
	if key == event.keycode:
		return event
	var out := event.duplicate() as InputEventKey
	out.keycode = key as Key
	return out


## Gives an action a new key. Returns the action that took over the old key, or KEY_NONE.
func bind(action: int, key: int) -> int:
	if key in RESERVED:
		return KEY_NONE
	var old := key_for(action)
	var other := KEY_NONE
	for a: int in actions():
		if a != action and key_for(a) == key:
			other = a
			_put(a, old)
	_put(action, key)
	return other


func _put(action: int, key: int) -> void:
	if action == key:
		bound.erase(action)
	else:
		bound[action] = key


func restore() -> void:
	bound.clear()


func save(config: ConfigFile) -> void:
	if config.has_section("keys"):
		config.erase_section("keys")
	for action: int in bound:
		config.set_value("keys", str(action), bound[action])


func load_from(config: ConfigFile) -> void:
	bound.clear()
	if not config.has_section("keys"):
		return
	var all := actions()
	for entry in config.get_section_keys("keys"):
		if int(entry) in all:
			bind(int(entry), int(config.get_value("keys", entry)))
