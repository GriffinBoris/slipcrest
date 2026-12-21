extends RefCounted
# A position-based articulated body, solved in metres around the release point.
# Never integrate in render time. The same state can be posed on a fresh rig.
const CORE := 0
const SPINE := 1
const HEAD := 2
const LEFT := 3
const RIGHT := 10
const COUNT := 17
const SIDES := [LEFT, RIGHT]
# Each side holds a shoulder, elbow, palm, hip, knee, ankle and toe.
const RADIUS := [
	.14,
	.163,
	.176,
	.096,
	.073,
	.067,
	.095,
	.101,
	.083,
	.069,
	.096,
	.073,
	.067,
	.095,
	.101,
	.083,
	.069
]
const INV := [
	.34, .27, .54, .67, .92, 1.26, .51, .73, .84, 1.12, .67, .92, 1.26, .51, .73, .84, 1.12
]
var points := PackedVector3Array()
var velocity := PackedVector3Array()
var surface := PackedFloat32Array()
var before := PackedVector3Array()
var links: Array[Vector4] = []
var origin := Vector3.ZERO
var angle := Basis.IDENTITY
var heading := 0.
var flank := 1.
var age := 0.
var contacts := 0
var sand
var trace := 0.
var dust_at := Vector3.ZERO
var dust_velocity := Vector3.ZERO


func _init(rig, machine):
	sand = machine.sand
	origin = machine.p
	var travel: Vector3 = machine.crash_velocity
	heading = (
		atan2(travel.x, travel.z)
		if Vector2(travel.x, travel.z).length() > 1.
		else machine.crash_yaw
	)
	var j: Dictionary = rig.joints
	points.resize(COUNT)
	velocity.resize(COUNT)
	surface.resize(COUNT)
	var jacket: Transform3D = j.Jacket.global_transform
	angle = jacket.basis
	points[CORE] = jacket.origin - origin
	points[SPINE] = points[CORE] + angle.y * .439
	points[HEAD] = j.Helmet.global_position - origin
	for a in SIDES:
		var s := "L" if a == LEFT else "R"
		var names := ["Sleeve", "GloveSleeve", "Grip", "Pants", "Boot", "Sole"]
		for k in 6:
			points[a + k] = j[names[k] + s].global_position - origin
		points[a + 6] = points[a + 5] + j["Sole" + s].global_basis.z * .157
	# Lock the width and diagonals of the pelvis and shoulder girdle.
	for a in [CORE, SPINE, LEFT, RIGHT, LEFT + 3, RIGHT + 3]:
		for b in [CORE, SPINE, LEFT, RIGHT, LEFT + 3, RIGHT + 3]:
			if a < b:
				bone(a, b)
	bone(SPINE, HEAD)
	for i in SIDES:
		bone(i, HEAD)
		bone(i, i + 1)
		bone(i + 1, i + 2)
		bone(i + 3, i + 4)
		bone(i + 4, i + 5)
		bone(i + 5, i + 6)
	# A driver carries the chassis velocity and rotates over the impact.
	var axle := Basis(Vector3.UP, heading)
	var rotation: Vector3 = (
		machine.crash_spin.limit_length(5.) + axle.x * clampf(travel.length() * .14, 1.2, 4.)
	)
	var eject := Vector3.UP * (1.4 + minf(.85, travel.length() * .061))
	flank = -1. if machine.basis.y.dot(axle.x) < -.04 else 1.
	eject += axle.x * flank * 3.15
	var lift := 0.
	for i in COUNT:
		var at := origin + points[i]
		lift = maxf(lift, sand.height(at.x, at.z) + RADIUS[i] - at.y)
		velocity[i] = travel * .91 + eject + rotation.cross(points[i] - points[CORE])
	# A late shell impact can place a helmet below the sand. Lift the intact
	# skeleton once, instead of imparting a huge collision impulse to its neck.
	origin.y += lift


func bone(a: int, b: int):
	var d := points[a].distance_to(points[b])
	links.append(Vector4(a, b, d, d))


func limit(a: int, b: int, lo: float, hi: float, stiffness := 1.):
	var axis := points[b] - points[a]
	var sq := axis.length_squared()
	if sq < .0000001 or (sq >= lo * lo and sq <= hi * hi):
		return
	var d := sqrt(sq)
	var fix: Vector3 = axis * ((d - clampf(d, lo, hi)) * stiffness / (d * (INV[a] + INV[b])))
	points[a] += fix * INV[a]
	points[b] -= fix * INV[b]


func axes() -> Basis:
	var y := points[CORE].direction_to(points[SPINE])
	var z := (points[LEFT] - points[RIGHT]).cross(y).normalized()
	return Basis(y.cross(z), y, z) if z.length_squared() > .5 else angle


func advance(dt: float):
	age += dt
	before = points.duplicate()
	for i in COUNT:
		velocity[i] += Vector3.DOWN * (9.81 * dt)
		velocity[i] *= exp(-dt * (.085 + .018 * velocity[i].length()))
		points[i] += velocity[i] * dt
		var at := origin + points[i]
		surface[i] = sand.height(at.x, at.z) - origin.y + RADIUS[i]
	for iteration in 6:
		var front := axes().z
		limit(CORE, HEAD, .615, .68)
		limit(LEFT + 4, RIGHT + 4, .205, 1.03)
		limit(LEFT + 5, RIGHT + 5, .178, 1.38)
		for i in SIDES:
			# Bound flexion and keep the knees and elbows on their bending side.
			limit(i, i + 2, .192, .568)
			limit(i + 3, i + 5, .29, .788)
			limit(i + 4, i + 6, .36, .486)
			limit(HEAD, i + 1, .255, .67)
			limit(HEAD, i + 2, .245, 1.)
			limit(SPINE, i + 2, .232, 1.)
			limit(SPINE, i + 4, .255, 1.)
			limit(CORE, i + 5, .34, .89)
			var knee: int = i + 4
			var shin := points[knee + 1] - points[knee - 1]
			var pole := front.slide(shin.normalized()).normalized()
			var bend := (points[knee] - points[knee - 1]).dot(pole)
			if bend < .012:
				points[knee] += pole * (.012 - bend) * .43
			var flex := points[i + 2] - points[i]
			var back := -front.slide(flex.normalized()).normalized()
			var angle_limit := (points[i + 1] - points[i]).dot(back)
			if angle_limit < -.006:
				points[i + 1] += back * (-.006 - angle_limit) * .24
		for bone_link in links:
			limit(int(bone_link.x), int(bone_link.y), bone_link.z, bone_link.w)
		for k in COUNT:
			if points[k].y < surface[k]:
				points[k].y = surface[k]
	angle = axes()
	trace += dt
	dust_velocity = Vector3.ZERO
	for i in COUNT:
		var v := ((points[i] - before[i]) / dt).limit_length(52.)
		if points[i].y < surface[i] + .001:
			contacts += 1
			var at := origin + points[i]
			var n: Vector3 = sand.normal(at.x, at.z)
			if velocity[i].length_squared() > maxf(1., dust_velocity.length_squared()):
				dust_velocity = velocity[i]
				dust_at = at - Vector3.UP * RADIUS[i]
			var incoming := maxf(0., -velocity[i].dot(n))
			var tangent := v.slide(n)
			# Sliding and impact both contribute to loss of tangential momentum.
			var friction := minf(
				tangent.length(), dt * 5.3 + incoming * .31 + dt * tangent.length() * 1.15
			)
			v = tangent.move_toward(Vector3.ZERO, friction) + n * minf(1.32, incoming * .14)
			if v.length_squared() < .0225:
				v = Vector3.ZERO
			if trace > .024 and i <= HEAD and tangent.length() > 1.:
				sand.imprint(at, origin + before[i], .28, .37, tangent.length() * .21, dt)
				trace = 0.
		velocity[i] = v


func center() -> Vector3:
	return origin + (points[CORE] + points[SPINE]) * .5


func pose(rig):
	var pilot: Node3D = rig.pilot
	pilot.top_level = true
	pilot.global_transform = Transform3D(Basis.IDENTITY, origin)
	var j: Dictionary = rig.joints
	j.Jacket.transform = Transform3D(angle, points[CORE])
	var y := points[SPINE].direction_to(points[HEAD])
	var z := angle.x.cross(y).normalized()
	j.Helmet.transform = Transform3D(Basis(y.cross(z), y, z), points[HEAD])
	for i in SIDES:
		var s := "L" if i == LEFT else "R"
		rig.segment(j["Sleeve" + s], points[i], points[i + 1], .31, angle.z)
		rig.segment(j["GloveSleeve" + s], points[i + 1], points[i + 2], .263, angle.z)
		j["Grip" + s].transform = Transform3D(
			j["GloveSleeve" + s].basis.orthonormalized(), points[i + 2]
		)
		rig.segment(j["Pants" + s], points[i + 3], points[i + 4], .402, angle.z)
		rig.segment(j["Boot" + s], points[i + 4], points[i + 5], .392, angle.z)
		var f := points[i + 5].direction_to(points[i + 6])
		var left := (points[i + 4] - points[i + 5]).cross(f).normalized()
		j["Sole" + s].transform = Transform3D(Basis(left, f.cross(left), f), points[i + 5])


func release(rig):
	rig.pilot.top_level = false
	rig.pilot.transform = Transform3D.IDENTITY
	for part in ["SoleL", "SoleR"]:
		rig.joints[part].basis = Basis.IDENTITY
	rig.sync()
