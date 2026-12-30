extends RefCounted
## A driver getting out of a hole: on until the machine stops gaining ground,
## then the other way.

var _way := 1.
var _held := 0.
var _tick := 0


## Throttle and brake for this tick. A pad gives half of each. A keyboard has
## only all or nothing, so its driver taps.
func input(m, dt: float, keyboard := false) -> Vector2:
	_held += dt
	_tick += 1
	if _held > .5 and m.v.dot(m.basis.z) * _way < .12:
		_way = -_way
		_held = 0.
	var press := (1. if _tick % 36 < 14 else 0.) if keyboard else .55
	return Vector2(press, 0.) if _way > 0. else Vector2(0., press)
