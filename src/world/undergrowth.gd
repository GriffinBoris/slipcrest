extends RefCounted

# Dry bunchgrass grows in irregular colonies in sheltered low ground.
# Sample shelter once per colony as cells stream, not for each blade vertex.
# Both cameras use the same seed and sample the same undeformed bed.
static var tussock: ArrayMesh
var reduced := false
var last_reduced := false


static func foliage() -> ArrayMesh:
	if tussock:
		return tussock
	var rng := RandomNumberGenerator.new()
	rng.seed = 375153
	var points := PackedVector3Array()
	var colors := PackedColorArray()
	var index := PackedInt32Array()
	for i in 39:
		var a := i * 2.39996
		var out := Vector3(cos(a), 0., sin(a))
		var r := sqrt(rng.randf())
		var base := out * r * .109 - Vector3.UP * .065
		var tall := rng.randf_range(.42, .91) * (1. - .48 * r)
		var reach := out * (.04 + r * .423)
		var high := Vector3.UP * tall
		var tip := base + reach + high * (1. - .43 * r * r)
		var mid := base + .31 * reach + high * .612
		var width := out.cross(Vector3.UP) * rng.randf_range(.009, .027)
		var j := points.size()
		points.append_array(PackedVector3Array([
			base - width, base + width, mid - width * .76, mid + width * .76, tip
		]))
		var hue := rng.randf()
		# Linear vertex channels encode root occlusion and dry straw colour.
		for light: float in [.14, .19, .78, .64, 1.]:
			colors.append(Color(light, hue, r))
		for k in [0, 1, 2, 2, 1, 3, 2, 3, 4]:
			index.append(j + k)
	var mesh_arrays := []
	mesh_arrays.resize(Mesh.ARRAY_MAX)
	mesh_arrays[Mesh.ARRAY_VERTEX] = points
	mesh_arrays[Mesh.ARRAY_COLOR] = colors
	mesh_arrays[Mesh.ARRAY_INDEX] = index
	tussock = ArrayMesh.new()
	tussock.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, mesh_arrays)
	return tussock


static func cluster(layer: int, bounds: AABB, material: ShaderMaterial, shrubs := false) -> MultiMeshInstance3D:
	var patch := MultiMeshInstance3D.new()
	patch.layers = layer
	patch.top_level = true
	patch.custom_aabb = AABB(Vector3(-26000., bounds.position.y, -26000.), Vector3(52000., bounds.size.y, 52000.))
	patch.multimesh = MultiMesh.new()
	patch.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	patch.multimesh.mesh = brush() if shrubs else foliage()
	patch.multimesh.use_custom_data = true
	patch.multimesh.instance_count = 384 if shrubs else 960
	patch.multimesh.visible_instance_count = 0
	material.shader = preload("res://shaders/tussock.gdshader")
	material.set_shader_parameter("shrubs", shrubs)
	patch.material_override = material
	return patch


# Each clump contains a fan of folded yucca blades, silver leaves on woody
# stems and an occasional flower spike. The shader varies the colony mix.
static var scrub: ArrayMesh


static func brush() -> ArrayMesh:
	if scrub:
		return scrub
	var rng := RandomNumberGenerator.new()
	rng.seed = 781530
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 32:
		var a := i * 2.39996
		var out := Vector3(cos(a), 0., sin(a))
		var lean := sqrt(rng.randf())
		var root := out * lean * .13 - Vector3.UP * .06
		var blade := out * (.08 + .78 * lean) + Vector3.UP * (1.35 - .92 * lean)
		var width := out.cross(Vector3.UP) * rng.randf_range(.026, .064)
		var elbow := root + .51 * blade + Vector3.UP * .21
		var fold := elbow + out * .035
		var tip := root + blade
		var hue := rng.randf()
		for sign_x: float in [-1., 1.]:
			for v: Vector3 in [root, elbow + width * sign_x, fold, fold, elbow + width * sign_x, tip]:
				var light := clampf(.32 + v.y * .76 + sign_x * .085, .08, 1.)
				st.set_color(Color(light, hue, .1))
				st.add_vertex(v)
	for i in 10:
		var phi := i * 2.39996
		var out := Vector3(cos(phi), 0., sin(phi))
		var start := Vector3.DOWN * .08
		var right := out.cross(Vector3.UP)
		var end := Vector3.UP * rng.randf_range(.38, .95) + out * rng.randf_range(.33, .71)
		if i == 0:
			end = Vector3(.14, 1.73, -.04)
		st.set_color(Color(.46, .14, .55))
		for v: Vector3 in [start - right * .05, end, start + right * .05]:
			st.add_vertex(v)
		for j in 10:
			var at := start.lerp(end, .43 + .057 * j)
			var sprig := right * (.19 if j % 2 else -.19) + Vector3.UP * .10
			if i == 0:
				at = start.lerp(end, .75 + .024 * j)
				sprig *= .48
			var fan := out * rng.randf_range(.045, .095)
			st.set_color(Color(.39 + .05 * j, rng.randf(), .97 if i == 0 else .74))
			for v: Vector3 in [at, at + sprig * .74 + fan, at + sprig, at, at + sprig, at + sprig * .64 - fan]:
				st.add_vertex(v)
	scrub = st.commit()
	return scrub

const CELL := 24.
var center := Vector2i(99999,99999)
var batches := []
var terrain_id := -1
var surveyed := false

func setup(layer:int,bounds:AABB,grass:ShaderMaterial,brush_mat:ShaderMaterial,parent):
	for node in [cluster(layer,bounds,grass),cluster(layer,bounds,brush_mat,true)]:
		parent.add_child(node)
		batches.append(node.multimesh)

static func colony(world, key: Vector2i) -> Array:
	return world.vegetation.Inspect(world.field, world.world_seed, key)


func sync(world, eye: Vector2, reset: bool):
	var key := Vector2i((eye / CELL).floor())
	if (not reset and world.get_instance_id() == terrain_id and surveyed == (world.haul != null)
			and key == center and reduced == last_reduced):
		return
	terrain_id = world.get_instance_id()
	surveyed = world.haul != null
	last_reduced = reduced
	center = key
	world.vegetation.Draw(world.field, world.world_seed, key, reduced, batches[0], batches[1])
