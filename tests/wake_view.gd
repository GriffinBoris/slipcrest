extends SceneTree
# Fixed-rate wheel crossing, camera looking back across the first channel.
const DT:=1./120.
var out:=OS.get_environment("SLIPCREST_CAPTURE")
var g
var errors:=0
var draw:=true
var frames:=0
var sample_time:=0.
var recorded:=PackedByteArray()
var field:SubViewport
var water

func _initialize():
	root.unfocusable=true
	run.call_deferred()

func capture(name:String):
	if not out: return
	var dest:=out.path_join(name+".png")
	if root.get_texture().get_image().save_png(dest)!=OK: errors+=1

func expect(ok:bool,message:String):
	if not ok:
		errors+=1
		printerr("FAIL ",message)

func read_field() -> PackedByteArray:
	RenderingServer.force_sync()
	return field.get_texture().get_image().get_data()

func inspect():
	var live:=read_field()
	var live_count:int=water.WakeCount
	var m=g.riders[0]
	var live_pos:Vector3=m.p
	var r=g.replay
	g.pause_ride()
	g.cursor=g.rows().find("Replay / Photo")
	if g.cursor<0:
		expect(false,"pause menu missing replay")
		return
	g.press(-2,"ok")
	r.playing=false
	r.cursor=r.history.First
	r.update(g,0.)
	expect(water.WakeCount==0,"no future disturbance in the early frames")
	r.cursor=sample_time
	r.update(g,0.)
	await process_frame
	RenderingServer.force_draw(false,1./30.)
	expect(water.WakeCount>0 and recorded==read_field(),"rewinding reproduces the live field byte for byte")
	capture("replay")
	var frozen:float=r.cursor
	r.update(g,.08)
	await process_frame
	RenderingServer.force_draw(false,1./30.)
	print("  paused ",frozen," -> ",r.cursor,", update ",field.render_target_update_mode,", unchanged ",recorded==read_field())
	expect(r.cursor==frozen and recorded==read_field(),"pause freezes the ripple field")
	r.cursor+=1.6
	r.update(g,0.)
	await process_frame
	RenderingServer.force_draw(false,1./30.)
	expect(read_field()!=recorded,"silt and crests evolve after exit")
	r.close(g)
	await process_frame
	RenderingServer.force_draw(false,1./30.)
	expect(water.WakeCount==live_count and live==read_field() and m.p==live_pos,"restore live wake and physics")
	var optical:bool=water.Optics
	g.prefs.values[11]=1 if optical else 2
	g.prefs.apply_scale(g)
	expect(water.Optics!=optical and water.material_override.get_shader_parameter("disturbed"),
		"changing terrain detail preserves active wake")
	water.Display(g.sand.clock+4.1)
	expect(water.WakeCount==0 and not water.material_override.get_shader_parameter("disturbed"),
		"four-second wake expires without another wet frame")

func run():
	if DisplayServer.get_name()=="headless":
		quit(1)
		return
	var args:=OS.get_cmdline_user_args()
	draw=not "--film" in args
	var verify:bool=draw and "--inspect" in args
	g=preload("res://src/main.tscn").instantiate()
	g.demo=true
	g.store_path="res://build/wake-%d.cfg"%OS.get_process_id()
	g.event_profile=g.store_path
	root.add_child(g)
	g.set_process(false)
	g.hud=false
	g.site=14
	g.layout=1 if "--split" in args else 0
	g.selection[0]=2
	g.selection[1]=5
	g.prefs.scale=.85
	if "--light" in args: g.prefs.values[11]=1
	if "--performance" in args: g.prefs.values[4]=4
	if "--afternoon" in args: g.weather=1
	if "--night" in args: g.weather=2
	g.sand.reseed(412)
	g.resize()
	g.launch()
	water=g.desert.get_node("WashSurface")
	field=water.get_node("WakeField")
	expect(not water.Optics if "--light" in args or "--performance" in args else water.Optics,"terrain quality")
	for i in g.active:
		var m=g.riders[i]
		m.spawn(Vector2(12868.+i*5.,204.))
		m.v.z=31.-i*4.
		m.gear=4
		for w in m.wheels: w.speed=m.v.z/w.radius
		g.cameras[i].initialized=false
	var samples:=[]
	var cpu:=[]
	var first_exit:=-1
	for frame in range(-18 if draw else 0,180):
		var start:=Time.get_ticks_usec()
		if frame>=0:
			var turn:bool=frame>=12 and frame<32
			for _step in 4:
				g.advance(DT,[[.92,0.,.78 if turn else 0.,0.,0.,turn],[.91,0.,-.24 if turn else 0.,0.,0.,false]])
		g.update_scene(1./30.)
		var m=g.riders[0]
		var wet:=0
		for w in m.wheels: wet+=int(w.contact and w.hit.y+w.sink<44.)
		if first_exit==-1 and frame>=25 and not wet: first_exit=frame
		if not "--follow" in args:
			var eye:=Vector3(12851.,55.,251.)
			var at:=Vector3(12866.,44.,230.)
			if "--low" in args:
				eye=Vector3(12857.,46.4,245.)
				at=Vector3(12866.,44.5,229.)
			if "--over" in args:
				eye=Vector3(12868.,71.,237.)
				at=Vector3(12868.,44.,231.)
			g.cameras[0].look_at_from_position(eye,at)
			g.cameras[0].fov=57.
		g.ui.queue_redraw()
		var step_us:=Time.get_ticks_usec()-start
		await process_frame
		if draw: RenderingServer.force_draw(false,1./30.)
		if frame<0: continue
		frames+=1
		if verify and frame==37:
			sample_time=g.sand.clock
			recorded=read_field()
			var image:=field.get_texture().get_image()
			var foam:=0.
			var fines:=0.
			var peak:=0.
			for z in range(image.get_height()/2-143,image.get_height()/2):
				for x in range(image.get_width()/2-51,image.get_width()/2+52):
					var px:=image.get_pixel(x,z)
					peak=maxf(peak,absf(px.r))
					foam=maxf(foam,px.g)
					fines=maxf(fines,px.b)
			print("  recorded field peak %.3f, foam %.3f, sediment %.3f, %d impulses"%[peak,foam,fines,water.WakeCount])
			expect(peak>.01 and foam>.1 and fines>.01,"offscreen pass produces all three signals")
		if frame in [3,13,21,27,37,45,55,70,92,126,167]:
			if draw: RenderingServer.force_sync()
			print("  frame ",frame," t ",snappedf(g.sand.clock,.01)," at ",m.p," wet ",wet)
			capture("turn_%03d"%frame)
		else:
			samples.append(Time.get_ticks_usec()-start)
			cpu.append(step_us)
	if draw: RenderingServer.force_sync()
	cpu.sort()
	samples.sort()
	print("Wake crossing ",frames," frames, first clear ",first_exit,", CPU %.2f / %.2f ms, p50 %.2f ms, p95 %.2f ms"%[cpu[cpu.size()/2]*.001,cpu[int(cpu.size()*.95)]*.001,samples[samples.size()/2]*.001,samples[int(samples.size()*.95)]*.001])
	if first_exit<=0: errors+=1
	if verify: await inspect()
	g.garage()
	expect(water.WakeCount==0,"garage clears wake history")
	g.free()
	# A synthetic clock can outrun the audio mixer when drawing on demand.
	if draw:
		for i in 16:
			OS.delay_msec(16)
			await process_frame
	else:
		await create_timer(.35).timeout
	print("Wake view: ",frames," frames, ",errors," failures")
	quit(1 if errors else 0)
