extends RefCounted
const LEFT = -2
const RIGHT = -3
const NONE = -1
const KEYS = [
	[KEY_W, KEY_S, KEY_A, KEY_D, KEY_Q, KEY_E, KEY_Z, KEY_X, KEY_SHIFT, KEY_V],
	[KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT, KEY_I, KEY_K, KEY_J, KEY_L, KEY_P, KEY_B]
]

var slots := [LEFT, NONE]
var stick_ready := {}
var reconnect := -1


static func label(id: int) -> String:
	if id == LEFT:
		return "WASD"
	if id == RIGHT:
		return "ARROWS"
	if id == NONE:
		return "JOIN"
	return "PAD " + str(id + 1)


static func axis(v: float) -> float:
	return signf(v) * clampf((absf(v) - .13) / .87, 0., 1.)


static func key(k: int) -> float:
	return 1. if Input.is_physical_key_pressed(k) else 0.


func poll(i: int, manual := false, building := false) -> Array:
	var id: int = slots[i]
	if id == NONE:
		return [0., 0., 0., 0., 0., false, Vector2.ZERO, false]
	if id < 0:
		var k: Array = KEYS[0 if id == LEFT else 1]
		return [
			key(k[0]),
			key(k[1]),
			key(k[3]) - key(k[2]),
			key(k[5]) - key(k[4]),
			key(k[7]) - key(k[6]),
			key(k[8]) > 0,
			Vector2.ZERO,
			key(k[9]) > 0,
			manual and key(KEY_G if id == LEFT else KEY_PERIOD) > 0
		]
	var turn := axis(Input.get_joy_axis(id, JOY_AXIS_LEFT_X))
	var pitch := -axis(Input.get_joy_axis(id, JOY_AXIS_LEFT_Y))
	var roll := (
		int(Input.is_joy_button_pressed(id, JOY_BUTTON_RIGHT_SHOULDER))
		- int(Input.is_joy_button_pressed(id, JOY_BUTTON_LEFT_SHOULDER))
	)
	var gas := maxf(0., axis(Input.get_joy_axis(id, JOY_AXIS_TRIGGER_RIGHT)))
	var brake := maxf(0., axis(Input.get_joy_axis(id, JOY_AXIS_TRIGGER_LEFT)))
	var look := Vector2(
		axis(Input.get_joy_axis(id, JOY_AXIS_RIGHT_X)),
		axis(Input.get_joy_axis(id, JOY_AXIS_RIGHT_Y))
	)
	if not manual and Input.is_joy_button_pressed(id, JOY_BUTTON_DPAD_UP):
		gas = 1.
	if not manual and Input.is_joy_button_pressed(id, JOY_BUTTON_DPAD_DOWN):
		brake = 1.
	if not building and Input.is_joy_button_pressed(id, JOY_BUTTON_DPAD_LEFT):
		turn = -1.
	if not building and Input.is_joy_button_pressed(id, JOY_BUTTON_DPAD_RIGHT):
		turn = 1.
	return [
		gas,
		brake,
		turn,
		pitch,
		roll,
		Input.is_joy_button_pressed(id, JOY_BUTTON_A),
		look,
		Input.is_joy_button_pressed(id, JOY_BUTTON_B),
		manual and Input.is_joy_button_pressed(id, JOY_BUTTON_RIGHT_STICK)
	]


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
