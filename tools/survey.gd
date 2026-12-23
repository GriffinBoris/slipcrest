extends SceneTree
# Sample the undeformed seed for the service roads at 4 m spacing.
func _initialize():
	var s=preload('res://src/simulation/terrain/sand.gd').new()
	var arr=PackedFloat32Array()
	for z in range(-360,861,4):
		for x in range(-600,501,4):
			arr.append(s.base(x,z))
	var file=FileAccess.open('res://build/grade.bin',FileAccess.WRITE)
	file.store_buffer(arr.to_byte_array())
	file.close()
	quit()
