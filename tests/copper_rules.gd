extends SceneTree

static var spec = preload("res://tests/RideFixtures.cs").new()
static var CopperRunApi = load("res://src/delivery/CopperRun.cs")
static var FieldGamesApi = load("res://src/delivery/FieldGames.cs")
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")
static var RaceRunApi = load("res://src/gameplay/RaceRun.cs")
const Play=preload("res://src/delivery/FieldGames.cs")
const Sand=preload("res://src/simulation/terrain/Sand.cs")
const Events=preload("res://src/gameplay/RideEvents.cs")
const Machine=preload("res://src/simulation/vehicles/Machine.cs")
const DT=1./120.
var checks:=0
var failures:=0
func test(ok:bool,why:String):
	checks+=1
	if not ok:
		failures+=1
		printerr("FAIL ",why)
func _initialize():
	field_tuning()
	var r=CopperRunApi.create()
	var s=Sand.new()
	s.haul=r
	test(r.main_length>2100. and r.main_length<2400.,"route length")
	for i in 4:
		var line=r.legs[i]
		var bad:=0
		var worst:=0.
		for n in int(line.get_baked_length()):
			var p:Vector2=line.sample_baked(n)
			var b:Vector2=line.sample_baked(n+1)
			if r.track(p.x,p.y)<.935:bad+=1
			worst=maxf(worst,absf(s.base(p.x,p.y)-s.base(b.x,b.y)))
		test(not bad,"map agrees with road "+str(i))
		print("leg ",i," maximum grade ",snapped(worst,.01))
	test(r.track(0.,0.)<.85,"free desert")
	var on=s.sheet(15.94,42.)
	s.haul=null
	test(on.y<s.sheet(15.94,42.).y,"firmer lane")
	s.haul=r
	r.work(spec.CopperRunStops[1],0.,true,.84)
	r.work(spec.CopperRunStops[1],3.,true,.1)
	test(r.progress==0. and r.stage==0,"must stop")
	r.work(spec.CopperRunStops[1],0.,false,2.)
	test(r.stage==0,"no air repair")
	r.work(spec.CopperRunStops[2],0.,true,1.3)
	test(r.stage==0,"enforce order")
	for i in 3:
		r.clock+=2.
		r.work(spec.CopperRunStops[spec.CopperRunPlan[i]],0.,true,1.28)
		test(r.stage==i+1,"delivery "+str(i))
	var saved=r.best
	test(is_finite(saved) and r.laps==1,"save fastest ride")
	r.reset()
	r.clean=false
	for q in spec.CopperRunPlan:r.work(spec.CopperRunStops[q],0.,true,1.21)
	test(r.laps==2 and r.best==saved,"travel excluded")
	r.reset()
	var p=r.truck_pos
	var f=r.truck_dir
	r.Traffic(.1,p+f*14.,Vector2.ZERO, null)
	test(r.waiting and r.truck_speed<8.,"truck yields to parked rider")
	r.Traffic(.1,p+f*25.,-f*6., null)
	test(r.waiting,"oncoming")
	r.Traffic(.1,p+f.orthogonal()*12.,Vector2.ZERO, null)
	test(not r.waiting,"passes well clear")
	var games:=Play.new()
	games.route=r
	games.reset_tag()
	games.tag_step(DT,r.truck_pos,Vector2.ZERO,4.)
	test(games.stats.Tags==0,"jumped over truck")
	games.tag_step(DT,r.truck_pos,Vector2.ZERO,1.)
	test(games.stats.Tags==1 and not games.stats.Chasing,"pass tag")
	for i in 270:games.tag_step(DT,r.truck_pos,Vector2.ZERO,1.)
	test(games.stats.Tags==1,"tag shield")
	for i in 70:games.tag_step(DT,r.truck_pos,Vector2.ZERO,1.)
	test(games.stats.Tags==2 and games.stats.Chasing,"tag back")
	games.reset_tag()
	var limit:=0.
	for i in 7210:
		games.tag_step(DT,spec.FieldGamesOrigin,Vector2.ZERO,1.)
		limit=maxf(limit,r.truck_pos.distance_to(spec.FieldGamesOrigin))
	test(limit<=spec.FieldGamesRadius,"bounded opponent")
	test(games.stats.Remaining==0. and not games.stats.Result.is_empty(),"finish game")
	var total: int = games.stats.Tags
	games.tag_step(.1,r.truck_pos,Vector2.ZERO,0.)
	test(total==games.stats.Tags,"no tags after time")
	var ev=Events.new()
	var rider=MachineApi.Create(s,0,[])
	rider.spawn(spec.CopperRunStops[3])
	var run=RaceRunApi.new()
	rider.flying=true
	rider.grounded=false
	rider.spin=Vector3(-TAU,0.,0.)
	for i in 120:ev.style(run,rider,DT)
	rider.flying=false
	rider.touchdown=.5
	rider.grounded=true
	ev.style(run,rider,DT)
	test(run.score==0. and run.pending>=900.,"pending")
	for i in 39:ev.style(run,rider,DT)
	test(run.score>=900. and run.tricks.begins_with("BACKFLIP"),"landed backflip")
	run.pending=1000.
	rider.disabled=1.
	ev.style(run,rider,DT)
	test(run.pending==0.,"crash clears score at risk")
	ev.free()
	var best:=0
	for gas in [.6,.8,1.]:
		s.reseed(0)
		r.reset()
		r.sprint=true
		rider=MachineApi.Create(s,0,[])
		FieldGamesApi.tune(rider,spec.FieldGamesDefault)
		rider.spawn(spec.CopperRunStops[3])
		for n in 2400:
			rider.step(DT,gas if rider.speed()<84. else 0.,0.,0.,0.,0.,false)
			s.settle(DT)
			s.wind_near([rider])
			r.work(Vector2(rider.p.x,rider.p.z),rider.v.length(),rider.grounded and rider.disabled<=0.,DT)
			if rider.p.z>770.:break
		print("Six Pack ",gas, " ",r.passed," gates ",r.air," air ",rider.crash_count," falls, end ",rider.p)
		best=maxi(best,r.passed)
	test(best==6,"can complete six linked jumps")
	print("Copper rules: ",checks," checks, ",failures," failures")
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)

func field_tuning():
	var ground := Sand.new()
	var stock = MachineApi.Create(ground, spec.MachineTruck, [1,1,0,1,0])
	var tuned = MachineApi.Create(ground, spec.MachineTruck, [1,1,0,1,0])
	FieldGamesApi.tune(tuned, [6,7,2,1,0,1,1,0,1,0])
	test(is_equal_approx(tuned.throttle_rate, stock.throttle_rate*1.5), "launch response reaches the solver")
	test(is_equal_approx(tuned.watts, stock.watts*1.5) and is_equal_approx(tuned.pull, stock.pull*1.5), "workshop power")
	test(is_equal_approx(tuned.mass, stock.mass*1.12) and tuned.inertia.is_equal_approx(stock.inertia*1.12), "Expedition load")
	test(is_equal_approx(tuned.stiffness, stock.stiffness*1.12) and is_equal_approx(tuned.damping, stock.damping*sqrt(1.12)), "Expedition suspension")
	test(is_equal_approx(tuned.com, stock.com+.038) and is_equal_approx(tuned.air_drag, stock.air_drag*1.1), "Expedition chassis")
	test(is_equal_approx(tuned.com+tuned.wheels[0].anchor.y, stock.com+stock.wheels[0].anchor.y), "raised center keeps tire contact")
	test(is_equal_approx(FieldGamesApi.redline(tuned)*1.12, FieldGamesApi.redline(stock)) and stock.mass==1950., "independent gearing and base chassis")
