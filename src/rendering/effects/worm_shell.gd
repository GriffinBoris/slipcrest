extends RefCounted
# Shape the animal in local +Z. Each ring, the throat and the hinged
# graspers get one immutable mesh shared by all views and riders.
const PAINT = preload("res://shaders/carapace.gdshader")
static var pieces := {}
var surface := SurfaceTool.new()
var rng := RandomNumberGenerator.new()


func begin():
	rng.seed = 41093
	surface = SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)


func vertex(v: Vector3, pigment: Color):
	surface.set_color(pigment)
	surface.add_vertex(v)


func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, low: Color, high: Color):
	vertex(a, low)
	vertex(d, high)
	vertex(b, low)
	vertex(b, low)
	vertex(d, high)
	vertex(c, high)


func radial(a: float) -> Vector3:
	return Vector3(cos(a), sin(a), 0.)


func lathe(profile: Array, ribs: int, depth: float, n := 96):
	var previous := PackedVector3Array()
	var base := Color.BLACK
	for row in profile:
		var band := PackedVector3Array()
		var pigment := Color(row[2]).srgb_to_linear()
		pigment.a = .25
		for j in n:
			var a := TAU * j / n
			var lip := pow(.5 + .5 * cos(ribs * a), 1.7)
			var r: float = row[0] * (1. + depth * (lip - .5) + .012 * sin(a * 5. + row[1]))
			band.append(radial(a) * r + Vector3.BACK * (row[1] + .13 * lip))
		if previous:
			for j in n:
				var k := (j + 1) % n
				var shade := rng.randf_range(.89, 1.08)
				quad(previous[j], previous[k], band[k], band[j], base * shade, pigment * shade)
		previous = band
		base = pigment


func spur(root: Vector3, bow: Vector3, tip: Vector3, width: float, flat: float, dark: String, light: String):
	var previous := PackedVector3Array()
	var last := Color.BLACK
	var axis := (tip - root).normalized()
	var edge := Vector3(-root.y, root.x, 0.).normalized()
	if absf(edge.dot(axis)) > .9 or edge.is_zero_approx():
		edge = Vector3.RIGHT
	var low := Color(dark).srgb_to_linear()
	var high := Color(light).srgb_to_linear()
	for layer in 6:
		var t := layer * .2
		var p := root.lerp(bow,t).lerp(bow.lerp(tip,t),t)
		var f := (bow - root).lerp(tip - bow, t).normalized()
		var up := f.cross(edge).normalized()
		var side := up.cross(f).normalized()
		var r := width * (.02 + (1. - t) * (.88 + t * .55))
		var band := PackedVector3Array()
		var tint := low.lerp(high, sqrt(t))
		for j in 8:
			var a := TAU * j / 8.
			band.append(p + r * (side * cos(a) + up * flat * sin(a)))
		if previous:
			for j in 8:
				var k := (j + 1) % 8
				quad(previous[j], previous[k], band[k], band[j], last, tint)
		previous = band
		last = tint


func finish(key: String):
	surface.index()
	surface.generate_normals()
	var mesh := surface.commit()
	var mat := ShaderMaterial.new()
	mat.shader = PAINT
	mesh.surface_set_material(0, mat)
	pieces[key] = mesh


func build():
	if pieces:
		return
	begin()
	lathe([[3.51,-2.37,"392229"],[3.89,-1.61,"452d2d"],[4.08,-1.44,"b36640"],
		[4.28,-1.35,"db9f61"],[4.36,-1.21,"936443"],[4.25,-.84,"664136"],
		[4.20,-.43,"49312f"],[4.15,.52,"7a503b"],[3.98,.87,"bc7643"],
		[3.71,.97,"402926"],[3.62,1.27,"241a1b"],[3.75,2.3,"6b4539"]], 16, .056)
	for j in 16:
		var d := radial(TAU * j / 16.)
		var h := maxf(0.,d.y)
		spur(d*3.8 + Vector3.BACK*.8, d*(4.8 + .54*h) - Vector3.BACK*.3,
			d*(4.43 + h*1.1) - Vector3.BACK*(2.1 + h*.61), .86, .49, "452e2b", "c69762")
	finish("plate")
	begin()
	lathe([[3.7,-3.6,"392028"],[4.48,-2.5,"a4552b"],[4.83,-1.8,"51332d"],
		[4.78,-1.5,"32242a"],[5.05,-1.33,"bd905c"],[5.19,-.95,"80513b"],
		[5.05,-.45,"6d3b2b"],[4.80,.25,"b96c37"],[4.5,.53,"ecd097"],
		[4.25,.51,"70312c"],[4.10,.33,"ab4931"],[3.83,.07,"4c1822"],
		[3.54,-.64,"ba5634"],[3.4,-.85,"66252a"],[3.09,-1.3,"9c3524"],
		[2.77,-1.82,"501c27"],[2.5,-2.23,"8a342b"],[2.17,-2.9,"330e1b"],
		[1.9,-3.2,"48181c"],[1.,-3.9,"140d16"],[0.,-4.6,"09070c"]], 12, .048)
	for row in 4:
		var count := 44 - row * 6
		for j in count:
			var d := radial(TAU * (j + row*.45 + rng.randf_range(-.13,.13)) / count)
			var z := .08 - row * .82
			var foot := d * (4.25 - row * .59) + Vector3.BACK * z
			var reach := rng.randf_range(.8,1.25) * (1.23 - row * .14)
			spur(foot, foot + (Vector3.BACK*.86 - d*.2)*reach,
				foot + (Vector3.BACK*.73-d)*reach, .275-row*.023, .84, "a45735","fff1c1")
	finish("crown")
	begin()
	# Six mobile outer hooks with shorter barbs on the inside.
	spur(Vector3.ZERO, Vector3(2.,0.,2.1), Vector3(-.54,0.,4.26), 1.6,.54,"432328","d59453")
	for j in [-1, 1]:
		spur(Vector3(.23,j*.62,.18), Vector3(.84,j*1.34,1.54),
			Vector3(-.72,j*.9,2.96), .46,.72,"783824","fde3a7")
	spur(Vector3(.86,0.,1.65), Vector3(.71,0.,3.83), Vector3(-1.42,0.,4.68),.86,.75,"7b492c","ffdda0")
	finish("hook")
