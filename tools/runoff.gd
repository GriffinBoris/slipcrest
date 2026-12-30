extends SceneTree

# Sample the riding ground on a coarse grid. tools/runoff.py lets rain run over
# it. Run both after every change of the terrain:
# tools/godot --headless -s tools/runoff.gd && python3 tools/runoff.py
const SIDE := 384
const STEP := 16.

func _initialize():
	var field=load("res://src/simulation/terrain/TerrainField.cs").new()
	var heights:=PackedFloat32Array()
	heights.resize(SIDE*SIDE)
	for j in SIDE:
		for i in SIDE:
			heights[j*SIDE+i]=field.Base((i-SIDE/2)*STEP,(j-SIDE/2)*STEP)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://build"))
	var file:=FileAccess.open("res://build/runoff.f32",FileAccess.WRITE)
	file.store_buffer(heights.to_byte_array())
	file.close()
	quit()
