extends SceneTree
# Simplify the parts of a landmark for the distance. Called by kit.py with a file
# of vertices and one for the resulting index lists.


func _initialize():
	var args := OS.get_cmdline_user_args()
	var source := FileAccess.open(args[0], FileAccess.READ)
	var target := FileAccess.open(args[1], FileAccess.WRITE)
	for part in source.get_32():
		var vertices := source.get_32()
		var corners := source.get_32()
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = source.get_buffer(vertices * 12).to_vector3_array()
		arrays[Mesh.ARRAY_NORMAL] = source.get_buffer(vertices * 12).to_vector3_array()
		arrays[Mesh.ARRAY_TEX_UV] = source.get_buffer(vertices * 8).to_vector2_array()
		arrays[Mesh.ARRAY_INDEX] = source.get_buffer(corners * 4).to_int32_array()
		var mesh := ImporterMesh.new()
		mesh.add_surface(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.generate_lods(60., 25., [])
		target.store_32(mesh.get_surface_lod_count(0))
		for i in mesh.get_surface_lod_count(0):
			var index := mesh.get_surface_lod_indices(0, i)
			target.store_float(mesh.get_surface_lod_size(0, i))
			target.store_32(index.size())
			target.store_buffer(index.to_byte_array())
	target.close()
	quit()
