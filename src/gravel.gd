extends RefCounted

# A chipped, half-buried stone with a broad crown. Instancing reuses the
# same 13 vertices for individual coarse grains and angular pieces of crust.
static var shard: ArrayMesh
const OUTER := 45
const INNER := 95


static func stone() -> ArrayMesh:
	if shard:
		return shard
	var vertices := PackedVector3Array([Vector3(.14, .72, -.19)])
	var normals := PackedVector3Array([Vector3.UP])
	var index := PackedInt32Array()
	for i in 6:
		var angle := TAU * i / 6.
		var axis := Vector3(cos(angle), 0., sin(angle))
		vertices.append(axis * (.65 if i % 2 else .82) + Vector3.UP * (.46 - .053 * i))
		vertices.append(axis * (1. if i % 2 else .94) - Vector3.UP * .83)
		normals.append((axis + Vector3.UP).normalized())
		normals.append(axis)
		var j := 2 * i + 1
		var k := 2 * ((i + 1) % 6) + 1
		index.append_array(PackedInt32Array([0, j, k, j, j + 1, k, k, j + 1, k + 1]))
	var data := []
	data.resize(Mesh.ARRAY_MAX)
	data[Mesh.ARRAY_VERTEX] = vertices
	data[Mesh.ARRAY_NORMAL] = normals
	data[Mesh.ARRAY_INDEX] = index
	shard = ArrayMesh.new()
	shard.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, data)
	return shard


static func scatter(layer: int, bounds: AABB, material: ShaderMaterial) -> MultiMeshInstance3D:
	var area := MultiMeshInstance3D.new()
	area.layers = layer
	area.custom_aabb = bounds
	var bed := MultiMesh.new()
	bed.transform_format = MultiMesh.TRANSFORM_3D
	bed.mesh = stone()
	bed.instance_count = OUTER * OUTER + INNER * INNER
	for i in bed.instance_count:
		bed.set_instance_transform(i, Transform3D.IDENTITY)
	area.multimesh = bed
	material.shader = preload("res://shaders/gravel.gdshader")
	preload("res://src/ground_material.gd").bind(material)
	material.set_shader_parameter("outer", OUTER)
	material.set_shader_parameter("inner", INNER)
	area.material_override = material
	return area
