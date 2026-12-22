extends RefCounted
const Machine = preload("res://src/machine.gd")
const LABELS := ["Off", "Light", "Adaptive", "Strong"]
const POWER := [0., .48, 1., 1.48]
var delay := 0.
var texture := Vector2.ZERO
var previous_load := 0.


func reset():
	delay = 0.
	texture = Vector2.ZERO
	previous_load = 0.


# X and Y are high- and low-frequency motor amplitudes. Z is duration.
func pulse(m: Machine, previous_impact: float, dt: float, setting: int) -> Vector3:
	var gain: float = POWER[setting]
	delay -= dt
	if not setting:
		return Vector3.ZERO
	if m.impact > maxf(.16, previous_impact + .025):
		var shock := smoothstep(.14, .98, m.impact)
		delay = .095 + .09 * shock
		return Vector3(.27 * shock * gain, minf(.94, .6 * shock * gain), delay * .72)
	if not m.grounded or m.disabled > 0.:
		texture = Vector2.ZERO
		previous_load = 0.
		return Vector3.ZERO
	var speed := Vector2(m.v.x, m.v.z).length()
	var roll := smoothstep(1.6, 16., speed)
	var shear := 0.
	var bump := 0.
	for wheel: Machine.Tire in m.wheels:
		if wheel.contact:
			var support := smoothstep(0., m.mass * Machine.G * .28, wheel.force)
			shear = maxf(shear, smoothstep(4., 21., absf(wheel.slip)) * support)
			bump = maxf(bump, wheel.strike * support)
	var spin := shear * smoothstep(.28, .94, absf(m.throttle))
	var rough := clampf(m.surface_pulse * .6 + m.side_load * .45 + bump, 0., 1.)
	var load := clampf(m.sand_work, 0., 1.)
	var edge := maxf(0., load - previous_load)
	previous_load = lerpf(previous_load, load, 1. - exp(-dt * 11.))
	var grain := (.026 * load + .11 * rough + .09 * edge) * roll
	var weight := (.018 * load + .052 * rough + .08 * edge) * roll
	# Crust chatters through the small motor, a loaded sidewall
	# sends a slower thump. Suppress both near walking speed.
	var catch := 0.
	var soft := 0.
	for wheel: Machine.Tire in m.wheels:
		if wheel.contact:
			catch = maxf(catch, minf(1., wheel.caught))
			soft = maxf(soft, wheel.loose)
	grain *= 1.23 - .46 * soft
	weight += roll * (.057 * catch + .023 * soft * rough)
	var goal := Vector2(grain + spin * .104, weight + .024 * spin)
	texture = texture.lerp(goal, 1. - exp(-dt * 26.))
	if delay > 0. or texture.length() * gain < .017:
		return Vector3.ZERO
	delay = .16 - .075 * maxf(roll * rough, spin)
	return Vector3(texture.x * gain, texture.y * gain, .03 + .018 * rough)
