extends SceneTree

static var spec = preload("res://tests/RideFixtures.cs").new()
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")
static var RoomCampApi = load("res://src/network/RoomCamp.cs")
static var RoomRiderApi = load("res://src/network/RoomRider.cs")
static var RoomSandApi = load("res://src/simulation/multiplayer/RoomSand.cs")
static var SandApi = load("res://src/simulation/terrain/Sand.cs")
static var TrailStoreApi = load("res://src/storage/TrailStore.cs")

const Game = preload("res://src/main.tscn")
const Room = preload("res://src/network/RoomRide.cs")
const Rally = preload("res://src/gameplay/Rally.cs")
const Machine = preload("res://src/simulation/vehicles/Machine.cs")
const Sand = preload("res://src/simulation/terrain/Sand.cs")
const SkyWorld = preload("res://src/rendering/terrain/DesertSky.cs")
const DT := 1./120.
const FILE := "res://build/living-sands-test.cfg"
var home: Vector2
var checks := 0
var failures := 0


func _initialize():
	run.call_deferred()


func expect(ok: bool, description: String):
	checks += 1
	if not ok:
		printerr("FAIL ",description)
		failures += 1


const Flat = preload("res://tests/fixtures/LivingSandsFlat.cs")


func banks():
	var s := Flat.new()
	for y in range(-6,7):
		for x in range(-4,8):
			s.add(Vector2i(x,y),.21 if x < 0 else -.12,0.,false)
	s.peel_bank(Vector2(6.*spec.SandPitch,0.),Vector2.RIGHT,7.*spec.SandPitch,1.)
	expect(s.slides.size()==1 and s.slides[0].last>s.clock,"unsupported bank waits before failure")
	var before := volume(s)
	for i in 8:
		s.settle(DT)
	expect(s.slid==0.,"delayed slab")
	for i in 66:
		s.settle(DT)
	expect(s.slid>.00001,"fractured bank moves after unloading")
	expect(absf(volume(s)-before)<.000001,"slab conserves volume")
	s.reseed(6)
	expect(not s.slides and s.slid==0.,"no stale failures on new seed")


func volume(s) -> float:
	var total := 0.
	for key in s.tiles:
		for h in s.tiles[key].get_data().to_float32_array():
			total += h
	return total * spec.SandPitch * spec.SandPitch


func weather():
	var s = SandApi.Create(3)
	var d := SkyWorld.new()
	root.add_child(d)
	var m = MachineApi.Create(s)
	var paths := []
	for sky in [0,5]:
		d.conditions(sky,.1,[m])
		expect(s.fronts,"storms come with the weather")
		for lap in range(1,5):
			var now: Vector2 = s.storm_progress(0.)
			var began: float = (lap-now.x)*480.-now.y/23.
			expect(lap>1 or began>=90. and began<150.,"a storm finds every ride within its first minutes")
			# The middle of the wall reaches one place and twenty seconds later another.
			var arrival := began+65.
			var here: Vector2 = s.storm_point(arrival,0.,0.)
			var there: Vector2 = s.storm_point(arrival+20.,0.,0.)
			var beside: Vector2 = s.storm_point(arrival,1500.,0.)
			var near := Vector3(here.x,0.,here.y)
			var far := Vector3(there.x,0.,there.y)
			paths.append([here,(there-here).normalized()])
			expect(absf(s.storm_due(arrival-15.,near)-15.)<.01 and is_inf(s.storm_due(arrival-15.,Vector3(beside.x,0.,beside.y))),"its warning reaches only those in its way")
			for age in [-40.,-10.,2.,12.,24.,58.,100.]:
				s.clock = arrival+age
				d.conditions(sky,.1,[m])
				for at in [near,far]:
					var v = (s.flow_at(s.clock+.05,at).x-s.flow_at(s.clock-.05,at).x)*10.
					expect(absf(v-s.flow_at(s.clock,at).z)<.03,"continuous integrated wind")
				var inside: bool = age==12. or age==24.
				if age<60.: expect(d.front.y>0.,"the wall is in sight")
				if inside:
					var rest: Vector3 = m.p
					m.p = near
					expect(s.air_at(near).length()>13. and s.veil(near)>.95 and d.lamps_at(m),"gale, dust and lamps")
					m.p = rest
				if age==-10. or age==100.: expect(s.air_at(near).length()<8. and s.veil(near)==0.,"clear air on both sides")
				if age==12.: expect(s.veil(far)==0. and s.air_at(far).length()<8.,"the storm has not reached the next valley")
				if age==24.: expect(s.veil(far)>.5,"and then it has")
				expect(s.veil(Vector3(beside.x,0.,beside.y))==0.,"it leaves a way around")
			expect(s.veil(Vector3(-1520.,0.,120.))==0. and s.veil(Vector3(-2300.,0.,-950.))==0.,"the mountains stay clear")
	for seed in [0,3,71]: expect(spec.StormFaults(seed)==0,"a storm is sound from the second it forms to its last")
	for i in 3:
		expect(paths[i][0].distance_to(paths[i+1][0])>100. or paths[i][1].dot(paths[i+1][1])<.98,"every storm goes its own way")
	s.clock = 0.
	var one: Vector2 = s.storm_progress(0.)
	s.clock = (1.-one.x)*480.-one.y/23.+85.
	var eye: Vector2 = s.storm_point(s.clock,0.,400.)
	m.p = Vector3(eye.x,0.,eye.y)
	var far: Vector3 = m.p
	d.conditions(0,.1,[m])
	var dim: float = d.key.light_energy
	s.clock += 200.
	d.conditions(0,.1,[m])
	expect(d.veil==0. and d.key.light_energy>dim*4.,"daylight returns behind the storm")
	d.conditions(3,.1,[m])
	expect(not s.fronts and d.front.y==0.,"a standing sandstorm has no wall")
	expect(s.flow_at(9.,far)==s.airflow(9.) and s.veil(far)==1.,"and blows the same everywhere")
	d.free()


func garage():
	var g = Game.instantiate()
	g.demo = true
	root.add_child(g)
	g.mode = spec.RideGameModeShop
	g.selection[0] = 4
	g.customize("Motor",1)
	g.customize("Build slot",1)
	expect(g.value("Motor")=="Stock" and g.value("Build slot")=="Build B","independent build slot")
	g.customize("Tires",1)
	g.customize("Performance lab",1)
	expect(g.pit.lab and "Rebound" in g.rows(),"lab via workshop")
	for item in spec.WorkshopLabels:
		g.customize(item,1)
	var m = g.riders[0]
	expect(m.wear and m.paddle<1. and m.physics.Coupling>0. and m.livery==1,"setup reaches chassis")
	expect(m.dyno(6800.).x > MachineApi.Create(g.sand,4).dyno(6800.).x,"dyno reflects installed turbo")
	g.close_shop()
	g.customize("Build slot",-1)
	expect(g.value("Motor")=="Torque" and not g.riders[0].wear,"first build kept its motor")
	g.customize("Build slot",1)
	g.demo = false
	g.store_path = FILE
	expect(g.save_stats(),"save build slots")
	g.demo = true
	g.free()
	g = Game.instantiate()
	g.store_path = FILE
	root.add_child(g)
	g.demo = true
	expect(g.value("Build slot")=="Build B" and g.riders[0].wear,"load advanced setup")
	g.launch()
	g.advance(DT,[[0.,0.,0.,0.,0.,false]])
	for n in 10:
		var place: Vector2 = spec.PlaceAt(spec.PlaceIds[n])
		g.landscape.refresh(g.sand,[place])
		var site = g.landscape.active[Vector2i(n,-1000000)]
		g.riders[0].p = Vector3(site.center.x,0.,site.center.y)
		g.riders[0].grounded = true
		g.pit.track(g,.25)
		g.pit.track(g,.25)
	expect(g.pit.book[0].places.size()==10,"unique discoveries")
	var jumper = g.riders[0]
	for jump in [[31.,1.2],[12.,.7],[80.,.3]]:
		jumper.landing_time = 2.
		jumper.last_distance = jump[0]
		jumper.last_air = jump[1]
		g.pit.track(g,.25)
	g.pit.save_book(g.config)
	g.pit.load_book(g.config)
	expect(g.pit.book[0].places.size()==10 and g.pit.book[1].places.is_empty(),"separate journals")
	expect(g.pit.longest(0,jumper.kind)==31. and g.pit.longest(0,0)==0. and g.pit.longest(1,jumper.kind)==0.,"the longest jump is kept for each rider and machine, and a hop is none")
	g.garage()
	g.mode = spec.RideGameModeShop
	g.customize("Livery",-1)
	g.customize("Livery",-1)
	expect(g.value("Livery")=="Ember","landmark unlock")
	g.free()
	DirAccess.remove_absolute(FILE)
	var s := Flat.new()
	for k in 6:
		var rider = MachineApi.Create(s,k,[1,4,3,1,1])
		rider.equip([2,1,2,2,2,2,1,3])
		rider.spawn(Vector2.ZERO)
		for i in 120:
			rider.step(DT,.8,0.,.12,0.,0.,false)
			s.settle(DT)
		expect(rider.p.is_finite() and rider.v.length()>1. and rider.boost>0.,"tuned launch %d"%k)
		rider.damage = .5
		rider.temperature = 145.
		rider.spawn(Vector2.ZERO)
		expect(rider.damage==.5,"restart keeps wear")
		rider.service()
		expect(rider.temperature<90. and rider.damage==0.,"service")
		s.reseed(0)


func player(id: int, leader = null):
	var g = Game.instantiate()
	g.demo = true
	g.store_path = FILE
	root.add_child(g)
	g.menu_pad = -2
	g.session = Room.new()
	var link = g.session.room
	link.hosting = true
	link._notice('{"you":%d,"world":"000000000005","code":"0050","name":"Quiet Valley","public":false}'%id)
	link._notice('{"roster":[[1,0],[2,1],[3,2]]}')
	# Whoever joins waits for the leader's start before the ride begins.
	if leader: link.incoming.append(PackedByteArray([1,0]) + leader.session.rally.packet(leader))
	g.session.tick(g)
	return g


func send(a,b):
	var frame := PackedByteArray([a.session.room.you,0])
	frame.append_array(a.session.rally.packet(a))
	b.session._frame(b,frame)


func confirm(g, label: String):
	g.pause_ride()
	g.cursor = g.rows().find(label)
	expect(g.cursor>=0,"menu "+label)
	g.press(-2,"ok")


func group():
	var a = player(1)
	a.sand.clock = 62.
	var b = player(2,a)
	var c = player(3,a)
	var ra: Rally = a.session.rally
	var rb: Rally = b.session.rally
	var other: Vector3 = c.riders[0].p
	home = Vector2(a.riders[0].p.x,a.riders[0].p.z)
	confirm(a,"Challenge")
	expect(ra.marking,"set a starting line")
	a.riders[0].spawn(home+Vector2(0.,99.))
	a.press(-2,"gate")
	expect(ra.phase==spec.RallyOpen and ra.held(),"controller finish opens round")
	var mismatch: PackedByteArray = PackedByteArray([1,0])+a.session.frame(a.riders[0])
	mismatch[318 if a.riders[0].kind == 0 else 462] ^= 1
	b.session._frame(b,mismatch)
	send(a,b)
	expect(b.session.warned_version and rb.owner == 0, "incompatible rider cannot start a challenge")
	# Fixed-sky riders also need the correct surf phase on late join.
	c.weather=0
	c.sand.clock=704.
	send(a,c)
	for g in [b,c]:
		for tick in 4:
			g.sand.collect()
			a.sand.collect()
		a.session._frame(a,PackedByteArray([g.session.room.you,0])+g.session.frame(g.riders[0]))
		g.session._frame(g,PackedByteArray([1,0])+a.session.frame(a.riders[0]))
	var coast=preload("res://tests/IslandFixture.cs").new()
	for i in 24:
		var p: Vector2=coast.Strand(40.*i,-6.)
		expect(absf(coast.Depth(c.sand,p)-coast.Depth(a.sand,p))<.001,"late shore phase under fixed lighting")
	expect(c.sand.clock==704.,"sky sync preserves sediment clock")
	c.weather=5
	expect(absf(b.sand.sky_offset-62.)<.1,"late join synchronizes sky")
	send(a,b)
	confirm(b,"Join challenge")
	send(b,a)
	expect(ra.roster.size()==2 and rb.held(),"two ready")
	confirm(a,"Start challenge")
	send(a,b)
	send(a,c)
	expect(rb.phase==spec.RallyCount and not c.session.rally.playing and c.riders[0].p==other,"spectator undisturbed")
	for tick in 490:
		ra.step(a,DT)
		rb.step(b,DT)
		if tick%40==0:
			send(a,b)
			send(b,a)
	expect(ra.phase==spec.RallyLive and rb.phase==spec.RallyLive and not rb.held(),"synchronized start")
	b.riders[0].p.z = home.y+104.
	rb.step(b,DT)
	send(b,a)
	a.riders[0].p.z = home.y+104.
	ra.step(a,.22)
	send(a,b)
	expect(ra.phase==spec.RallyResults and rb.phase==spec.RallyResults and ra.standings()[0]==2,"first gate crossing wins")
	ra.step(a,DT)
	ra.step(a,DT)
	expect(a.pit.book[0].rounds==1,"log once")
	confirm(a,"Rematch")
	send(a,b)
	expect(rb.phase==spec.RallyOpen and not rb.playing,"rematch is opt-in")
	confirm(b,"Join challenge")
	b.session.discontinuity(b)
	expect(not rb.playing,"teleport withdraws")
	var bad: PackedByteArray = ra.packet(a)
	bad.encode_float(25,NAN)
	rb.clear()
	rb.receive(b,1,bad)
	expect(not rb.owner,"reject nonfinite course")
	send(a,b)
	b.session.room.seats.erase(1)
	rb.step(b,DT)
	expect(not rb.owner and b.session.playing,"organizer disconnect resumes free ride")
	ra.clear()
	ra.kind = spec.RallyJump
	confirm(a,"Challenge")
	ra.phase = spec.RallyLive
	a.riders[0].grounded = false
	ra.step(a,.4)
	a.riders[0].p.z += 23.
	a.riders[0].grounded = true
	ra.step(a,DT)
	expect(is_equal_approx(ra.score,23.),"clean landing")
	ra.clear()
	ra.kind = spec.RallyCrown
	confirm(a,"Challenge")
	ra.phase = spec.RallyLive
	ra.step(a,.25)
	expect(ra.score==.25,"king scores inside ring")
	ra.clear()
	ra.kind = spec.RallyDrag
	confirm(a,"Challenge")
	a.riders[0].spawn(home+Vector2(0.,201.))
	confirm(a,"Set finish")
	ra.phase = spec.RallyLive
	a.riders[0].p.z = home.y+209.
	a.riders[0].v.z = 24.
	ra.step(a,.24)
	expect(ra.score>0. and roundi(ra.run.TrapMph)==54,"speed trap uses actual finish velocity")
	ra.clear()
	ra.kind = spec.RallyRescue
	confirm(a,"Challenge")
	a.riders[0].spawn(home+Vector2(0.,300.))
	confirm(a,"Set finish")
	confirm(a,"Start challenge")
	expect(ra.phase==spec.RallyOpen,"rescue needs partner")
	ra.clear()
	camp(a,c)
	for g in [a,b,c]:
		g.garage()
		g.free()


func camp(a,c):
	var saved = a.session.camp
	# A pit six metres in front of the returning guest.
	var point := Vector2i((Vector2(c.riders[0].p.x,c.riders[0].p.z+6.)/.0390625).floor())
	for x in range(point.x-10,point.x+20):
		for y in range(point.y-10,point.y+20):
			a.sand.add(Vector2i(x,y),-.43)
	expect(saved.save(a),"private checkpoint")
	expect(not c.session.camp.save(c),"guest cannot replace host checkpoint")
	var world: PackedByteArray = RoomCampApi.read_world(a)
	expect(world==a.session.room.world,"checkpoint stores world ID")
	saved.profile = RoomCampApi.location(a)
	saved.reopen = true
	var fresh = RoomSandApi.new()
	expect(saved.restore(fresh) and absf(fresh.pixel(point.x,point.y)+.43)<.001,"restore full host surface")
	var peer = RoomRiderApi.new()
	peer.model = c.riders[0]
	a.session.peers.clear()
	a.session.peers[3] = peer
	a.session.rally.extra.alternate = false
	send(a,c)
	expect(absf(c.sand.pixel(point.x,point.y)+.43)<.025,"returning guest receives nearby patch")
	c.sand.add(point,-.13)
	var h: float = c.sand.pixel(point.x,point.y)
	saved.delivered.clear()
	send(a,c)
	expect(c.sand.pixel(point.x,point.y)==h,"never overwrite current tracks")
	var metadata := ConfigFile.new()
	expect(metadata.load(saved.profile)==OK,"camp metadata readable")
	for retired in [8,255]:
		metadata.set_value("camp","departure",retired)
		metadata.save(saved.profile)
		expect(RoomCampApi.read_world(a)==world,"a retired start leaves the camp readable")
	var store = TrailStoreApi.Create(saved.profile)
	DirAccess.remove_absolute(store.path_for(0))
	DirAccess.remove_absolute(store.directory)
	DirAccess.remove_absolute(saved.profile)


func run():
	var children := root.get_child_count()
	banks()
	weather()
	garage()
	group()
	await preload("res://tests/fixtures/scene_cleanup.gd").drain(self)
	expect(root.get_child_count() == children, "all game scenes left the tree")
	print("Living Sands: %d checks, %d failures"%[checks,failures])
	quit(1 if failures else 0)
