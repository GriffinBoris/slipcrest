extends Node3D
const Motion = preload("res://src/rendering/effects/WormMotion.cs")
const Shell = preload("res://src/rendering/effects/worm_shell.gd")
const COUNT := 26
var plates := MultiMesh.new()
var claws := MultiMesh.new()
var head := MeshInstance3D.new()
var mist := MultiMesh.new()
var chunks := MultiMesh.new()


func batch(mesh: Mesh, multi: MultiMesh, count: int, dust := false):
	var renderer := MultiMeshInstance3D.new()
	multi.transform_format = MultiMesh.TRANSFORM_3D
	multi.use_custom_data = dust
	multi.mesh = mesh
	multi.instance_count = count
	multi.visible_instance_count = 0
	renderer.multimesh = multi
	if dust:
		renderer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(renderer)


func _ready():
	Shell.new().build()
	head.mesh = Shell.pieces["crown"]
	add_child(head)
	batch(Shell.pieces["plate"], plates, COUNT)
	batch(Shell.pieces["hook"], claws, 6)
	var puff := QuadMesh.new()
	var dust := ShaderMaterial.new()
	dust.shader = preload("res://shaders/plume.gdshader")
	puff.material = dust
	batch(puff, mist, 140, true)
	var clod := SphereMesh.new()
	clod.radial_segments = 5
	clod.rings = 1
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("b67e52")
	clod.material = mat
	batch(clod, chunks, 140)


func display(pose: Array, ground):
	visible = not pose.is_empty()
	if visible:
		Motion.Draw(pose[0], pose[1], pose[2], pose[3], ground.soil, head, claws, plates, mist, chunks)
