extends Node
## Knobs, switches, keys and rear circuit breakers that FlyByWire's model can move but nothing in the trainer reads:
## they now turn, click and pop like the rest, and say plainly that nothing hangs on them.

const SKIP := ["SCREW", "CKPTDOOR_TOP", "CKPTDOOR_MID", "CKPTDOOR_BOT", "CKPTDOOR_LEFT", "CKPTDOOR_RIGHT", "_PULLER",
	"_EMIS", "LEVER_", "Press_Arc", "Accu_Press", "yoke_", "HANDL", "throttle", "flaps", "AUTOPILOT", "pedals", "AVATAR"]

var bridge: Node
var sound: Node
var parts := {}                      # node -> {kind, value, target, from, steps}
var _cockpit: Node3D


## `anims` without a control of their own, before the click surfaces are made.
func build(cockpit: Node3D, nodes: Dictionary, controls: Dictionary) -> void:
	_cockpit = cockpit
	var used := {}
	for node: String in controls:
		used[(controls[node] as Dictionary).get("anim", "")] = true
	for anim: String in cockpit._anims:
		if used.has(anim) or not nodes.has(anim) or controls.has(anim):
			continue
		var skip := false
		for word: String in SKIP:
			skip = skip or anim.contains(word)
		if skip or not _shows(nodes[anim]):
			continue
		var kind := ""
		if anim.begins_with("CB_"):
			kind = "breaker"
		elif anim.begins_with("KNOB_"):
			kind = "knob"
		elif anim.begins_with("SWITCH_") or anim.begins_with("LOCK_"):
			kind = "switch"
		elif anim.begins_with("PUSH_"):
			kind = "push"
		if kind == "":
			continue
		parts[anim] = {"kind": kind, "value": 0.0, "target": 0.0, "held": false, "pan": 0.0}
		controls[anim] = {"node": anim, "anim": "", "kind": "loose"}


static func _shows(node: Node3D) -> bool:
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		return true
	return not node.find_children("*", "MeshInstance3D", true, false).is_empty()


func works(node: String) -> bool:
	return parts.has(node)


func grab(node: String) -> void:
	var p: Dictionary = parts[node]
	p["held"] = true
	p["pan"] = 0.0
	if p["kind"] == "push":
		p["target"] = 100.0
		_click("pb1on", node)


func drag(_camera: Camera3D, node: String, relative: Vector2) -> void:
	var p: Dictionary = parts[node]
	if p["kind"] != "knob":
		return
	p["pan"] += (relative.x - relative.y) / 14.0
	while absf(p["pan"]) >= 1.0:
		_turn(node, signf(p["pan"]))
		p["pan"] -= signf(p["pan"])


func release(node: String, clicked: bool) -> void:
	var p: Dictionary = parts[node]
	p["held"] = false
	match p["kind"]:
		"push":
			p["target"] = 0.0
			_click("pb1off", node)
		"switch":
			if clicked:
				p["target"] = 0.0 if p["target"] > 50.0 else 100.0
				_click("lswitch", node)
		"breaker":
			if clicked:
				p["target"] = 0.0 if p["target"] > 50.0 else 100.0
				_click("pb1off" if p["target"] > 50.0 else "pb1on", node)
		"knob":
			if clicked:
				_turn(node, 1.0)


func scroll(node: String, steps: float) -> void:
	if parts[node]["kind"] == "knob":
		_turn(node, signf(steps))


func _turn(node: String, way: float) -> void:
	var p: Dictionary = parts[node]
	var to: float = clampf(p["target"] + way * 5.0, 0.0, 100.0)
	if to != p["target"]:
		p["target"] = to
		_click("smallknob", node)


func _click(event: String, node: String) -> void:
	if sound != null:
		sound.control(event, node)


func reset() -> void:
	for node: String in parts:
		if parts[node]["value"] != 0.0 or parts[node]["target"] != 0.0:
			parts[node].merge({"value": 0.0, "target": 0.0, "held": false}, true)
			_cockpit._pose(node, 0.0)


func describe(node: String) -> String:
	var p: Dictionary = parts[node]
	if p["kind"] == "breaker":
		var bits := node.split("_")
		return "Rear circuit breaker %s, row %s, number %s: %s\nclick to %s. Not simulated: nothing else changes in the trainer." \
				% [bits[1], bits[2], bits[3], "out" if p["target"] > 50.0 else "in", "push it in" if p["target"] > 50.0 else "pull it"]
	var text := node
	for word: String in ["PUSH_", "KNOB_", "SWITCH_", "LOCK_", "OVHD_"]:
		text = text.replace(word, "")
	text = text.replace("AUDIOL", "Captain audio panel").replace("AUDIOR", "F/O audio panel").replace("EFIS_CS_LOUDSPKR", "Captain loudspeaker volume") \
			.replace("EFIS_FO_LOUDSPKR", "F/O loudspeaker volume").replace("RADIO_", "Overhead audio panel ").replace("_", " ")
	var how: String = {"knob": "scroll or drag", "switch": "click", "push": "click"}[p["kind"]]
	return "%s\n%s. It moves, but nothing in the trainer depends on it." % [text, how]


func _process(delta: float) -> void:
	for node: String in parts:
		var p: Dictionary = parts[node]
		if p["value"] == p["target"]:
			continue
		var pace: float = {"push": 1500.0, "switch": 1100.0, "breaker": 750.0, "knob": 260.0}[p["kind"]]
		p["value"] = move_toward(p["value"], p["target"], minf(delta, 0.05) * pace)
		_cockpit._pose(node, p["value"])
