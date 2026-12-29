extends RefCounted
# Preview and test inputs only. This driver reads the actual stance, velocity
# and heading. It never edits a pose, changes grip or advances a checkpoint.
const Z := [158.,185.,226.,258.,283.,349.,381.]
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
	var target:=12868.+line(m.p.z+ahead,BANK if bank else FORD)
	var course:float=(target-m.p.x)/ahead
	var steer:=clampf((m.v.x/v-course)*.81 + m.spin.y*.19 + (m.basis.z.x-course)*.63,-.85,.85)
	if not bank and 188.<m.p.z and m.p.z<247.:
		gas*=.72
	return [gas,0.,steer,0.,0.,false]
