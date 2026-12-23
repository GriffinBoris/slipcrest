extends Node3D

# One elastic recovery strap. All dynamics are in SI units, at the same fixed
# tick as the vehicles. The two cameras share the fitted hardware and webbing.
const Machine := preload("res://src/simulation/vehicles/machine.gd")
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
var strap := preload("res://src/simulation/vehicles/RecoveryStrap.cs").new()
var reason := ""
var span: float:
	get: return strap.Span
var pull: float:
	get: return strap.Pull
	set(value): strap.Pull = value
var resting: float:
	get: return strap.Resting
	set(value): strap.Resting = value
var tension: float:
	get: return strap.Tension
	set(value): strap.Tension = value
var winding: bool:
	get: return strap.Winding
	set(value): strap.Winding = value
var pair := []
var pins := [Vector3.ZERO, Vector3.ZERO]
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
	strap.Release()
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
	strap.Route(a.sand.soil, start, end)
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


func step(riders: Array, dt: float) -> void:
	if not _valid(riders) or dt <= 0.:
		return
	var a: Machine = pair[0]
	var b: Machine = pair[1]
	match strap.Step(a.sand.soil, a.physics, b.physics, pins[0], pins[1], dt, MAX_FORCE):
		1: _unhook("Tow strap snapped  •  Reconnect at rest")
		2: _unhook("Tow strap snapped  •  Pull more gently")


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
	var across := Vector3.UP.cross(end - start).normalized()
	if across.is_zero_approx():
		across = Vector3.RIGHT
	var points: PackedVector3Array = strap.Ribbon(a.sand.soil, start, end, across, SAMPLES)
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
