extends RefCounted
# Preview and test inputs only. This driver reads the actual stance, velocity
# and heading. It never edits a pose, changes grip or advances a checkpoint.
static var spec = preload("res://tests/RideFixtures.cs").new()
const Z := [-102.,-75.,-34.,-2.,23.,89.,121.]
const FORD := [-14.,-10.,-6.,-5.,-5.,-6.,-6.]
const BANK := [-14.,-30.,-58.,-63.,-62.,-21.,-6.]

static func line(at: float, xs: Array) -> float:
	for i in range(1,Z.size()):
		if at<Z[i]:
			return lerpf(xs[i-1],xs[i],inverse_lerp(Z[i-1],Z[i],at))
	return xs[-1]

static func control(m, bank: bool, gas:=.90) -> Array:
	var v:=maxf(4.,m.v.z)
	var ahead:=clampf(6.+v*1.03,15.,42.)
	var center:Vector2 = spec.WashCenter
	var z:float = m.p.z-center.y
	var target:=center.x+line(z+ahead,BANK if bank else FORD)
	var course:float=(target-m.p.x)/ahead
	var steer:=clampf((m.v.x/v-course)*.81 + m.spin.y*.19 + (m.basis.z.x-course)*.63,-.85,.85)
	if not bank and -72.<z and z< -13.:
		gas*=.72
	return [gas,0.,steer,0.,0.,false]
