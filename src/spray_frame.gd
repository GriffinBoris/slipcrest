extends RefCounted
# Sparse CPU samples for spray and sliding banks. Keep only live particles,
# with no readback of the renderer's transforms. Once submitted a frame is
# immutable, so the 12-second replay can share it with the live presenter.
var centers := PackedVector3Array()
var dimensions := PackedVector3Array()
var samples := PackedColorArray()
var headings := PackedVector3Array()


func add(point: Vector3, size: Vector3, data: Color):
	centers.append(point)
	dimensions.append(size)
	samples.append(data)


func draw(mesh: MultiMesh):
	var directional := not headings.is_empty()
	var pigment := mesh.use_colors
	for i in centers.size():
		var size := dimensions[i]
		var basis := Basis.from_scale(size)
		if directional:
			var v := headings[i]
			if not v.is_zero_approx():
				var up := Vector3.RIGHT if absf(v.normalized().y) > .96 else Vector3.UP
				basis = Basis.looking_at(v, up)
				basis.x *= size.x
				basis.y *= size.y
		mesh.set_instance_transform(i, Transform3D(basis, centers[i]))
		if pigment:
			mesh.set_instance_color(i, samples[i])
		else:
			mesh.set_instance_custom_data(i, samples[i])
	mesh.visible_instance_count = centers.size()
