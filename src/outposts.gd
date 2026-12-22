extends "res://src/camp.gd"
# Scenery off the launch corridors. One copy serves both riders. Root
# positions are sampled from each seeded surface when the world changes.
const Machine = preload("res://src/machine.gd")
const RUST := Color("96492a")
const ZINC := Color("b6b7aa")
const SUN := Color("f2b239")
var panels := StandardMaterial3D.new()
var siding := ShaderMaterial.new()
var fixtures := []
var rotors: Array[Node3D] = []
var seed_id := -1


func _ready():
	panels.vertex_color_use_as_albedo = true
	panels.vertex_color_is_srgb = true
	panels.cull_mode = BaseMaterial3D.CULL_DISABLED
	panels.roughness = .73
	siding.shader = preload("res://shaders/siding.gdshader")
	siding.set_shader_parameter("grain",preload("res://assets/sand/grain.jpg"))
	district()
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


const District = preload("res://src/district.gd")
const GLASS := Color("264955")
const CEMENT := Color("978d7a")
var crates := []


# Assemble all static details on each foundation into one draw call.
func block(c: Vector3, size: Vector3, tint: Color):
	var r := Vector3.RIGHT * size.x * .5
	var v := Vector3.UP * size.y * .5
	var u := Vector3.BACK * size.z * .5
	for n in 2:
		_quad(c+r+v+u,c+r-v+u,c+r-v-u,c+r+v-u,tint)
		_quad(c+r+v+u,c+r+v-u,c-r+v-u,c-r+v+u,tint)
		_quad(c+r+v+u,c-r+v+u,c-r-v+u,c+r-v+u,tint)
		r = -r
		u = -u
		v = -v


func signs(parent: Node3D, words: String, height: float, scale_factor: float, angle: float):
	var label := Label3D.new()
	label.text = words
	label.font = preload("res://assets/fonts/BarlowCondensed-BlackItalic.ttf")
	label.font_size = 96
	label.pixel_size = scale_factor
	label.outline_size = 12
	label.modulate = Color("ffe4ac")
	label.position = Vector3(0,height,0)
	label.rotation.y = angle
	label.visibility_range_end = 155.
	parent.add_child(label)


func district():
	for i in District.SHOPS.size():
		var lot: Vector2 = District.SHOPS[i]
		var color: Color = [RUST,OCEAN,DUCK,ZINC,RUST][i]
		batch.begin(Mesh.PRIMITIVE_TRIANGLES)
		block(Vector3(0,1.64,0),Vector3(11.6,4.5,9.6),color)
		for face in [-1.,1.]:
			for k in range(-19,20):
				block(Vector3(k*.3,1.8,face*4.82),Vector3(.045,4.,.047),color.darkened(.19))
			block(Vector3(0,.25,face*4.86),Vector3(11.8,.6,.18),CEMENT)
			block(Vector3(0,3.66,face*4.87),Vector3(11.9,.12,.23),ZINC)
			for dx in [-5.6,5.6]:
				_pole(Vector3(dx,0.,face*4.98),Vector3(dx,3.85,face*4.98),.1,IRON)
			for vent in range(3):
				var x := vent*2.25-2.25
				block(Vector3(x,2.6,face*4.9),Vector3(1.9,.76,.15),IRON)
				for blade in 6:
					block(Vector3(x,2.32+.112*blade,face*5.),Vector3(1.78,.054,.13),ZINC)
			for j in 3:
				var x := 1.2+j*1.09
				block(Vector3(x,.45,face*5.5),Vector3(1.,1.24,.79),IRON)
				for k in 7:
					block(Vector3(x,.17+k*.13,face*5.91),Vector3(.83,.07,.085),color.lightened(.12))
		for k in range(-16,17):
			block(Vector3(5.81,1.8,k*.29),Vector3(.05,4.,.042),color.darkened(.22))
		block(Vector3(0,3.98,0),Vector3(12.5,.23,10.4),IRON)
		block(Vector3(-2.,4.55,-2.),Vector3(2.,1.,2.),ZINC)
		for k in 8:
			block(Vector3(-2.,4.24+.075*k,-3.03),Vector3(1.7,.042,.07),IRON)
		for side: float in [-1.,1.]:
			block(Vector3(5.98,1.72,side*2.7),Vector3(.3,1.85,3.16),DUCK)
			block(Vector3(6.15,1.72,side*2.7),Vector3(.075,1.6,2.96),GLASS)
			block(Vector3(6.2,1.72,side*2.7),Vector3(.1,1.7,.075),ZINC)
			_pole(Vector3(6.45,-1.,side*4.55),Vector3(6.45,3.22,side*4.55),.092)
		block(Vector3(6.18,3.26,0),Vector3(1.5,.14,9.8),color.lightened(.22))
		block(Vector3(5.93,1.15,0),Vector3(.35,2.4,1.28),IRON)
		block(Vector3(5.96,4.4,0),Vector3(.14,1.52,8.8),IRON)
		var b := _place(District.GARAGE + lot)
		b.material_override = siding
		b.rotation.y = PI if lot.x>0. else 0.
		signs(b,["PARTS","SERVICE","FUEL","CAFE","POST"][i],4.4,.012,PI*.5)
		b.get_child(-1).position.x = 6.048
	batch.begin(Mesh.PRIMITIVE_TRIANGLES)
	for side: float in [-1.,1.]:
		for z: float in [-5.,5.]:
			_pole(Vector3(5.*side,-1.,z),Vector3(5.*side,5.4,z),.18,ZINC)
			for i in 4:
				_pole(Vector3(5.*side,.35*i,z),Vector3(5.*side,.35*i+.25,z),.19,SUN if i%2 else IRON)
		for z: int in [-3,3]:
			block(Vector3(5*side,1.,z),Vector3(.97,2.25,.85),FLAME)
			block(Vector3(4.5*side,1.5,z),Vector3(.06,.47,.61),GLASS)
		block(Vector3(side*4.5,5.2,0),Vector3(.22,.16,8.),DUCK)
	block(Vector3(0,5.68,0),Vector3(12.,.67,12.),OCEAN)
	block(Vector3(0,5.43,0),Vector3(12.1,.125,12.1),SUN)
	var awning := _place(District.GARAGE)
	awning.material_override = siding
	for z in [-3.1,3.1]:
		var lamp := OmniLight3D.new()
		lamp.position = Vector3(0,4.82,z)
		lamp.omni_range = 10.
		lamp.light_color = Color("ffd3a0")
		lamp.distance_fade_enabled = true
		lamp.distance_fade_begin = 75.
		poles.append(lamp)
		awning.add_child(lamp)
	signs(awning,"COPPER  WELLS    /    SERVICE",6.42,.009,PI)
	awning.get_child(-1).position.z = -5.9
	for j in District.CRUSHERS.size():
		batch.begin(Mesh.PRIMITIVE_TRIANGLES)
		var height := 13. if j else 21.
		for level in range(0,int(height)-3,4):
			for side: float in [-1.,1.]:
				for face: float in [-1.,1.]:
					var foot := Vector3(3.*side,level,3.*face)
					_pole(foot-Vector3.UP,foot+Vector3.UP*4.,.24,RUST)
					_pole(foot,Vector3(-3.*side,level+4.,3.*face),.095,ZINC)
					_pole(foot,Vector3(3.*side,level+4.,-3.*face),.095,ZINC)
			block(Vector3(0,level+4.,0),Vector3(7.,.24,7.),IRON)
		for i in 16:
			var a := TAU*i/16.
			var b := TAU*(i+1)/16.
			var r := Vector3(sin(a),0.,cos(a))
			var q := Vector3(sin(b),0.,cos(b))
			_quad(r*.95+Vector3.UP*4.,q*.95+Vector3.UP*4.,q*2.8+Vector3.UP*8.,r*2.8+Vector3.UP*8.,RUST)
			_quad(r*2.8+Vector3.UP*8.,q*2.8+Vector3.UP*8.,q*2.8+Vector3.UP*height,r*2.8+Vector3.UP*height,CEMENT)
			_pole(r*2.85+Vector3.UP*8.,r*2.85+Vector3.UP*height,.067,IRON)
		block(Vector3(0,height,0),Vector3(7.3,.45,7.3),SUN)
		block(Vector3(0,height+1.55,0),Vector3(4.,2.8,4.),RUST)
		block(Vector3(0,height+2.,0),Vector3(4.1,.75,4.1),GLASS)
		_place(District.MINE + District.CRUSHERS[j]).material_override = siding
	batch.begin(Mesh.PRIMITIVE_TRIANGLES)
	for line in [[Vector3(-17,20,-11),Vector3(-17,13,11)],[Vector3(-17,13,11),Vector3(17,13,11)]]:
		var normal: Vector3 = (line[1]-line[0]).cross(Vector3.UP).normalized()
		for side: float in [-1.,1.]:
			var a: Vector3 = line[0]+side*normal
			var b: Vector3 = line[1]+side*normal
			_pole(a,b,.18,RUST)
			_pole(a+Vector3.UP,b+Vector3.UP,.09,SUN)
			for i in 20:
				var p := a.lerp(b,i*.05)
				_pole(p,a.lerp(b,(i+1)*.05)+Vector3.UP,.068)
				_pole(p,p-normal*side*2.,.19,ZINC)
	_place(District.MINE)
	for j in 6:
		for side: float in [-1.,1.]:
			_beacon(District.PARK+Vector2(8.*side,34.+57.*j),j,FLAME if side>0. else DUCK)
		batch.begin(Mesh.PRIMITIVE_TRIANGLES)
		block(Vector3(0,.36,0),Vector3(1.3,.97,1.04),SUN)
		for side: float in [-.51,.51]:
			block(Vector3(side,.39,0),Vector3(.11,1.,1.11),IRON)
		_pole(Vector3.ZERO,Vector3.UP*3.8,.05)
		_quad(Vector3.UP*3.8,Vector3(1.16,3.8,0),Vector3(1.16,3.1,0),Vector3.UP*3.1,OCEAN)
		crates.append(_place(Vector2.ZERO))


func salvage(g):
	if not g.atlas.caches:
		return
	for i in crates.size():
		var at: Vector2 = g.atlas.caches[i]
		var item: Node3D = crates[i]
		item.visible = g.atlas.local(g) and not (g.atlas.parts&(1<<i))
		if item.visible and (item.position.x!=at.x or item.position.z!=at.y):
			item.position = Vector3(at.x,g.sand.base(at.x,at.y),at.y)
