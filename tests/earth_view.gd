extends SceneTree

static var CopperRunApi = load("res://src/delivery/CopperRun.cs")
# Use identical locations, 120 Hz input and live renderers for both passes.
const DT:=1./120.
func _initialize():
	root.unfocusable=true
	run.call_deferred()
func run():
	var g=preload("res://src/main.tscn").instantiate()
	g.demo=true
	root.add_child(g)
	var seq=preload("res://src/delivery/DispatchTour.cs").new()
	var job=CopperRunApi.create()
	CopperRunApi.attach(job, g)
	var works=preload('res://src/delivery/Works.cs').new()
	g.desert.add_child(works)
	works.start(g,job)
	seq.setup(g,job,works)
	var path=OS.get_environment('CAPTURE')
	var preview="--stills" in OS.get_cmdline_user_args()
	var m=g.riders[0]
	var spray=g.plumes[0]
	var max_grains:=0
	var max_mass:=0.
	var c:Camera3D=g.cameras[0]
	seq.spawn(Vector2(0.,-30.),0.)
	spray.Seed(82679)
	for n in 16:
		g.update_scene(.033)
		await RenderingServer.frame_post_draw
	for n in 480:
		var t:=float(n)/30.
		if n==144:seq.spawn(Vector2(16.,40.),.068)
		if n==234:seq.spawn(Vector2(-118.,-100.),.0)
		if n==312:seq.spawn(Vector2(-327.,135.),.0)
		if n==390:seq.spawn(Vector2(0.,50.),.0)
		for j in 4:
			var pull:=1. if (n>=9 and n<116) or n>=390 else 0.
			var brake:=1. if (n>=9 and n<54) else 0.
			g.advance(DT,[[pull,brake,0.,0.,0.,false]])
			CopperRunApi.tick(job, g, DT)
			max_mass=maxf(max_mass,g.sand.tossed)
		g.update_scene(1./30.)
		works.render_live(g,1./30.)
		max_grains=maxi(max_grains,spray.Active)
		var p:Vector3=m.p
		if n<144:
			var side:=p+Vector3(-4.7-1.2*t,1.06+.35*t,-1.45-.54*t)
			side.y=maxf(side.y,g.sand.base(side.x,side.z)+.55)
			seq.shot(side,p+Vector3(0.,.16,-1.4),38.)
		elif n<234:
			var s:=(t-4.8)/3.
			seq.shot(seq.pos(24.+s*9.,2.65+s*1.5,16.+s*6.),seq.pos(16.,3.3,48.),44.)
		elif n<312:
			var s:=(t-7.8)/2.6
			seq.shot(seq.pos(-123.+s*3.,.45,-104.),seq.pos(-120.+s*3.,.08,-100.),42.)
		elif n<390:
			var s:=(t-10.4)/2.6
			seq.shot(seq.pos(-332.+s*22.,63.,102.+s*23.),seq.pos(-328.,6.,224.),51.)
		else:
			c.portrait(0.)
		if not preview or n in [8,34,52,62,78,97,123,157,202,251,302,334,377,406,460,479]:
			await RenderingServer.frame_post_draw
			if preview:
				await RenderingServer.frame_post_draw
				root.get_texture().get_image().save_png(path.path_join("%03d.png"%n))
		if n%30==12:print("frame ",n," height ",p.y," grains ",spray.Active," volume ",g.sand.tossed)
	var ok:bool=seq.min_eye>.16 and max_grains>100 and max_mass>0.
	print("FIELD VIEW ","PASS" if ok else "FAIL"," minimum clearance ",seq.min_eye," peak grains ",max_grains," peak volume ",max_mass)
	g.garage()
	await create_timer(.38).timeout
	g.free()
	await create_timer(.29).timeout
	quit(0 if ok else 1)
