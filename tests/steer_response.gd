extends SceneTree

# A level lane keeps slope and wind out of the comparison. Retain per-wheel
# deformation, load transfer, production controller mapping and clutch logic.
const Machine = preload("res://src/simulation/vehicles/machine.gd")
const Sand = preload("res://src/simulation/terrain/sand.gd")
const Controls = preload("res://src/input/controls.gd")
const DT := 1. / 120.
const PAD := 6
const SPEED := 75. * .44704
var failures := 0
var checks := 0
var controls := Controls.new()


class Lane:
	extends Sand

	func base(_x: float, _z: float) -> float:
		return 0.

	func sheet(_x: float, _z: float) -> Vector2:
		return Vector2(0., .78)


func expect(ok: bool, kind: int, label: String):
	checks += 1
	if not ok:
		printerr("FAIL model %d %s" % [kind, label])
		failures += 1


func axis(channel: JoyAxis, value: float):
	var motion := InputEventJoypadMotion.new()
	motion.device = PAD
	motion.axis = channel
	motion.axis_value = value
	Input.parse_input_event(motion)


func lever(value: bool):
	var button := InputEventJoypadButton.new()
	button.device = PAD
	button.button_index = JOY_BUTTON_A
	button.pressed = value
	Input.parse_input_event(button)


func _initialize():
	controls.slots = [PAD, -1]
	var lane := Lane.new()
	axis(JOY_AXIS_TRIGGER_RIGHT, 1.)
	for kind in 6:
		var turn := run(lane, kind, 1., false)
		# The gamepad has a .13 dead zone. Half of the usable travel
		# therefore needs a .565 hardware reading.
		var half := run(lane, kind, .565, true)
		var full := run(lane, kind, 1., true)
		print("  Model %d, 75 mph, travel %.1f, A slip half/full %.1f/%.1f, held %.2f s" % [
			kind, turn.path, half.peak, full.peak, full.held * DT
		])
		expect(turn.lock > 10. and turn.entry > 5.5, kind, "responds within half a second")
		expect(turn.path > 29. and turn.peak < 18., kind, "changes course under full power")
		expect(full.peak > half.peak + 4., kind, "deeper slide from more stick")
		expect(full.path > half.path + 2., kind, "steering changes the actual drift line")
		expect(full.held > 66 and full.speed > 19., kind, "sustained powered slide")
	axis(JOY_AXIS_TRIGGER_RIGHT, 0.)
	Input.flush_buffered_events()
	print("Steer response: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)


func run(s: Lane, kind: int, turn: float, slide: bool) -> Dictionary:
	s.reseed(0)
	var m := Machine.new(s, kind)
	m.spawn(Vector2.ZERO)
	m.v.z = SPEED
	for tire in m.wheels:
		tire.speed = SPEED / tire.radius
	var result := {"path": 0., "entry": 0., "lock": 0., "peak": 0., "held": 0, "speed": 0.}
	var slip := 0.
	for i in 408:
		if i == 24 or i == 228:
			axis(JOY_AXIS_LEFT_X, turn if i == 24 else 0.)
		if i == 48 or i == 228:
			lever(slide and i == 48)
		Input.flush_buffered_events()
		var a := controls.poll(0)
		m.step(DT, a[0], a[1], a[2], a[3], a[4], a[5])
		s.settle(DT)
		var course := -atan2(m.v.x, m.v.z)
		var yaw := -atan2(m.basis.z.x, m.basis.z.z)
		slip = rad_to_deg(wrapf(yaw - course, -PI, PI))
		if i == 83:
			result.entry = rad_to_deg(course)
		if i < 228:
			result.path = rad_to_deg(course)
			result.lock = maxf(result.lock, rad_to_deg(absf(m.steer)))
			result.peak = maxf(result.peak, slip)
			result.speed = m.v.length()
			if slip > 12. and m.powerslide > .7:
				result.held += 1
	expect(m.crash_count == 0 and m.basis.y.y > .91 and absf(slip) < 4.,
		kind, "stable release (stick %.3f, A %s)" % [turn, slide])
	return result
