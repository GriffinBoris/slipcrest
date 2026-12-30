extends SceneTree
# Render one frozen simulation twice. The variants are diagnostic only.
# Their costs overlap (depth, overdraw and batching). Never add the deltas.
const DRIVE := [[.85,0.,.14,0.,0.,false],[.7,0.,-.1,0.,0.,false]]
var g
var failures := 0
const SAMPLES := 80

func _initialize():
	root.unfocusable = true
	run.call_deferred()

func stats(view: SubViewport) -> Array:
	var rid := view.get_viewport_rid()
	return [RenderingServer.viewport_get_measured_render_time_cpu(rid), RenderingServer.viewport_get_measured_render_time_gpu(rid),
		view.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME),
		view.get_render_info(Viewport.RENDER_INFO_TYPE_SHADOW, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME),
		view.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME),
		view.get_render_info(Viewport.RENDER_INFO_TYPE_SHADOW, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME)]

func profile(label: String):
	var columns := []
	for _i in 13:
		columns.append([])
	for frame in range(-18, SAMPLES):
		var t := Time.get_ticks_usec()
		await process_frame
		RenderingServer.force_draw(false,1./60.)
		if frame<0:
			continue
		var row := [(Time.get_ticks_usec()-t)*.001] + stats(g.views[0]) + stats(g.views[1])
		for i in row.size():
			columns[i].append(row[i])
	var values := {"variant":label, "frames":SAMPLES, "views":[]}
	for c in columns:
		c.sort()
	values["median_ms"] = columns[0][SAMPLES/2]
	values["p95_ms"] = columns[0][ceili(SAMPLES*.95)-1]
	for i in 2:
		var view := {}
		var keys := ["cpu_ms","gpu_ms","draws","shadow_draws","primitives","shadow_primitives"]
		for k in keys.size():
			view[keys[k]] = columns[1+i*6+k][SAMPLES/2]
		# Some graphics drivers do not return timestamp queries.
		if view.gpu_ms==0.:
			view.gpu_ms=null
		values.views.append(view)
		if view.draws<=0 or (label=="full" and view.shadow_draws<=0):
			failures+=1
	print("PROFILE ",JSON.stringify(values))

func run():
	if DisplayServer.get_name()=="headless":
		printerr("FAIL real renderer required")
		quit(1)
		return
	var args := OS.get_cmdline_user_args()
	g = preload("res://src/main.tscn").instantiate()
	g.demo = true
	root.add_child(g)
	g.set_process(false)
	g.layout = 2 if "--horizontal" in args else 1
	g.site = 28 if "--river" in args else 23
	if "--cycle" in args:
		g.weather=5
	if "--performance" in args:
		g.prefs.values[4]=4
	g.prefs.scale = .85
	g.launch()
	if "--river" in args:
		for i in 2:
			g.riders[i].spawn(g.start_at(28)+Vector2(-2.+i*4.,-45.))
			g.riders[i].v.z=12.
			g.cameras[i].initialized=false
	for view in g.views:
		RenderingServer.viewport_set_measure_render_time(view.get_viewport_rid(),true)
	for frame in 72:
		for _step in 2:
			g.advance(1./120., DRIVE)
		g.update_scene(1./60.)
		if frame%8==0:
			await process_frame
			RenderingServer.force_draw(false,1./60.)
	g.ui.queue_redraw()
	await profile("full")
	var out := OS.get_environment("SLIPCREST_CAPTURE")
	if not out.is_empty():
		RenderingServer.force_sync()
		if root.get_texture().get_image().save_png(out)!=OK:
			failures+=1
	if "--quick" not in args:
		g.desert.key.shadow_enabled = false
		await profile("no_shadows")
		g.desert.key.shadow_enabled = true
		for field in g.fields:
			field.caster.hide()
		await profile("no_sand_caster")
		for field in g.fields:
			field.caster.show()
			for child in field.get_children():
				if child is MultiMeshInstance3D and child.multimesh in field.plants.batches:
					child.hide()
		await profile("no_plants")
		var ground := []
		for field in g.fields:
			for child in field.get_children():
				if child is MultiMeshInstance3D and child.multimesh in field.plants.batches:
					child.show()
			ground.append(field.mesh)
			field.mesh = null
		await profile("no_sand_surface")
		for i in 2:
			g.fields[i].mesh = ground[i]
			g.rigs[i].hide()
		await profile("no_rigs")
		for rig in g.rigs:
			rig.show()
		await profile("restored")
	g.garage()
	g.free()
	await create_timer(.3).timeout
	quit(int(failures>0))
