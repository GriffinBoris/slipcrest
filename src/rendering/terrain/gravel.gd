extends RefCounted

# A chipped, half-buried stone with a broad crown. Instancing reuses the
# same 13 vertices for individual coarse grains and angular pieces of crust.
static var shard: ArrayMesh
static var scatter_mesh: MultiMesh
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


# Both views sample the same cells. A stone can shift by less than one
# grid step on each axis relative to the rider. Omit corners that cannot
# reach the shader's fade radius even with that entire displacement.
static func cells() -> MultiMesh:
	if scatter_mesh:
		return scatter_mesh
	var offsets := PackedColorArray()
	for width: int in [OUTER, INNER]:
		var half := width / 2
		for z in range(-half,half+1):
			for x in range(-half,half+1):
				var nearest := Vector2(maxi(0,absi(x)-1),maxi(0,absi(z)-1))
				if nearest.length_squared() < .46*.46*width*width:
					offsets.append(Color(x,z,width,1. if width == INNER else 0.))
	scatter_mesh = MultiMesh.new()
	scatter_mesh.transform_format = MultiMesh.TRANSFORM_3D
	scatter_mesh.use_custom_data = true
	scatter_mesh.mesh = stone()
	scatter_mesh.instance_count = offsets.size()
	for i in offsets.size():
		scatter_mesh.set_instance_transform(i, Transform3D.IDENTITY)
		scatter_mesh.set_instance_custom_data(i, offsets[i])
	return scatter_mesh


static func scatter(layer: int, bounds: AABB, material: ShaderMaterial) -> MultiMeshInstance3D:
	var area := MultiMeshInstance3D.new()
	area.layers = layer
	area.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	area.custom_aabb = bounds
	area.multimesh = cells()
	material.shader = preload("res://shaders/gravel.gdshader")
	preload("res://src/rendering/terrain/ground_material.gd").bind(material)
	area.material_override = material
	return area
