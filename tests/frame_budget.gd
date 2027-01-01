extends SceneTree
# Standalone, real renderer. The optional swap includes display backpressure.
# tools/benchmark controls the window size and disables automatic drawing.
const STEP := 1./120.
const CRUISE := [[.85,0.,.14,0.,0.,false],[.7,0.,-.1,0.,0.,false]]
const CROSSING := [[.85,0.,0.,0.,0.,false],[.87,0.,0.,0.,0.,false]]
const FULL_LOCK := [[1.,0.,1.,0.,0.,true]]
const LAUNCH := [[1.,0.,0.,0.,0.,false]]
const DRAW_LIMIT := {"garage":1450,"solo":1750,"split":4700,"drift":1800,"soak":1900,
	"beach":1750,"river":1750,"split_places":4700,"dunes":1750,"mud":1750,"lava":1750}
const SCENES := {"beach":23,"river":28,"split_places":27,"dunes":24,"mud":27,"lava":31}
var g
var failures:=0
var present:=false
var managed := preload("res://tests/ManagedMetrics.cs").new()


func _initialize():
	root.unfocusable=true
	run.call_deferred()


func check(ok:bool, reason:String):
	if not ok:
		printerr("FAIL ",reason)
		failures+=1


func line_up():
	var m=g.riders[0]
	# Level loose sand at the foot of the high dunes.
	m.spawn(Vector2(1376.,-740.))
	m.v.z=44.
	m.gear=4
	for wheel in m.wheels:
		wheel.speed=44./wheel.radius
	g.cameras[0].initialized=false


func memory() -> Dictionary:
	return {"heap_mib":int(Performance.get_monitor(Performance.MEMORY_STATIC))>>20,
		"main_allocated_bytes":managed.ThreadBytes, "managed_allocated_mib":managed.AllocatedMiB, "page_loads":g.sand.soil.PageLoads,
		"managed_mib":managed.HeapMiB, "managed_full_gc":managed.FullCollections,
		"textures_mib":RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED)>>20,
		"objects":int(Performance.get_monitor(Performance.OBJECT_COUNT)),
		"resources":int(Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT)),
		"resident":g.sand.tiles.size(),"archived":g.sand.archived.size()}


func section(label:String,frames:int):
	var samples:=PackedInt64Array()
	var simulation:=PackedInt64Array()
	var ride:=label!="garage"
	var coastal:=label in SCENES
	var drift:=label in ["drift","soak"]
	var before:Dictionary
	var start:=0
	var peak_draws:=0
	var peak_primitives:=0
	check(g.fields.size()==g.active,"one terrain per camera")
	for frame in range(-24,frames):
		if frame==0:
			RenderingServer.force_sync()
			before=memory()
			start=Time.get_ticks_usec()
		var t:=Time.get_ticks_usec()
		await process_frame
		var a:=Time.get_ticks_usec()
		if ride and frame>=0:
			if drift and frame%360==0:
				line_up()
			for k in 2:
				var input:=CROSSING if coastal else CRUISE
				if drift:
					input=FULL_LOCK if frame%360>=17 else LAUNCH
				g.advance(STEP,input)
		var b:=Time.get_ticks_usec()
		if ride:
			g.update_scene(STEP*2.)
		else:
			g.menu_time+=STEP*2.
			g.orbit_menu()
		g.ui.queue_redraw()
		RenderingServer.force_draw(present,STEP*2.)
		if frame<0:
			continue
		peak_draws=maxi(peak_draws,RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
		peak_primitives=maxi(peak_primitives,RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))
		simulation.append(b-a)
		samples.append(Time.get_ticks_usec()-t)
	RenderingServer.force_sync()
	var elapsed:=Time.get_ticks_usec()-start
	var after:=memory()
	samples.sort()
	simulation.sort()
	var low_count:=ceili(frames*.01)
	var slow_us:=0
	for i in low_count:
		slow_us+=samples[frames-1-i]
	var spikes:=0
	var long_frames:=0
	for duration in samples:
		if duration>20000:
			long_frames+=1
		if duration>maxi(33340,2*samples[frames/2]):
			spikes+=1
	var row:={"name":label,"frames":frames,"scale":g.views[0].scaling_3d_scale,
		"avg_fps":1.e6*frames/elapsed,"low_1_fps":1.e6*low_count/maxi(1,slow_us),
		"mean_ms":elapsed*.001/frames,"p95_ms":samples[ceili(frames*.95)-1]*.001,
		"p99_ms":samples[ceili(frames*.99)-1]*.001,"max_ms":samples[-1]*.001,
		"spikes":spikes,"sim_p95_ms":simulation[ceili(frames*.95)-1]*.001,
		"over_20ms_pct":100.*long_frames/frames,"median_ms":samples[frames/2]*.001,
		"draws":peak_draws,"primitives":peak_primitives,"before":before,"after":after,
		"edits":g.sand.edits,"cameras":g.active}
	if coastal:
		var m=g.riders[0]
		row["end"]=[m.p.x,m.p.y,m.p.z]
		row["falls"]=m.crash_count
		check(label=="lava" or g.sand.edits>4000,"active ground in "+label)
	print("BENCH ",JSON.stringify(row))
	check(peak_draws>0 and peak_draws<=DRAW_LIMIT[label],label+" draw calls")
	check(g.riders[0].p.is_finite() and g.fields.size()==g.active,"valid rider and terrain count")
	check(after.resident<=g.sand.resident_limit,"resident sand budget")
	if drift:
		check(after.resident>12 and g.sand.edits>100000,"drift changed real terrain")
	if label=="soak":
		# A new path may legitimately allocate 144 KiB per new sand tile.
		var growth:=maxi(0,after.resident-before.resident)
		check(after.heap_mib-before.heap_mib<96+ceili(growth*.16),"bounded heap after warm drift")
		check(after.managed_mib-before.managed_mib<96,"bounded managed heap after warm drift")
		check(after.textures_mib-before.textures_mib<96,"bounded texture memory")
		check(after.resources-before.resources<256,"bounded resource count")


func run():
	if DisplayServer.get_name()=="headless":
		printerr("FAIL real renderer required")
		quit(1)
		return
	g=preload("res://src/main.tscn").instantiate()
	g.demo=true
	root.add_child(g)
	g.set_process(false)
	g.site=23
	var args := OS.get_cmdline_user_args()
	present="--present" in args
	if "--cycle" in args:
		g.weather=5
		g.desert.conditions(g.weather,0.,g.riders)
	if "--performance" in args:
		g.prefs.values[4]=4
	elif "--native" in args:
		g.prefs.values[4]=0
	g.prefs.scale=1.
	g.resize()
	var device:={"gpu":RenderingServer.get_video_adapter_name(),
		"driver":RenderingServer.get_current_rendering_driver_name(),"resolution":str(root.size),
		"godot":Engine.get_version_info().string,"high":g.high}
	if present:
		device["refresh_hz"]=DisplayServer.screen_get_refresh_rate(root.current_screen)
		device["vsync"]=DisplayServer.window_get_vsync_mode()
	print("DEVICE ",JSON.stringify(device))
	await section("garage",120)
	g.prefs.scale=1. if "--native" in args else .85
	g.prefs.cuts=0 if "--native" in args else spec.RidePreferencesCuts
	g.launch()
	await section("solo",180)
	g.garage()
	g.layout=2 if "--horizontal" in args else 1
	g.launch()
	await section("split",120)
	g.garage()
	g.layout=0
	g.selection[0]=2
	g.builds[0][2]=[1,4,4,0,0]
	g.sand.reseed(0)
	g.launch()
	line_up()
	await section("drift",360)
	var seconds:=OS.get_environment("SLIPCREST_SOAK_SECONDS").to_int()
	if seconds>0:
		await section("soak",seconds*60)
	g.garage()
	if "--places" in args:
		# One view of each kind of ground, and two far apart at once.
		for district in SCENES:
			g.site=SCENES[district]
			g.layout=(2 if "--horizontal" in args else 1) if district=="split_places" else 0
			g.selection[0]=2
			g.selection[1]=4
			g.sand.reseed(412)
			g.launch()
			if g.active==2:
				g.riders[1].spawn(Vector2(2329.,134.))
				g.cameras[1].initialized=false
				g.update_scene(STEP*2.)
			await section(district,240)
			g.garage()
	g.free()
	await create_timer(.3).timeout
	print("Frame budget failures ",failures)
	quit(int(failures>0))
