extends SceneTree
# Opt-in rendering check. Use the same --disable-render-loop as frame_budget.
const OUT = "res://build/qa/playground/"
const INPUT = [[.9,0.,0.,0.,0.,false],[.86,0.,0.,0.,0.,false]]

func _initialize():
	root.unfocusable = true
	run.call_deferred()

func run():
	if DisplayServer.get_name()=="headless":
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var g = preload("res://src/main.tscn").instantiate()
	g.demo = true
	root.add_child(g)
	g.set_process(false)
	g.site = 14
	g.selection[0] = 2
	g.prefs.scale = .85
	g.resize()
	g.launch()
	var m = g.riders[0]
	var errors := 0
	var start:Vector2 = g.start_at(14)
	var targets := [0,47,76,104,133]
	var times := PackedInt64Array()
	for frame in range(-30,720):
		await process_frame
		var start := Time.get_ticks_usec()
		if frame>=0:
			for _i in 2:
				g.advance(1./120.,INPUT)
		g.update_scene(1./60.)
		g.ui.queue_redraw()
		RenderingServer.force_draw(false,1./60.)
		if frame<0:
			continue
		if not targets.is_empty() and m.p.z>=start.y+targets.front()-.1:
			RenderingServer.force_sync()
			var path := OUT + "ford_%d.png" % targets.pop_front()
			if root.get_texture().get_image().save_png(path)!=OK:
				errors+=1
			print("Wash ",path," ",m.p," speed ",m.v.length())
		else:
			times.append(Time.get_ticks_usec()-start)
		if m.disabled>0. or m.p.z>start.y+146.:
			break
	times.sort()
	print("Wash crossing, %d frames, p50 %.2f ms, p95 %.2f ms, end %s" % [times.size(), times[times.size()/2]*.001,times[int(times.size()*.95)]*.001,m.p])
	if not targets.is_empty() or m.disabled>0. or m.p.z<start.y+146.:
		errors+=1
	g.garage()
	g.sand.reseed(0)
	g.layout=1
	g.launch()
	for frame in 32:
		await process_frame
		if frame==0:
			for i in 2:
				g.riders[i].spawn(start+Vector2(-2.+i*4.,45.))
				g.riders[i].v.z=12.
				g.cameras[i].initialized=false
		g.advance(1./120.,INPUT)
		g.update_scene(1./120.)
		g.ui.queue_redraw()
		RenderingServer.force_draw(false,1./120.)
	RenderingServer.force_sync()
	if root.get_texture().get_image().save_png(OUT+"split.png")!=OK or g.fields.size()!=2:
		errors+=1
	g.garage()
	g.free()
	await create_timer(.3).timeout
	quit(1 if errors else 0)
