extends RefCounted
const LEFT = -2
const RIGHT = -3
const NONE = -1
const Keys = preload("res://src/bindings.gd")
const PAD := 2
var binds := Keys.new()

var slots := [LEFT, NONE]
var stick_ready := {}
var reconnect := -1


static func label(id: int) -> String:
	if id == LEFT:
		return "KEYBOARD 1"
	if id == RIGHT:
		return "KEYBOARD 2"
	if id == NONE:
		return "JOIN"
	return "PAD " + str(id + 1)


static func axis(v: float) -> float:
	return signf(v) * clampf((absf(v) - .13) / .87, 0., 1.)


static func key(k: int) -> float:
	return 1. if Input.is_physical_key_pressed(k) else 0.


func hint(slot: int, action: String) -> String:
	return binds.label(PAD if slot >= 0 else int(slot == RIGHT), Keys.ACTIONS.find(action))


func poll(i: int, manual := false, building := false) -> Array:
	var id: int = slots[i]
	if id == NONE:
		return [0., 0., 0., 0., 0., false, Vector2.ZERO, false, false]
	if id < 0:
		var k: Array = binds.mapping[int(id == RIGHT)]
		return [
			key(k[0]), key(k[1]), key(k[3]) - key(k[2]), key(k[5]) - key(k[4]),
			key(k[7]) - key(k[6]), key(k[8]) > 0.,
			Vector2(key(k[19]) - key(k[18]), key(k[21]) - key(k[20])),
			key(k[9]) > 0., manual and key(k[15]) > 0.
		]
	var pad: Array = binds.mapping[PAD]
	var turn := axis(Input.get_joy_axis(id, JOY_AXIS_LEFT_X))
	var pitch := -axis(Input.get_joy_axis(id, JOY_AXIS_LEFT_Y))
	var roll := int(Input.is_joy_button_pressed(id, pad[7])) - int(Input.is_joy_button_pressed(id, pad[6]))
	var gas := maxf(0., axis(Input.get_joy_axis(id, JOY_AXIS_TRIGGER_RIGHT)))
	var brake := maxf(0., axis(Input.get_joy_axis(id, JOY_AXIS_TRIGGER_LEFT)))
	var look := Vector2(axis(Input.get_joy_axis(id, JOY_AXIS_RIGHT_X)), axis(Input.get_joy_axis(id, JOY_AXIS_RIGHT_Y)))
	# D-pad driving aids only apply while their original buttons are free.
	if not manual and pad[14] == JOY_BUTTON_DPAD_UP and Input.is_joy_button_pressed(id, pad[14]):
		gas = 1.
	if not manual and pad[13] == JOY_BUTTON_DPAD_DOWN and Input.is_joy_button_pressed(id, pad[13]):
		brake = 1.
	if not building and pad[17] == JOY_BUTTON_DPAD_LEFT and Input.is_joy_button_pressed(id, pad[17]):
		turn = -1.
	if not building and pad[16] == JOY_BUTTON_DPAD_RIGHT and Input.is_joy_button_pressed(id, pad[16]):
		turn = 1.
	return [gas, brake, turn, pitch, roll, Input.is_joy_button_pressed(id, pad[8]), look,
		Input.is_joy_button_pressed(id, pad[9]), manual and Input.is_joy_button_pressed(id, pad[15])]


func released_hud(e: InputEvent, owner: int) -> bool:
	var index := Keys.ACTIONS.find("hud")
	if e is InputEventJoypadButton and not e.pressed and owner >= 0:
		return e.device == owner and e.button_index == binds.mapping[PAD][index]
	if e is InputEventKey and not e.pressed and owner in [LEFT,RIGHT]:
		var code: int = e.physical_keycode if e.physical_keycode else e.keycode
		return code == binds.mapping[int(owner == RIGHT)][index]
	return false


func ride_event(e: InputEvent, solo: bool) -> Array:
	var id := NONE
	var at := -1
	if e is InputEventKey and e.pressed and not e.echo:
		var code: int = e.physical_keycode if e.physical_keycode else e.keycode
		if code in [KEY_ESCAPE, KEY_F11]:
			return [LEFT, "pause" if code == KEY_ESCAPE else "fullscreen"]
		for column in 2:
			at = binds.mapping[column].find(code)
			if at >= 0:
				id = LEFT if column == 0 else RIGHT
				break
	elif e is InputEventJoypadButton and e.pressed:
		if e.button_index == JOY_BUTTON_START:
			return [e.device, "pause"]
		at = binds.mapping[PAD].find(e.button_index)
		if at >= 0:
			id = e.device
	elif e is InputEventJoypadMotion and e.axis <= JOY_AXIS_TRIGGER_RIGHT:
		var magnitude: float = e.axis_value if e.axis >= JOY_AXIS_TRIGGER_LEFT else absf(e.axis_value)
		if magnitude > .29:
			id = e.device
	var action: String = Keys.ACTIONS[at] if at >= 0 else ""
	# Join and menu controls do not own the driver's seat. Deliberate input
	# may take over a single local rider, never another player's split view.
	if solo and id != NONE and action != "hud":
		slots[0] = id
	return [id, action if action in Keys.COMMANDS else ""]


func event(e: InputEvent) -> Array:
	var cmd := ""
	var id := NONE
	if e is InputEventJoypadButton and e.pressed:
		id = e.device
		cmd = (
			{
				JOY_BUTTON_A: "ok",
				JOY_BUTTON_B: "back",
				JOY_BUTTON_START: "pause",
				JOY_BUTTON_Y: "reset",
				JOY_BUTTON_X: "cam",
				JOY_BUTTON_LEFT_STICK: "tow",
				JOY_BUTTON_BACK: "hud",
				JOY_BUTTON_LEFT_SHOULDER: "prev_tab",
				JOY_BUTTON_RIGHT_SHOULDER: "next_tab",
				JOY_BUTTON_DPAD_DOWN: "down",
				JOY_BUTTON_DPAD_UP: "up",
				JOY_BUTTON_DPAD_LEFT: "left",
				JOY_BUTTON_DPAD_RIGHT: "right"
			}
			. get(e.button_index, "")
		)
	elif e is InputEventJoypadMotion and e.axis in [JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y]:
		id = e.device
		var k := Vector2i(id, e.axis)
		if absf(e.axis_value) < .31:
			stick_ready[k] = true
		if absf(e.axis_value) > .67 and stick_ready.get(k, true):
			stick_ready[k] = false
			if e.axis == JOY_AXIS_LEFT_X:
				cmd = "left" if e.axis_value < 0 else "right"
			else:
				cmd = "up" if e.axis_value < 0 else "down"
	elif e is InputEventKey and e.pressed and not e.echo:
		var code: int = e.physical_keycode if e.physical_keycode else e.keycode
		id = (
			RIGHT
			if code in [KEY_M, KEY_N, KEY_O, KEY_U, KEY_KP_ENTER, KEY_BRACKETLEFT, KEY_BRACKETRIGHT]
			else LEFT
		)
		match code:
			KEY_Q: cmd = "prev_tab"
			KEY_E: cmd = "next_tab"
			KEY_UP, KEY_W:
				cmd = "up"
			KEY_DOWN, KEY_S:
				cmd = "down"
			KEY_LEFT, KEY_A:
				cmd = "left"
			KEY_RIGHT, KEY_D:
				cmd = "right"
			KEY_ENTER, KEY_SPACE, KEY_KP_ENTER, KEY_M:
				cmd = "ok"
			KEY_ESCAPE:
				cmd = "pause"
			KEY_R, KEY_O:
				cmd = "reset"
			KEY_C, KEY_N:
				cmd = "cam"
			KEY_T, KEY_U:
				cmd = "tow"
			KEY_F:
				cmd = "gate"
			KEY_G:
				cmd = "clutch"
			KEY_BACKSPACE:
				cmd = "back"
			KEY_1, KEY_BRACKETLEFT:
				cmd = "shift_down"
			KEY_2, KEY_BRACKETRIGHT:
				cmd = "shift_up"
			KEY_H:
				cmd = "hud"
			KEY_F11:
				cmd = "fullscreen"
	return [id, cmd]
