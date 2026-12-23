extends RefCounted
const LEFT = -2
const RIGHT = -3
const NONE = -1
const Keys = preload("res://src/input/bindings.gd")
const PAD := 2
const Driver = preload("res://src/input/DriverInput.cs")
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
	return Driver.Axis(v)


static func key(k: int) -> float:
	return Driver.Physical(k)


func hint(slot: int, action: String) -> String:
	return binds.label(PAD if slot >= 0 else int(slot == RIGHT), Keys.ACTIONS.find(action))


func poll(i: int, manual := false, building := false) -> Array:
	return binds.driver.Poll(slots[i], manual, building)


func released_hud(e: InputEvent, owner: int) -> bool:
	return binds.driver.HudReleased(e, owner)


func ride_event(e: InputEvent, solo: bool) -> Array:
	return binds.driver.Command(e, solo, slots)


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
