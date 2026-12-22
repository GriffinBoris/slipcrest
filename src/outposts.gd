extends "res://src/camp.gd"
# Scenery off the launch corridors. One copy serves both riders. Root
# positions are sampled from each seeded surface when the world changes.
const Machine = preload("res://src/machine.gd")
const RUST := Color("96492a")
const ZINC := Color("b6b7aa")
const SUN := Color("f2b239")
var panels := StandardMaterial3D.new()
var fixtures := []
var rotors: Array[Node3D] = []
var seed_id := -1


func _ready():
	panels.vertex_color_use_as_albedo = true
	panels.vertex_color_is_srgb = true
	panels.cull_mode = BaseMaterial3D.CULL_DISABLED
	panels.roughness = .73
	for i in [0, 1, 4]:
		var place: Vector2 = Machine.SITES[i]
		_mill(place + Vector2(23. if i == 0 else -46., 47. + i * 8.), i * .79)
		if i == 1:
			_mill(place + Vector2(-68., 101.), 2.25)
			_mill(place + Vector2(-97., 139.), 1.42)
	for i in [2, 5]:
		var place: Vector2 = Machine.SITES[i]
		for j in 5:
			var p := place + Vector2(21. + 13. * sin(j * 1.26), 25. + 34. * j)
			_beacon(p, j, FLAME if i == 2 else OCEAN)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7183
	for index in [0, 3, 5]:
		var origin: Vector2 = Machine.SITES[index]
		var count := 11 if index == 3 else 4
		for j in count:
			var angle := j * 2.39996
			var p := origin + Vector2(-43. if index == 0 else -25., 38.) + Vector2.from_angle(angle) * sqrt(j) * 5.2
			_palm(p, rng.randf_range(4.3, 9.4), rng)


func _place(at: Vector2) -> Node3D:
	_finish(batch, panels)
	var obj: Node3D = get_child(-1)
	obj.position = Vector3(at.x, 0., at.y)
	fixtures.append(obj)
	batch.clear()
	return obj


func _mill(at: Vector2, phase: float):
	batch.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 4:
		var radial := Vector3(1., 0., 1.).rotated(Vector3.UP, i * PI * .5)
		var side := radial.rotated(Vector3.UP, PI * .5)
		var base := radial * 1.88 + Vector3.DOWN * 2.4
		var top := radial * .39 + Vector3.UP * 10.5
		_pole(base, top, .092, ROPE)
		for j in 5:
			var u := (j + .8) / 5.8
			var a := base.lerp(top, u)
			var b := base.lerp(top, u + 1. / 5.8)
			var c := side * a.dot(radial) * .5 + Vector3.UP * a.y
			var d := side * b.dot(radial) * .5 + Vector3.UP * b.y
			_pole(a, d, .032, RUST)
			_pole(b, c, .032, IRON)
			_pole(b, d, .054, ZINC)
	var hub := Vector3.UP * 11.15
	_pole(Vector3.UP * 9.7, hub, .21)
	_pole(hub - Vector3.BACK, hub + Vector3.BACK * 4.3, .10, ROPE)
	var fin := hub + Vector3.BACK * 2.58
	_quad(fin, fin + Vector3(0., 1.14, 2.1), fin + Vector3(0., -.69, 2.1), fin - Vector3.UP * .2, RUST)
	var tower := _place(at)
	tower.rotation.y = -.44
	batch.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 18:
		var a := Vector3.UP.rotated(Vector3.BACK, i * TAU / 18.)
		var b := a.rotated(Vector3.BACK, TAU / 18.)
		var tip := a.rotated(Vector3.BACK, .286)
		_pole(a * 2.24, b * 2.24, .032, ROPE)
		if i % 3 == 0:
			_pole(Vector3.ZERO, a * 2.24, .046)
		_quad(a * 1.12, a * 2.88, tip * 2.88 - Vector3.BACK * .32,
			tip * 1.12 - Vector3.BACK * .12, FLAME if i % 6 == 0 else ZINC)
	_pole(-Vector3.BACK * .26, Vector3.BACK * .32, .32, RUST)
	_finish(batch, panels)
	var rotor: Node3D = get_child(-1)
	rotor.reparent(tower, false)
	rotor.position = hub - Vector3.BACK
	rotor.rotation.z = phase
	rotors.append(rotor)
	batch.clear()


func _beacon(at: Vector2, index: int, color: Color):
	batch.begin(Mesh.PRIMITIVE_TRIANGLES)
	_pole(Vector3.DOWN * 1.2, Vector3.UP * 5.4, .074, ROPE)
	for j in 3:
		var stem := Vector3.UP * (5.36 - j * .72)
		var reach := Vector3(1.53 - j * .19, -.24, .48)
		_quad(stem, stem + reach, stem + reach - Vector3.UP * .04, stem - Vector3.UP * .59, DUCK if j == 1 else color)
	for j in index + 1:
		var a := Vector3.UP * (1.32 + j * .26)
		_pole(a, a + Vector3.UP * .12, .082, SUN)
	_place(at)


func _palm(at: Vector2, height: float, rng: RandomNumberGenerator):
	batch.begin(Mesh.PRIMITIVE_TRIANGLES)
	var bend := Vector3(rng.randf_range(-1., 1.), 0., rng.randf_range(-.67, .67))
	var tip := Vector3.DOWN
	for i in 16:
		var u := (i + 1.) / 16.
		var high := bend * (u * u) + Vector3.UP * (height * u)
		_pole(tip, high, .255 - .098 * u, Color("6b4832") if i % 2 else Color("876449"))
		_pole(high - Vector3.UP * .085, high, .28 - .098 * u, ROPE)
		tip = high
	for i in 24:
		var reach := rng.randf_range(1.86, 3.04)
		var dir := Vector3.RIGHT.rotated(Vector3.UP, i * 2.39996)
		var side := dir.cross(Vector3.UP)
		var crown := 1. - i / 23.
		var hue := Color("686e33").lerp(Color("879143"), rng.randf())
		if i > 19:
			hue = Color("99713c")
		var last := tip
		for j in 12:
			var u := (j + 1.) / 12.
			var pos := tip + dir * u * reach * (1. - .6 * crown * crown)
			pos += Vector3.UP * (u * (1.26 + crown * 2.43) - u * u * 2.52)
			var half := (.12 + .45 * sin(u * PI)) * rng.randf_range(.78, 1.1)
			_quad(last - side * .031, pos - side * .018, pos + side * .018, last + side * .031, ROPE)
			for sign_x: float in [-1., 1.]:
				var blade := (side * sign_x + dir * .48 - Vector3.UP * .59) * half
				_quad(last, pos, pos + blade * .97, last.lerp(pos, .23) + blade, hue.darkened(.17 * (1. - u)))
			last = pos
	_place(at)


func sync(world: Sand):
	if seed_id == world.world_seed:
		return
	seed_id = world.world_seed
	for item in fixtures:
		var p: Vector3 = item.position
		item.position.y = world.base(p.x, p.z)


func _process(dt: float):
	for i in rotors.size():
		rotors[i].rotate_z(dt * (.62 + .065 * i))
