extends Node3D

# A single static surface per finish. The open base camp sits on the two
# sandstone benches in tools/parks.py. Lanterns switch with the sky.
const Sand = preload("res://src/simulation/terrain/sand.gd")
const Parks = preload("res://src/simulation/terrain/parks.gd")
const IRON := Color("383c40")
const ROPE := Color("453b32")
const DUCK := Color("ede3c8")
const FLAME := Color("e64e21")
const OCEAN := Color("296476")
const LAMP := Color("ffbf6d")
const HEIGHT := 4.4
var batch := SurfaceTool.new()
var lights := SurfaceTool.new()
var glow := StandardMaterial3D.new()
var poles: Array[OmniLight3D] = []


func _ready():
	var p: Vector2 = Parks.SITES[4] + Vector2(0., 11.)
	position = Vector3(p.x, 43., p.y)
	batch.begin(Mesh.PRIMITIVE_TRIANGLES)
	lights.begin(Mesh.PRIMITIVE_TRIANGLES)
	for side: float in [-1., 1.]:
		for j in 3:
			var center := Vector3(18. * side, HEIGHT, 21. + 15. * j + 1.6 * side)
			_tent(center, side, FLAME if (j == 1) == (side > 0.) else OCEAN)
		_tower(Vector3(18. * side, HEIGHT, 13. if side < 0 else 59.), side < 0.)
	for z: float in [16., 38., 56.]:
		_festoon(z)
	var cloth := StandardMaterial3D.new()
	cloth.vertex_color_use_as_albedo = true
	cloth.vertex_color_is_srgb = true
	cloth.cull_mode = BaseMaterial3D.CULL_DISABLED
	cloth.roughness = .79
	glow.albedo_color = LAMP
	glow.emission_enabled = true
	glow.emission = LAMP
	glow.cull_mode = BaseMaterial3D.CULL_DISABLED
	_finish(batch, cloth)
	_finish(lights, glow)
	batch.begin(Mesh.PRIMITIVE_TRIANGLES)
	lights.begin(Mesh.PRIMITIVE_TRIANGLES)
	_kites()
	_finish(batch, cloth)
	_finish(lights, glow)
	batch.clear()
	lights.clear()
	atmosphere(0)


func atmosphere(index: int):
	glow.emission_energy_multiplier = 6.4 if index == 2 else 2.1
	for light in poles:
		light.visible = index == 2 or index == 1
		light.light_energy = 6.5


func sunlight(gold: float, night: float):
	var factor := smoothstep(.54, 1., gold)
	glow.emission_energy_multiplier = lerpf(2.1, 6.4, night)
	for light in poles:
		light.visible = factor > .01
		light.light_energy = 6.5 * factor


func _finish(st: SurfaceTool, mat: Material):
	st.set_material(mat)
	st.generate_normals()
	st.index()
	var node := MeshInstance3D.new()
	node.mesh = st.commit()
	node.visibility_range_end = 580.
	add_child(node)


func _quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color):
	var st := lights if color == LAMP else batch
	st.set_color(color)
	st.set_smooth_group(-1)
	for p in [a, b, c, a, c, d]:
		st.add_vertex(p)


func _pole(a: Vector3, b: Vector3, r: float, color: Color = IRON):
	var up := (b - a).normalized()
	var side := up.cross(Vector3.UP if absf(up.y) < .98 else Vector3.RIGHT).normalized() * r
	var ahead := up.cross(side)
	var last := side
	for j in range(1, 7):
		var v := side * cos(TAU * j / 6.) + ahead * sin(TAU * j / 6.)
		_quad(a + last, b + last, b + v, a + v, color)
		last = v


func _tent(p: Vector3, sign_x: float, accent: Color):
	# The ridge frame is open to the lane. Four strips of striped waxed
	# canvas dip between the battens and turn down into a narrow valance.
	var x := Vector3.RIGHT * sign_x
	var z := Vector3.BACK
	for i in [-1., 1.]:
		for j in [-1., 1.]:
			var post: Vector3 = p + x * (i * 3.) + z * (j * 4.)
			_pole(post - Vector3.UP * .45, post + Vector3.UP * 2.43, .065)
			_pole(post + Vector3.UP * 2.34, p + z * (4. * j) + Vector3.UP * 4.24, .061)
			if i < 0:
				var panel := post + Vector3.UP * 2.21
				_quad(panel, panel - z * (2.63 * j), panel - z * (2.24 * j) * .51 - Vector3.UP * 2.22, post, accent)
	var a := p + 3. * x - 4. * z
	_quad(a, a + 8. * z, a + 8. * z + Vector3.UP * 2.42, a + Vector3.UP * 2.42, DUCK)
	for j in 10:
		var color := accent if j in [0, 2, 7, 9] else DUCK
		var start := p + z * (-4.37 + .874 * j)
		for sign_d: float in [-1., 1.]:
			var last := start + Vector3.UP * 4.24
			for strip in range(1, 6):
				var t := strip / 5.
				var h := 4.24 - 1.93 * t - .24 * sin(t * PI)
				var v := start + x * sign_d * (3.42 * t) + Vector3.UP * h
				_quad(last, v, v + z * .874, last + z * .874, color)
				last = v
			_quad(last, last + z * .874, last + z * .874 - Vector3.UP * .32, last - Vector3.UP * .32, color)
	_pole(p - 4. * z + Vector3.UP * 4.22, p + 4. * z + Vector3.UP * 4.22, .082)


func _tower(p: Vector3, tall: bool):
	var extent := 13 if tall else 8
	for level in extent:
		var q := p + Vector3.UP * level
		var r := 1.25 - .078 * level
		for side in 3:
			var dir := Vector3.RIGHT.rotated(Vector3.UP, TAU * side / 3.)
			var a := q + dir * r
			var b := q + dir.rotated(Vector3.UP, TAU / 3.) * r
			var top := q + Vector3.UP + dir * (r - .078)
			_pole(a, top, .075, FLAME if level % 4 < 2 else DUCK)
			_pole(a, b, .044)
			_pole(b, top, .031)
	var tip := p + Vector3.UP * extent
	_pole(tip - Vector3.UP, tip + Vector3.UP * 3., .104)
	_pole(tip + Vector3.UP * 3., tip + Vector3.UP * 3.42, .149, LAMP)
	_pole(tip - Vector3.RIGHT * 1.3, tip + Vector3.RIGHT * 1.3, .083)
	for side: float in [-1., 1.]:
		var q := tip + Vector3.RIGHT * side * 1.2
		_pole(q, q + Vector3.UP * 1.45, .052, DUCK)


func _festoon(z: float):
	for side: float in [-1., 1.]:
		var foot := Vector3(side * 14.55, HEIGHT - .65, z)
		var head := foot + Vector3.UP * 6.
		_pole(foot, head, .105)
		_pole(head, head + Vector3.UP * .35, .16, LAMP)
		var light := OmniLight3D.new()
		light.position = foot + Vector3.UP * 4.1 - Vector3.RIGHT * side * 2.
		light.light_color = LAMP
		light.light_energy = 6.5
		light.omni_range = 20.
		light.omni_attenuation = 1.14
		light.distance_fade_enabled = true
		light.distance_fade_begin = 132.
		poles.append(light)
		add_child(light)
	var previous := Vector3(-14.55, HEIGHT + 5.2, z)
	for i in range(1, 41):
		var t := i / 40.
		var at := Vector3(29.1 * (t - .5), HEIGHT + 5.2 - 2.62 * sin(PI * t), z)
		_pole(previous, at, .026, ROPE)
		if i % 2 == 0:
			_pole(at, at - Vector3.UP * .32, .108, LAMP)
		else:
			var point := (at + previous) * .5 + Vector3(.11, -.69, .24)
			_quad(previous, at, point, point, FLAME if i % 4 == 1 else DUCK)
		previous = at


# Flexible pennants in pairs mark the brinks from the flat approach.
func _kites():
	for rise in [38., 85., 143., 209., 287.]:
		for side: float in [-1., 1.]:
			var at := Parks.SITES[2] + Vector2(10.7 * side, rise - 2.)
			var base := Vector3(at.x, Sand.park_floor(at.x, at.y), at.y) - position
			var top := base + Vector3.UP * 5.
			_pole(base - Vector3.UP * .45, top, .047)
			_pole(top, top + Vector3.UP * .24, .086, LAMP)
			var previous := base + Vector3.UP * 2.
			for i in 12:
				var t := (i + 1) / 12.
				var end := base + Vector3.UP * (2. + 3. * t)
				var spread := Vector3(side * .94, -.23, .26) * (.69 + .31 * sin(t * PI))
				var color := DUCK if i in [1, 4, 10] else FLAME
				_quad(previous, end, end + spread, previous + spread, color)
				previous = end
