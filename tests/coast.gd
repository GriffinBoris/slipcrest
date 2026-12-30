extends SceneTree

static var Machine = load("res://src/simulation/vehicles/Machine.cs")
const Game = preload("res://src/main.tscn")
static var Sand = load("res://src/simulation/terrain/Sand.cs")
const Survey = preload("res://tests/CoastalFixture.cs")
const DT := 1. / 120.
const GAS := [1.,0.,0.,0.,0.,false]
const PARK := [0.,0.,0.,0.,0.,false]
var lab := Survey.new()
var checks := 0
var failures := 0


func _initialize():
	run.call_deferred()


func expect(ok:bool, label:String):
	checks += 1
	if not ok:
		printerr("FAIL ",label)
		failures += 1


func run():
	var children := root.get_child_count()
	var stress := "--stress" in OS.get_cmdline_user_args()
	survey()
	shelter()
	for id in 6:
		if stress:
			for seed_id in [0,412,999999]:
				for throttle in [.7,.85,1.]:
					ford(id,seed_id,throttle)
		else:
			ford(id,412,.85)
	shore(stress)
	await process_frame
	dispatch()
	await preload("res://tests/fixtures/scene_cleanup.gd").drain(self)
	expect(root.get_child_count() == children, "all game scenes left the tree")
	print("Kestrel Coast: %d checks, %d failures" % [checks,failures])
	quit(int(failures>0))


func survey():
	var link=preload("res://src/network/RoomLink.cs").new()
	for site in [15,16,17]:
		expect(lab.RoomStart(link,site)==2,"coast uses Razorback on existing relay")
	expect(lab.RoomStart(link,7)==0,"saved mark still launches at valley")
	var s = Sand.new()
	var tide := Vector2(0,-2578)
	var peat := Vector2(216,-2318)
	var dry := Vector2(0,-2510)
	var wet:Vector4 = s.contact_layers(tide.x,tide.y,0)
	var bog:Vector4 = s.contact_layers(peat.x,peat.y,0)
	print("  beach ",wet,"  creek ",bog,"  dune ",s.contact_layers(dry.x,dry.y,0))
	expect(wet.y>.8 and wet.x<.25 and wet.z>.8,"compacted wet beach")
	expect(bog.y>.95 and bog.x>.85 and bog.z<.3,"soft mud")
	expect(s.contact_layers(dry.x,dry.y,0).y<.15,"dry sand above high tide")
	for x in [-8184,-4092,0,4092,8184]:
		for z in [-1536,-1960,-2064,-2372,-2574,-3072]:
			expect(absf(s.base(x+.001,z)-s.base(x-.001,z))<.015,"smooth across atlas pages")
			expect(absf(s.base(x,z+.001)-s.base(x,z-.001))<.015,"smooth across blend and shelf")
	# The coast has a separate east-west period, independent of seed.
	for point in [tide, peat, dry, Vector2(-597,-2541)]:
		var tile:Vector2 = point+Vector2(16368,0)
		expect(absf(s.base(point.x,point.y)-s.base(tile.x,tile.y))<.001,"east-west shelf seam")
		expect(lab.MaterialAt(point).is_equal_approx(lab.MaterialAt(tile)),"east-west coastal materials")
	var lo := INF
	var hi := -INF
	for frame in 240:
		var t := frame / 30.
		var level := lab.Level(tide,t)
		lo = minf(lo,level)
		hi = maxf(hi,level)
		expect(absf(lab.Level(peat,t))<=.0141,"creek shelter")
		expect(absf(level-lab.Level(tide,t+720))<.0001,"wave periodicity")
	expect(hi-lo>.12 and lo<s.height(tide.x,tide.y) and hi>s.height(tide.x,tide.y),"moving intertidal boundary")


func shelter():
	# Integrate a full wave period at comparable depths on the open
	# beach and behind the western stacks. Sample above Nyquist.
	var coast = Sand.new()
	var open := Vector2(0,-2604)
	var lee := Vector2(-530,-2652)
	var offshore := Vector2(-530,-2858)
	expect(absf(coast.base(open.x,open.y)-coast.base(lee.x,lee.y))<.12,"paired sounding depth")
	expect(lab.Exposure(open).y>.98 and lab.Exposure(open).x>75.,"unbroken approach")
	expect(lab.Exposure(lee).y<.5 and lab.Exposure(lee).x<12.,"stack blocks swell")
	expect(lab.Exposure(offshore).y>.97,"seaward exposure")
	for x in [-8184,-4092,0,4092,8184,-530]:
		for z in [-3072,-2740,-2652,-2306]:
			var p := Vector2(x,z)
			var e:Vector2 = lab.Exposure(p)
			expect(e.is_equal_approx(lab.Exposure(p+Vector2(16368,0))),"exposure period")
			expect(lab.Exposure(p+Vector2(.002,0)).distance_to(lab.Exposure(p-Vector2(.002,0)))<.01,
				"exposure across atlas borders")
	var swell := 0.
	var cove := 0.
	const SAMPLES := 720*8
	for k in SAMPLES:
		swell += pow(lab.Level(open,k*.125),2.)
		cove += pow(lab.Level(lee,k*.125),2.)
	var ratio := sqrt(cove/swell)
	print("  RMS wave height, open %.3f m lee %.3f m (%.0f%%)" % [
		sqrt(swell/SAMPLES),sqrt(cove/SAMPLES),ratio*100.])
	expect(swell/SAMPLES>.04 and ratio>.30 and ratio<.57,"shelter without suppressing the tide")


func ford(id:int, seed_id:int, throttle:float):
	var s = Sand.Create(seed_id)
	var m = Machine.Create(s,id)
	m.spawn(Vector2(216,-2350))
	var wet := 0
	var rut := 0.
	var drag := 0.
	var valid := true
	var peak := 0.
	for tick in 1800:
		m.step(DT,throttle,0.,0.,0.,0.,false)
		s.settle(DT)
		valid = valid and m.p.is_finite() and m.v.is_finite()
		var immersed := false
		for w in m.wheels:
			if w.contact and w.hit.y+w.sink<-.05 and w.moisture>.85:
				immersed = true
				rut = maxf(rut,-s.offset(w.hit.x,w.hit.z))
		wet += int(immersed)
		if immersed:
			drag = maxf(drag,peak-m.v.length())
		peak = maxf(peak,m.v.length())
		if m.disabled>0 or m.p.z>=-2286 or not valid:
			break
	var tag := "%d seed %d gas %.2f" % [id,seed_id,throttle]
	print("  ford %s z %.2f, %d wet ticks, %.3f m rut, %.1f m/s lost, %d falls" % [tag,m.p.z,wet,rut,drag,m.crash_count])
	expect(valid and wet>25,"submerged contact "+tag)
	expect(rut>.009,"cut the muddy bed "+tag)
	expect(m.p.z>=-2286 and m.crash_count==0,"leave creek under power "+tag)


func dispatch():
	var g = Game.instantiate()
	g.demo = true
	root.add_child(g)
	g.site=15
	g.launch()
	for i in 32:
		g.atlas.calls=i
		g.atlas.dispatch(g)
		var at:Vector2 = g.atlas.origin
		# Preparation cuts a pit up to .44 m into the selected dry site.
		var floor_y:float=g.sand.height(at.x,at.y)
		var grade:float=floor_y-g.sand.offset(at.x,at.y)
		expect(g.atlas.stranded!=null and grade>=.71 and floor_y>.26,
			"land-based call %d %s %s, grade %.3f floor %.3f"%[i,at,g.status,grade,floor_y])
		if g.atlas.stranded:
			g.atlas.dispatch(g)
	g.garage()
	g.free()


func shore(stress:bool):
	var g = Game.instantiate()
	g.demo = true
	root.add_child(g)
	g.layout = 1
	g.site = 15
	var models := [0,1,2,3,4,5] if stress else [0,5]
	for id in models:
		g.selection[0] = id
		g.selection[1] = 4
		g.launch()
		var m = g.riders[0]
		var parked:Vector3 = g.riders[1].p
		m.spawn(Vector2(12,-2562),PI)
		var far: float = m.p.z
		var wet := false
		var peak := 0.
		var speed := 0.
		for tick in 1560:
			# On the gas a light machine skims on and on. Shut it well out to sink.
			g.advance(DT,[GAS if far>-2640. else PARK,PARK])
			if m.p.z<far:
				far = m.p.z
				speed = m.v.length()
			if m.p.z<-2577:
				for w in m.wheels:
					wet = wet or (w.contact and w.moisture>.8 and w.hit.y<0)
			peak = maxf(peak,m.v.length())
			if m.p.z>far+6: break
		print("  sea %d z %.2f to %.2f, %.1f to %.1f m/s" % [id,far,m.p.z,peak,speed])
		expect(wet and far<-2583,"shore entry")
		expect(m.p.z>far+6 and m.basis.z.z>.7 and m.v.length()<.01,"deep water return")
		expect(g.sand.height(m.p.x,m.p.z)>.4 and m.p.z<-2500,"return near water on dry beach")
		expect(g.riders[1].p.distance_to(parked)<.01,"other rider undisturbed %s -> %s"%[parked,g.riders[1].p])
	g.riders[0].spawn(Vector2(7,-2890))
	for tick in 4:
		g.advance(DT,[PARK,PARK])
	expect(g.riders[0].p.y>1. and absf(g.riders[0].p.x-7.)<20,"deep marker fallback")
	g.free()
