extends RefCounted

# Stable action names go on disk. Menu navigation remains available even
# when the rider assigns Enter, Space, or the D-pad to a different action.
const FILE := "user://controls.cfg"
const ACTIONS := [
	"gas", "brake", "left", "right", "nose_up", "nose_down", "lean_left", "lean_right",
	"drift", "look_back", "cam", "reset", "tow", "shift_down", "shift_up", "clutch",
	"gate", "undo", "look_left", "look_right", "look_up", "look_down", "hud"
]
const LABELS := [
	"Throttle", "Brake / Reverse", "Steer / Yaw left", "Steer / Yaw right", "Nose up", "Nose down",
	"Lean / Roll left", "Lean / Roll right", "Rear brake / Drift / Whip", "Look back", "Cycle camera",
	"Recover", "Tow / Release", "Shift down", "Shift up", "Clutch", "Place gate", "Undo gate",
	"Look left", "Look right", "Look up", "Look down", "Toggle HUD"
]
const COMMANDS := ["cam", "reset", "tow", "shift_down", "shift_up", "gate", "undo", "hud"]
const SECTIONS := ["keyboard1", "keyboard2", "gamepad"]
const DEFAULTS := [
	[KEY_W, KEY_S, KEY_A, KEY_D, KEY_Q, KEY_E, KEY_Z, KEY_X, KEY_SHIFT, KEY_V, KEY_C, KEY_R,
		KEY_T, KEY_1, KEY_2, KEY_G, KEY_F, KEY_BACKSPACE, KEY_3, KEY_4, KEY_5, KEY_6, KEY_H],
	[KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT, KEY_I, KEY_K, KEY_J, KEY_L, KEY_P, KEY_B, KEY_N,
		KEY_O, KEY_U, KEY_BRACKETLEFT, KEY_BRACKETRIGHT, KEY_PERIOD, KEY_BACKSLASH, KEY_DELETE,
		KEY_KP_4, KEY_KP_6, KEY_KP_8, KEY_KP_2, KEY_KP_0],
	[-1, -2, -3, -4, -5, -6, JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER,
		JOY_BUTTON_A, JOY_BUTTON_B, JOY_BUTTON_X, JOY_BUTTON_Y, JOY_BUTTON_LEFT_STICK,
		JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_DPAD_UP, JOY_BUTTON_RIGHT_STICK,
		JOY_BUTTON_DPAD_RIGHT, JOY_BUTTON_DPAD_LEFT, -7, -8, -9, -10, JOY_BUTTON_BACK]
]
const AXES := ["RT", "LT", "LS left", "LS right", "LS down", "LS up", "RS left", "RS right", "RS up", "RS down"]
const BUTTONS := {JOY_BUTTON_A:"A", JOY_BUTTON_B:"B", JOY_BUTTON_X:"X", JOY_BUTTON_Y:"Y",
	JOY_BUTTON_LEFT_SHOULDER:"LB", JOY_BUTTON_RIGHT_SHOULDER:"RB", JOY_BUTTON_LEFT_STICK:"L3",
	JOY_BUTTON_RIGHT_STICK:"R3", JOY_BUTTON_BACK:"View", JOY_BUTTON_DPAD_LEFT:"D-pad left",
	JOY_BUTTON_DPAD_RIGHT:"D-pad right", JOY_BUTTON_DPAD_UP:"D-pad up", JOY_BUTTON_DPAD_DOWN:"D-pad down"}
var mapping: Array = DEFAULTS.duplicate(true)
var row := 0
var col := 0
var capturing := false
var message := ""
var path := ""


func begin(id: int):
	col = 2 if id >= 0 else int(id == -3)
	row = 6 if col == 2 else 0
	capturing = false
	message = ""


func label(column: int, index: int) -> String:
	var code: int = mapping[column][index]
	if column == 2:
		return AXES[-1 - code] if code < 0 else BUTTONS.get(code, "Button %d" % code)
	var localized := code if DisplayServer.get_name() == "headless" else DisplayServer.keyboard_get_keycode_from_physical(code as Key)
	return OS.get_keycode_string(localized if localized else code)


static func allowed(column: int, index: int, code: int) -> bool:
	if column == 2:
		if DEFAULTS[2][index] < 0:
			return code == DEFAULTS[2][index]
		return code in BUTTONS or (code >= JOY_BUTTON_MISC1 and code <= JOY_BUTTON_TOUCHPAD)
	return code > 0 and code < KEY_UNKNOWN and code not in [KEY_ESCAPE, KEY_F11] and OS.get_keycode_string(code) != ""


func read(file: String):
	path = file
	var config := ConfigFile.new()
	if not FileAccess.file_exists(file) or config.load(file) != OK:
		return
	var next := DEFAULTS.duplicate(true)
	var seen := {}
	for column in 3:
		if column == 2:
			seen.clear()
		for i in ACTIONS.size():
			var v = config.get_value(SECTIONS[column], ACTIONS[i], DEFAULTS[column][i])
			if typeof(v) != TYPE_INT or not allowed(column, i, v) or seen.has(v):
				return
			seen[v] = true
			next[column][i] = v
	mapping = next


func save():
	if not path:
		return
	var config := ConfigFile.new()
	for column in 3:
		for i in ACTIONS.size():
			config.set_value(SECTIONS[column], ACTIONS[i], mapping[column][i])
	if config.save(path) != OK:
		message = "Changes apply for this session only. Could not write the controls file."


func assign(code: int):
	if not allowed(col, row, code):
		message = "Reserved control. Try another."
		return
	var old: int = mapping[col][row]
	message = LABELS[row] + " updated"
	for column in ([2] if col == 2 else [0, 1]):
		var other: int = mapping[column].find(code)
		if other >= 0 and code != old:
			mapping[column][other] = old
			message = "Swapped with " + LABELS[other] + " on " + ["Keyboard 1", "Keyboard 2", "Gamepad"][column]
	mapping[col][row] = code
	capturing = false
	save()


func capture(e: InputEvent):
	if e is InputEventKey and e.pressed and not e.echo:
		var code: int = e.physical_keycode if e.physical_keycode else e.keycode
		if code == KEY_ESCAPE:
			capturing = false
			message = ""
		elif col != 2:
			assign(code)
	elif e is InputEventJoypadButton and e.pressed:
		if e.button_index == JOY_BUTTON_START:
			capturing = false
			message = ""
		elif col == 2:
			assign(e.button_index)


func navigate(cmd: String):
	message = ""
	match cmd:
		"left", "right":
			col = posmod(col + (1 if cmd == "right" else -1), 3)
		"up", "down":
			row = posmod(row + (1 if cmd == "down" else -1), ACTIONS.size() + 1)
		"ok":
			if row == ACTIONS.size():
				mapping = DEFAULTS.duplicate(true)
				message = "Both keyboards and gamepad restored"
				save()
			elif mapping[col][row] < 0:
				message = "Analog axes are fixed. Change the layout in Steam Input."
			else:
				capturing = true
