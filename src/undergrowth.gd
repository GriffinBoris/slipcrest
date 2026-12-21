extends RefCounted

# Dry bunchgrass grows in irregular colonies in sheltered low ground.
# The same few vertices bend in both viewports. Anchor positions are
# calculated on the GPU from world grid coordinates and the desert seed.
static var tussock: ArrayMesh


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


static func cluster(layer: int, bounds: AABB, material: ShaderMaterial) -> MultiMeshInstance3D:
	var patch := MultiMeshInstance3D.new()
	patch.layers = layer
	patch.custom_aabb = bounds
	patch.multimesh = MultiMesh.new()
	patch.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	patch.multimesh.mesh = foliage()
	patch.multimesh.instance_count = 19 * 19
	for i in patch.multimesh.instance_count:
		patch.multimesh.set_instance_transform(i, Transform3D.IDENTITY)
	material.shader = preload("res://shaders/tussock.gdshader")
	patch.material_override = material
	return patch
