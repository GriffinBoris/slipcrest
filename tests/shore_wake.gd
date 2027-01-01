extends SceneTree
# Real split-screen riders a kilometre apart. Verify water in
# world coordinates as a camera moves, the players meet and replay seeks.
const DT := 1. / 120.
const INPUT := [[.72,0.,0.,0.,0.,false],[.65,0.,0.,0.,0.,false]]
var ride
var sea
var wakes
var checks := 0
var failures := 0


func _initialize():
	root.unfocusable = true
	run.call_deferred()


func expect(ok: bool, message: String):
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", message)


func draw():
	await process_frame
	RenderingServer.force_draw(false, 1. / 30.)
	RenderingServer.force_sync()


func shader(key: String):
	return sea.material_override.get_shader_parameter(key)


func read_map(second: bool = false) -> Image:
	return wakes.get_node("Far" if second else "Near").get_texture().get_image()


func peak(img: Image) -> Vector3:
	var result := Vector3.ZERO
	for y in range(0,768,2):
		for x in range(0,768,2):
			var sample := img.get_pixel(x,y)
			result = result.max(Vector3(absf(sample.r),sample.g,sample.b))
	return result


func same_world_area(a: Image, b: Image, offset: Vector2i) -> float:
	var worst := 0.
	for y in range(96,672,2):
		for x in range(96,672,2):
			var p := a.get_pixel(x,y)
			var q := b.get_pixel(x-offset.x,y-offset.y)
			worst = maxf(worst,maxf(absf(p.r-q.r),maxf(absf(p.g-q.g),absf(p.b-q.b))))
	return worst


func inspect():
	var first := read_map()
	var second := read_map(true)
	var active:int = wakes.WakeCount
	var t:float = ride.sand.clock
	var a:Transform3D = ride.cameras[0].transform
	var b:Transform3D = ride.cameras[1].transform
	var centers:Vector4 = shader("wake_centers")
	var state:Vector3 = ride.riders[0].p
	expect(shader("wake_mask")==3 and active>20,"both grid sections active")
	expect(absf(shader("seconds")-fposmod(t+ride.sand.sky_offset,720.))<.0001,"phases use room offset")
	for area in [first,second]:
		var strength := peak(area)
		print("  coastal amplitudes ", strength)
		expect(strength.x>.012 and strength.y>.028 and strength.z>.001,"height, foam and suspended sediment")

	ride.cameras[0].position += Vector3(8.,0.,-8.)
	ride.WaterAt(t)
	await draw()
	var moved:Vector4 = shader("wake_centers")
	var shift := Vector2i(roundi((moved.x-centers.x)*6.),roundi((moved.y-centers.y)*6.))
	var error := same_world_area(first,read_map(),shift)
	print("  grid shift ",shift," maximum world-space difference ",error)
	expect(shift==Vector2i(48,-48) and error<.006,"same water after grid shift")
	expect(second.get_data()==read_map(true).get_data(),"unaffected second observer")
	ride.cameras[0].transform = a
	ride.cameras[1].transform = a
	ride.WaterAt(t)
	await draw()
	expect(shader("wake_mask")==1 and wakes.WakeCount<active,"single grid when the views meet")
	expect(first.get_data()==read_map().get_data(),"overlap does not double the wave")
	ride.cameras[1].transform = b
	ride.WaterAt(t)
	await draw()
	expect(shader("wake_mask")==3 and second.get_data()==read_map(true).get_data(),"restore remote patch")
	var optics:String = sea.material_override.shader.resource_path
	ride.prefs.values[11] = 2 if optics.ends_with("_light.gdshader") else 1
	ride.prefs.apply_scale(ride)
	expect(sea.material_override.shader.resource_path!=optics and shader("wake_mask")==3,"live quality change")
	ride.WaterAt(t+12.1)
	expect(wakes.WakeCount==0 and shader("wake_mask")==0,"expire without a new physics sample")
	ride.WaterAt(t)
	await draw()
	expect(wakes.WakeCount==active and read_map().get_data()==first.get_data(),"seek restores both grids")

	ride.pause_ride()
	ride.cursor = ride.rows().find("Replay / Photo")
	if ride.cursor<0:
		expect(false,"replay unavailable")
		return
	ride.press(-2,"ok")
	var replay = ride.replay
	replay.playing = false
	replay.cursor = t-.48
	replay.update(ride,0.)
	await draw()
	var paused := read_map().get_data()
	expect(wakes.WakeCount>0 and wakes.WakeCount<active,"scrub removes future strokes")
	replay.update(ride,.25)
	await draw()
	expect(paused==read_map().get_data(),"paused ripples stay fixed")
	replay.close(ride)
	await draw()
	expect(first.get_data()==read_map().get_data() and second.get_data()==read_map(true).get_data(),
			"return to both live cameras")
	expect(ride.riders[0].p==state,"presentation has no effect on physics")


func run():
	if DisplayServer.get_name()=="headless":
		quit(1)
		return
	ride = preload("res://src/main.tscn").instantiate()
	ride.demo = true
	ride.store_path = "res://build/shore-wake-%d.cfg"%OS.get_process_id()
	ride.event_profile = ride.store_path
	root.add_child(ride)
	ride.set_process(false)
	ride.hud = false
	ride.site = 23
	ride.layout = 1
	ride.selection[0] = 2
	ride.selection[1] = 5
	ride.prefs.scale = .85
	ride.prefs.cuts = 4
	if "--light" in OS.get_cmdline_user_args(): ride.prefs.values[11] = 1
	ride.sand.reseed(412)
	ride.resize()
	ride.launch()
	sea = ride.desert.get_node("Water")
	wakes = ride.desert.get_node("Wakes")
	ride.sand.sky_offset = 123.5
	# Far enough up the beach that no wave floods the machine. The game would bring it
	# back to dry ground, and the replay would begin there.
	var shore: Vector2 = preload("res://tests/IslandFixture.cs").new().Strand(-300.,4.)
	for i in 2:
		var m = ride.riders[i]
		# One along the surf of Long Beach, one through the shallows of Glass Lake.
		m.spawn(Vector2(1272.,-548.) if i else shore,0. if i else PI)
		m.v = m.basis.z*(9. if i else 16.)
		m.gear = 3
		for w in m.wheels: w.speed = m.v.length()/w.radius
		ride.cameras[i].initialized = false
	ride.update_scene(1./30.)
	for frame in 34:
		for k in 4: ride.advance(DT,INPUT)
		ride.update_scene(1./30.)
		await draw()
	await inspect()
	ride.garage()
	expect(wakes.WakeCount==0 and shader("wake_mask")==0,"garage clears the ocean history")
	ride.free()
	var gc = preload("res://tests/ManagedMetrics.cs").new()
	for cycle in 2:
		await process_frame
		gc.DrainFinalizers()
	for i in 17:
		OS.delay_msec(16)
		await process_frame
	print("Shore wake: %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))
