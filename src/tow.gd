extends Node3D

# One elastic recovery strap. All dynamics are in SI units, at the same fixed
# tick as the vehicles. The two cameras share the fitted hardware and webbing.
const Machine := preload("res://src/machine.gd")
const MAX_DISTANCE := 9.144
const MAX_SPEED := 1.34112
const MAX_FORCE := 8200.
const SAMPLES := 36
const TIE_FRONT := [
	Vector3(0., 1.022, .515),
	Vector3(0., .521, 1.104),
	Vector3(0., .517, 1.485),
	Vector3(0., .565, .922),
	Vector3(0, .534, 1.683),
	Vector3(0, .638, 2.336)
]
const TIE_BACK := [
	Vector3(0., .946, -.924),
	Vector3(0., .504, -1.014),
	Vector3(0., .399, -1.525),
	Vector3(0., .672, -1.019),
	Vector3(0, .49, -1.685),
	Vector3(0, .561, -2.346)
]
const TIE_SIDE := [
	Vector3(.157, .608, .227),
	Vector3(.436, .287, .081),
	Vector3(.415, .79, .108),
	Vector3(.444, .264, .06),
	Vector3(.857, .426, .15),
	Vector3(1.049, .55, .21)
]

var attached := false
var tension := 0.
var reason := ""
var span := 0.
var pull := 0.
var resting := 0.
var winding := false
var overload := 0.
var pair := []
var pins := [Vector3.ZERO, Vector3.ZERO]
var path := PackedVector3Array()
var offsets := PackedFloat32Array()
var eyes := []
var ribbon: ImmediateMesh
var braid: StandardMaterial3D


func _init():
	visible = false


func release() -> void:
	for m in pair:
		m.tow_load = 0.
	pair.clear()
	visible = false
	attached = false
	tension = 0.
	pull = 0.
	overload = 0.
	resting = 0.
	winding = false
	span = 0.
	reason = ""


func _exit_tree():
	release()


func _unhook(message: String):
	release()
	reason = message


func _tie(m: Machine, toward: Vector3) -> Vector3:
	# Keep the chosen tie fixed to the chassis even when turning round.
	var local := m.basis.transposed() * toward
	var pin: Vector3 = TIE_FRONT[m.kind] if local.z > 0. else TIE_BACK[m.kind]
	if absf(local.x) > 1.55 * absf(local.z):
		pin = TIE_SIDE[m.kind]
		pin.x *= signf(local.x)
	return pin - Vector3.UP * m.com


func toggle(riders: Array, requesting_index: int) -> String:
	if attached:
		release()
		return "Tow strap released"
	if riders.size() != 2 or requesting_index not in [0, 1]:
		return "Tow requires two riders"
	var a: Machine = riders[0]
	var b: Machine = riders[1]
	var line := b.p - a.p
	if a.disabled > 0. or b.disabled > 0.:
		return "Recover both vehicles first"
	if not a.grounded or not b.grounded or minf(a.basis.y.y, b.basis.y.y) < .53:
		return "Land both vehicles to attach"
	if line.length() > MAX_DISTANCE:
		return "Move within 30 ft to attach"
	if maxf(a.v.length(), b.v.length()) > MAX_SPEED:
		return "Slow both vehicles below 3 mph"
	pins[0] = _tie(a, line)
	pins[1] = _tie(b, -line)
	var start: Vector3 = a.p + a.basis * pins[0]
	var end: Vector3 = b.p + b.basis * pins[1]
	if start.distance_to(end) < .52 or line.dot(end - start) <= 0.:
		return "Leave a little space between vehicles"
	_route(a, start, end)
	# Pay out enough webbing for this gap, with a small run-up before it loads.
	resting = span + clampf(span * .091, .21, .48)
	pair = riders.duplicate()
	attached = true
	reason = ""
	return "Tow strap attached  •  Ease onto the throttle"


func _valid(riders: Array) -> bool:
	if not attached:
		return false
	if riders.size() != 2 or pair[0] != riders[0] or pair[1] != riders[1]:
		release()
		return false
	if pair[0].disabled > 0. or pair[1].disabled > 0.:
		_unhook("Tow strap released after crash")
		return false
	return true


# A tensioned line follows the upper hull of the intervening sand. Tracing
# this in a vertical section gives the pull direction at each end and allows
# the terrain to support the middle over a lip. Never push a vehicle apart.
func _route(a: Machine, start: Vector3, end: Vector3):
	path.clear()
	offsets.clear()
	for i in 17:
		var fraction := i / 16.
		var p := start.lerp(end, fraction)
		if i > 0 and i < 16:
			p.y = a.sand.height(p.x, p.z) + .026
		while path.size() > 1:
			var t := (offsets[-1] - offsets[-2]) / (fraction - offsets[-2])
			if path[-1].y > lerpf(path[-2].y, p.y, t):
				break
			path.resize(path.size() - 1)
			offsets.resize(offsets.size() - 1)
		path.append(p)
		offsets.append(fraction)
	span = 0.
	for i in range(1, path.size()):
		span += path[i].distance_to(path[i - 1])


func step(riders: Array, dt: float) -> void:
	if not _valid(riders) or dt <= 0.:
		return
	var a: Machine = pair[0]
	var b: Machine = pair[1]
	var arm_a: Vector3 = a.basis * pins[0]
	var arm_b: Vector3 = b.basis * pins[1]
	_route(a, a.p + arm_a, b.p + arm_b)
	if winding:
		if span<1.6 or resting<=1.5:
			winding = false
		elif tension<.7 and maxf(a.v.length(),b.v.length())<3.:
			resting = maxf(1.5,resting - dt*.67)
	var extension := span - resting
	if extension > maxf(.86, resting * .41):
		_unhook("Tow strap snapped  •  Reconnect at rest")
		return
	a.tow_load = 0.
	b.tow_load = 0.
	pull = 0.
	if extension > 0.:
		var da := path[0].direction_to(path[1])
		var db := path[-1].direction_to(path[-2])
		var rate := -(a.v + a.spin.cross(arm_a)).dot(da) - (b.v + b.spin.cross(arm_b)).dot(db)
		var spin_a := a._angular_response(arm_a, da)
		var spin_b := b._angular_response(arm_b, db)
		var inverse := 1. / a.mass + 1. / b.mass
		inverse += spin_a.dot(arm_a.cross(da)) + spin_b.dot(arm_b.cross(db))
		# Progressive, damped spring. Implicit integration of the axial speed
		# keeps the same line well-behaved on a light bike and a heavy rail.
		var strain := extension / maxf(2.1, resting)
		var stiffness := (15400. + 29800. * strain) / maxf(2.1, resting)
		var damping := 1.22 * sqrt(stiffness / inverse) * smoothstep(0., .043, strain)
		var resistance := damping + dt * stiffness
		var demand := (extension * stiffness + rate * resistance) / (1. + resistance * inverse * dt)
		pull = clampf(demand, 0., MAX_FORCE)
		var impulse := pull * dt
		a.v += da * (impulse / a.mass)
		b.v += db * (impulse / b.mass)
		a.spin += spin_a * impulse
		b.spin += spin_b * impulse
		a.tow_load = minf(1., pull / (a.mass * Machine.G * .8))
		b.tow_load = minf(1., pull / (b.mass * Machine.G * .8))
	overload = maxf(0., overload + dt * (1. if pull >= MAX_FORCE else -2.))
	if overload > .055:
		_unhook("Tow strap snapped  •  Pull more gently")
		return
	tension = lerpf(tension, pull / MAX_FORCE, 1. - exp(-dt * 24.))


func _metal(colour: String, gloss: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(colour)
	mat.metallic = gloss
	mat.roughness = .31
	return mat


func _fit(parent: Node3D, shape: Mesh, mat: Material, z: float, angle: float, scale3: Vector3):
	var part := MeshInstance3D.new()
	part.mesh = shape
	part.material_override = mat
	parent.add_child(part)
	part.rotation.z = angle
	part.position.z = z
	part.scale = scale3


func _make_gear():
	var steel := _metal("bbc6d0", .86)
	var hook := _metal("e84115", .53)
	var rubber := _metal("22252a", .1)
	var collar := _metal("ffbe18", .12)
	var link := TorusMesh.new()
	link.inner_radius = .034
	link.outer_radius = .061
	link.rings = 24
	link.ring_segments = 10
	var pin := CylinderMesh.new()
	pin.top_radius = .022
	pin.bottom_radius = .022
	pin.height = .168
	pin.radial_segments = 8
	var eye := TorusMesh.new()
	eye.inner_radius = .028
	eye.outer_radius = .047
	eye.rings = 24
	eye.ring_segments = 8
	var ferrule := BoxMesh.new()
	ferrule.size = Vector3(.106, .055, .135)
	for i in 2:
		var mount := Node3D.new()
		add_child(mount)
		eyes.append(mount)
		# A red bow shackle crosses a pinned steel bolt. The eye of the
		# webbing interlocks at right angles, inside a black chafe sleeve.
		_fit(mount, link, hook, .054, PI / 2., Vector3(1., 1., 1.37))
		_fit(mount, pin, steel, 0., PI / 2., Vector3.ONE)
		_fit(mount, eye, collar, .123, 0., Vector3(1., 1.36, 1.53))
		_fit(mount, ferrule, rubber, .215, 0., Vector3.ONE)
		for z in [.189, .245]:
			_fit(mount, ferrule, collar, z, 0., Vector3(1.02, 1.04, .086))
	ribbon = ImmediateMesh.new()
	var mesh_node := MeshInstance3D.new()
	mesh_node.mesh = ribbon
	add_child(mesh_node)
	braid = StandardMaterial3D.new()
	braid.cull_mode = BaseMaterial3D.CULL_DISABLED
	braid.roughness = .78
	var weave := Image.create(48, 192, true, Image.FORMAT_RGB8)
	for y in 192:
		for x in 48:
			var edge := mini(x, 47 - x)
			var tint := Color("ffb013")
			if edge < 5:
				tint = Color("3c221a") if edge < 2 else Color("fc5b0b")
			elif edge < 7 and y % 9 < 6:
				tint = Color("ffefbd")
			elif (y + abs(24 - x)) % 192 < 19:
				tint = Color("362421")
			var thread := 1. if (y + x * 2) % 5 < 3 else .78
			weave.set_pixel(x, y, Color(tint.r * thread, tint.g * thread, tint.b * thread))
	weave.generate_mipmaps()
	braid.albedo_texture = ImageTexture.create_from_image(weave)
	braid.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC


func sync(riders: Array) -> void:
	# Render callbacks never release the line. The next fixed tick will emit
	# the crash reason so a split-screen render cannot consume a notification.
	if not attached or riders != pair or pair[0].disabled > 0. or pair[1].disabled > 0.:
		visible = false
		return
	if not ribbon:
		_make_gear()
	var a: Machine = pair[0]
	var b: Machine = pair[1]
	var start: Vector3 = a.p + a.basis * pins[0]
	var end: Vector3 = b.p + b.basis * pins[1]
	_route(a, start, end)
	var across := Vector3.UP.cross(end - start).normalized()
	if across.is_zero_approx():
		across = Vector3.RIGHT
	# Let the unloaded surplus hang between the eyes. When the belly touches
	# sand, redirect the remaining slack into a sideways curve along the bed.
	var extra := maxf(0., resting - span)
	var sag := sqrt(extra * maxf(.01, span) * .375)
	var middle := start.lerp(end, .5)
	var headroom := maxf(0., middle.y - a.sand.height(middle.x, middle.z) - .05)
	var dip := minf(sag, headroom)
	var bow := sqrt(maxf(0., sag * sag - dip * dip))
	var points := PackedVector3Array()
	var section := 1
	for i in SAMPLES + 1:
		var f := float(i) / SAMPLES
		while offsets[section] < f:
			section += 1
		var t := inverse_lerp(offsets[section - 1], offsets[section], f)
		var p := path[section - 1].lerp(path[section], t)
		var bend := 4. * f * (1. - f)
		var drop := bend * dip
		p += across * (bow * bend)
		var floor_y := a.sand.height(p.x, p.z) + .035
		if i > 0 and i < SAMPLES:
			p.y = maxf(floor_y, p.y - drop)
		points.append(p - start)
	position = start
	visible = true
	for i in 2:
		var k := 0 if i == 0 else SAMPLES
		var dir := points[k].direction_to(points[2 if i == 0 else SAMPLES - 2])
		if dir.length_squared() < .5:
			dir = Vector3.BACK
		var side := across.slide(dir).normalized()
		if side.is_zero_approx():
			side = dir.cross(Vector3.UP).normalized()
		eyes[i].transform = Transform3D(Basis(side, dir.cross(side), dir), points[k])
	# Terminate the cut ends inside the reinforced sleeves. Avoid drawing
	# the webbing through the holes in the two shackles.
	var first := 1
	var last := SAMPLES - 1
	while first < SAMPLES - 2 and points[first].distance_to(points[0]) < .236:
		first += 1
	while last > first and points[last].distance_to(points[SAMPLES]) < .236:
		last -= 1
	var web := PackedVector3Array()
	web.append(eyes[0].position + eyes[0].basis.z * .191)
	for i in range(first, last + 1):
		web.append(points[i])
	web.append(eyes[1].position + eyes[1].basis.z * .191)
	_draw_belt(web, across)


func _draw_belt(points: PackedVector3Array, across: Vector3):
	# A narrow solid cross-section keeps an edge visible even in profile.
	var sides := PackedVector3Array()
	var normals := PackedVector3Array()
	var n := points.size()
	for i in n:
		var dir := points[maxi(0, i - 1)].direction_to(points[mini(n - 1, i + 1)])
		if dir.length_squared() < .5:
			dir = Vector3.BACK
		var side := across.slide(dir).normalized()
		if side.is_zero_approx():
			side = dir.cross(Vector3.UP).normalized()
		var f := float(i) / (n - 1)
		var roll := (.56 + .22 * sin(f * 6.7)) * smoothstep(0., .14, minf(f, 1. - f))
		side = side.rotated(dir, roll)
		sides.append(side)
		normals.append(dir.cross(side))
	ribbon.clear_surfaces()
	for face in 4:
		ribbon.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP, braid)
		var s := 1. if face % 2 == 0 else -1.
		for i in n:
			var y := float(i) / (n - 1) * resting * 1.74
			var normal := normals[i] if face < 2 else sides[i]
			var width := sides[i] * .052 if face < 2 else normals[i] * .008
			var extent := .008 if face < 2 else .052
			for edge in 2:
				ribbon.surface_set_normal(normal * s)
				ribbon.surface_set_uv(Vector2(float(edge) if face < 2 else .02, y))
				ribbon.surface_add_vertex(
					points[i] + normal * s * extent + width * s * (edge * 2 - 1)
				)
		ribbon.surface_end()
