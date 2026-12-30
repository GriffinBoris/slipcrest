extends RefCounted
## Somebody who sees the machine tilt 200 ms late and judges where it is going.

const DELAY := 24
var _seen := PackedFloat64Array()
var _pressed := true
var _since := 0


## How far the nose is up, or the tail with rise at -1, in radians.
func tilt(m, rise := 1.) -> float:
	var angle := rise * asin(clampf(m.basis.z.y, -1., 1.))
	_seen.append(angle - rise * .2 * m.spin.dot(m.basis.x))
	return _seen[-1 - DELAY] if _seen.size() > DELAY else 0.


## A trigger pulled in quarters around the middle one.
func trigger(tilt: float, aim: float, middle: float, gain: float) -> float:
	return snappedf(clampf(middle + gain * (aim - tilt), 0., 1.), .25)


## A key, down below the aim and up above it, for no less than 80 ms.
func key(tilt: float, aim: float) -> float:
	_since += 1
	if _since >= 10 and _pressed != (tilt < aim):
		_pressed = not _pressed
		_since = 0
	return 1. if _pressed else 0.
