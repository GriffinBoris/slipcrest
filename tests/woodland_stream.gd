extends SceneTree

# Cold traversal of the production terrain update. The graphics driver is
# live, but drawing and physics are deliberately outside each timing sample.
const Ground = preload("res://src/rendering/terrain/GroundMesh.cs")
const Sand = preload("res://src/simulation/terrain/Sand.cs")
# North from the dry hills into the woods of Fern River.
const X := -400
const Metrics = preload("res://tests/ManagedMetrics.cs")


func _initialize():
	root.unfocusable=true
	run.call_deferred()


func run():
	if DisplayServer.get_name()=="headless":
		printerr("Use a graphics device to measure the terrain stream")
		quit(2)
		return
	var field=Ground.new()
	root.add_child(field)
	field.setup(Sand.new(),2,null)
	field.sync(Vector3(X,30,200))
	await process_frame
	var metrics:=Metrics.new()
	var start:int=metrics.AllocatedMiB
	var samples:=PackedInt64Array()
	var slow:=0
	var slow_z:=0
	var pace:bool="--pace" in OS.get_cmdline_user_args()
	for z in range(198,-1100,-1):
		var t:=Time.get_ticks_usec()
		field.sync(Vector3(X,30,z))
		var elapsed:=Time.get_ticks_usec()-t
		samples.append(elapsed)
		if elapsed>slow:
			slow=elapsed
			slow_z=z
		# Give the asynchronous loads time to finish in the approach
		# band. Without --pace this stresses a fast camera relocation.
		if pace and z<=-100 and z>-400: OS.delay_msec(16)
		if z%32==0: await process_frame
	samples.sort()
	var canopy:Texture2D=field.material.get_shader_parameter("canopy")
	var first:Vector3=field.material.get_shader_parameter("canopy_window")
	var ok:=canopy!=null and first.z>0
	print("Woodland stream %d updates, pace %s, p95 %.2f ms, p99 %.2f ms, peak %.2f ms at z=%d, %d MiB allocated"%[
		samples.size(),pace,samples[floori(samples.size()*.95)]*.001,
		samples[floori(samples.size()*.99)]*.001,slow*.001,slow_z,metrics.AllocatedMiB-start])
	field.free()
	for i in 2:
		await process_frame
		metrics.DrainFinalizers()
		await process_frame
	await create_timer(.31).timeout
	quit(0 if ok else 1)
