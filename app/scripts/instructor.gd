extends PanelContainer
## Instructor panel for the flight warning system: pull the FWC breakers, inject faults and run the sound
## and lights check. The resulting messages appear on the upper ECAM. Open and close it with I.

# name shown, number of the FWC (0 for the other units), variable that injects its fault
const UNITS := [["FWC 1", 1, "TRAINER_FWS_FAULT_FWC_1"], ["FWC 2", 2, "TRAINER_FWS_FAULT_FWC_2"],
	["SDAC 1", 0, "TRAINER_FWS_FAULT_SDAC_1"], ["SDAC 2", 0, "TRAINER_FWS_FAULT_SDAC_2"],
	["ECP", 0, "TRAINER_FWS_FAULT_ECP"]]
const BREAKER := ["", "F01 on 49VU", "Q7 on 121VU"]
const SUPPLY := {"FWC 1": "ELEC_AC_ESS_BUS_IS_POWERED", "FWC 2": "ELEC_AC_2_BUS_IS_POWERED",
	"SDAC 1": "ELEC_AC_ESS_BUS_IS_POWERED", "SDAC 2": "ELEC_AC_2_BUS_IS_POWERED"}
# the parts of the sound and lights check, numbered as the systems process reports them
const CHECK_STEPS := ["", "continuous repetitive chime, MASTER WARN", "single chime, MASTER CAUT",
	"cavalry charge (autopilot off)", "triple click", "C chord (altitude alert)", "stall warning",
	"radio altitude and approach call-outs", "ground proximity voices", "side-stick priority and dual input",
	"cabin call and SELCAL buzzer", "annunciator light test"]

var _bridge: Node
var _rows: Array[Dictionary] = []
var _status := Label.new()
var _check_button: Button
var _check_state: Label


static func variables() -> Array[String]:
	var list: Array[String] = ["TRAINER_FWC_SELF_TEST_REMAINING", "TRAINER_FWS_MSG_FWC", "TRAINER_FWS_MSG_SDAC"]
	for n in [1, 2]:
		for what: String in ["SELF_TEST", "FAILED", "CB_PULLED", "RUN_S"]:
			list.append("TRAINER_FWC_%d_%s" % [n, what])
		list.append("FWC_%d_HEALTHY" % n)
	for unit: Array in UNITS:
		list.append(unit[2])
	list.append_array(["TRAINER_CHECK_RUN", "TRAINER_CHECK_STEP"])
	return list


func setup(bridge: Node) -> void:
	_bridge = bridge
	var back := StyleBoxFlat.new()
	back.bg_color = Color(0.04, 0.05, 0.06, 0.9)
	back.set_corner_radius_all(8)
	back.set_content_margin_all(14)
	add_theme_stylebox_override("panel", back)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	add_child(column)
	column.add_child(_text("Instructor: flight warning system        I to close", 16))
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 6)
	column.add_child(grid)
	for unit: Array in UNITS:
		var row := {"name": unit[0], "fwc": unit[1], "fault": unit[2]}
		grid.add_child(_text(unit[0], 14))
		row["state"] = _text("", 14)
		(row["state"] as Label).custom_minimum_size.x = 190
		grid.add_child(row["state"])
		if unit[1] > 0:
			row["breaker"] = _button(_toggle.bind("TRAINER_FWC_%d_CB_PULLED" % unit[1]))
			grid.add_child(row["breaker"])
		else:
			grid.add_child(Control.new())
		row["button"] = _button(_toggle.bind(unit[2]))
		grid.add_child(row["button"])
		_rows.append(row)
	_status.add_theme_font_size_override("font_size", 14)
	column.add_child(_status)
	column.add_child(_text("Breakers: FWC 1 %s, FWC 2 %s.\nReset: pull, push, then wait 50 s." % [BREAKER[1], BREAKER[2]], 12))
	column.add_child(HSeparator.new())
	column.add_child(_text("Sound and lights check (trainer aid)", 15))
	column.add_child(_text("The real power-up test is silent. This plays each alert in turn,\nthen tests the annunciator lights. Lights need electrical power.", 12))
	var check := HBoxContainer.new()
	check.add_theme_constant_override("separation", 12)
	column.add_child(check)
	_check_button = _button(_toggle.bind("TRAINER_CHECK_RUN"))
	check.add_child(_check_button)
	_check_state = _text("", 13)
	check.add_child(_check_state)
	visible = false


func _text(text: String, size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", size)
	return label


func _button(action: Callable) -> Button:
	var button := Button.new()
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_size_override("font_size", 13)
	button.custom_minimum_size.x = 104
	button.pressed.connect(action)
	return button


func _toggle(variable: String) -> void:
	_bridge.set_value(variable, 0.0 if _bridge.value(variable) > 0.5 else 1.0)


func _on(variable: String) -> bool:
	return _bridge.value(variable) > 0.5


func _process(_delta: float) -> void:
	if not visible:
		return
	for row: Dictionary in _rows:
		var fault := _on(row["fault"])
		var supplied: bool = not SUPPLY.has(row["name"]) or _on(SUPPLY[row["name"]])
		var state := "fault injected" if fault else "normal"
		var n: int = row["fwc"]
		if n > 0:
			var pulled := _on("TRAINER_FWC_%d_CB_PULLED" % n)
			(row["breaker"] as Button).text = "Push C/B" if pulled else "Pull C/B"
			if pulled:
				state = "C/B pulled"
			elif not supplied:
				state = "no supply"
			elif _on("TRAINER_FWC_%d_FAILED" % n):
				state = "FAILED" + ("" if fault else " (reset needed)")
			elif _on("TRAINER_FWC_%d_SELF_TEST" % n):
				var left := ceili(50.0 - _bridge.value("TRAINER_FWC_%d_RUN_S" % n))
				state = "power-up test, %d s" % left
			elif _on("FWC_%d_HEALTHY" % n):
				state = "operating"
		elif not supplied:
			state = "no supply"
		(row["state"] as Label).text = state
		(row["button"] as Button).text = "Clear fault" if fault else "Inject fault"
	var master := "normal"
	var one := _on("FWC_1_HEALTHY")
	var two := _on("FWC_2_HEALTHY")
	if not one and not two:
		master = "no aural warnings, no master lights"
	elif not one or not two:
		master = "half of each master light"
	_status.text = "Warnings now: %s" % master
	var running := _on("TRAINER_CHECK_RUN")
	_check_button.text = "Stop check" if running else "Run check"
	var step := clampi(roundi(_bridge.value("TRAINER_CHECK_STEP")), 0, CHECK_STEPS.size() - 1)
	_check_state.text = "%d of %d: %s" % [step, CHECK_STEPS.size() - 1, CHECK_STEPS[step]] if running and step > 0 else ""
