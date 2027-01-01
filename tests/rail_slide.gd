extends SceneTree
const Tire = preload("res://src/simulation/vehicles/Tire.cs")

static var spec = preload("res://tests/RideFixtures.cs").new()
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")
# A loaded slide through the same corrugated, previously excavated bowl.
# Benchmark the actual 120 Hz loop. The timing report is informational.
const Machine = preload("res://src/simulation/vehicles/Machine.cs")
const Sand = preload("res://src/simulation/terrain/Sand.cs")
const Dunes = preload("res://tests/fixtures/DuneLane.cs")
const Rig = preload("res://src/rendering/vehicles/VehicleRig.cs")
const DT := 1./120.
var failures := 0
var checks := 0

func expect(ok: bool, title: String):
	checks += 1
	if not ok:
		printerr("FAIL ",title)
		failures += 1

func _initialize():
	run.call_deferred()

func volume(s: Sand) -> float:
	var amount = s.tossed
	for tile in s.tiles.values():
		for h in tile.get_data().to_float32_array():
			amount += h
	return amount * spec.SandPitch * spec.SandPitch


func full_lock():
	var s := Dunes.new()
	var rail = MachineApi.Create(s,spec.MachineRail,[1,4,4,0,0])
	rail.spawn(Vector2(-5.,-145.))
	rail.v.z = 44.
	rail.gear = 4
	for wheel in rail.wheels:
		wheel.speed = 44. / wheel.radius
	var path := PackedVector2Array()
	var yaw := 0.
	var samples: Array[int] = []
	for i in 720:
		var start := Time.get_ticks_usec()
		# On full gas the engine beats the lever, and the tail stays behind.
		rail.step(DT,.5 if i>=34 else 1.,0.,1. if i>=34 else 0.,0.,0.,i>=34)
		s.settle(DT)
		samples.append(Time.get_ticks_usec()-start)
		path.append(Vector2(rail.p.x,rail.p.z))
		if rail.speed() > 100.:
			yaw = maxf(yaw,rail.drift_angle())
		if i%2:
			s.dirty.clear()
	samples.sort()
	print("Full lock tick µs p50/p95/p99 ", samples[360],"/",samples[684],"/",samples[712],
		"  tiles ",s.tiles.size(),"  drift ",rad_to_deg(yaw))
	expect(rail.p.is_finite() and yaw > .26,"drift on the lever at highway speed")
	expect(s.tiles.size()>15 and absf(volume(s))<.0001,"physical tracks conserve mass")
	# A tile can receive airborne sand beyond the tires. A second copy of
	# the turn across a 120 m texture window must never enter the solver.
	var farthest := 0.
	for key: Vector2i in s.tiles:
		var point = (Vector2(key)+Vector2(.5,.5))*spec.SandSpan
		var nearest := INF
		for pos in path:
			nearest = minf(nearest,point.distance_squared_to(pos))
		farthest = maxf(farthest,sqrt(nearest))
	expect(farthest<30.,"full-lock tracks follow the driven route")
	var pending = s.pending_slopes
	for i in 480:
		s.settle(DT)
	expect(s.pending_slopes<pending and absf(volume(s))<.0001,"deferred sand settles without losing volume")


func run():
	full_lock()
	var s := Dunes.new()
	var rail = MachineApi.Create(s,spec.MachineRail,[1,3,3])
	var rig := Rig.new()
	root.add_child(rig)
	rig.setup(rail,false)
	for z in range(-99,355):
		for x in range(-145,231):
			var depth := .37+.048*sin(x*.16+.8*sin(.09*z))+.019*cos(.29*z)
			s.add(Vector2i(x,z),-depth,0.,false)
	var initial := volume(s)
	var steps: Array[int]=[]
	var settle: Array[int]=[]
	var total: Array[int]=[]
	var peak := 0
	var max_gap := 0.
	var raw := 0.
	var shown := 0.
	var yaw := 0.
	var moving := 0
	for lap in 2:
		rail.spawn(Vector2.ZERO)
		rail.v.z=15.
		rail.gear=2
		for w in rail.wheels:
			w.speed=15./w.radius
		rig.sync()
		for i in 250:
			var t := Time.get_ticks_usec()
			rail.step(DT,1.,0.,.92 if i>=16 else 0.,0.,0.,i>27 and i<136)
			var a := Time.get_ticks_usec()
			s.settle(DT)
			var b := Time.get_ticks_usec()
			steps.append(a-t)
			settle.append(b-a)
			total.append(b-t)
			peak = maxi(peak,s.pending_slopes)
			yaw = maxf(yaw,absf(rail.physics.SlipAngle))
			if i%2==0:
				rig.sync(2.*DT)
				for j in 4:
					var wheel: Tire = rail.wheels[j]
					var hub: Node3D = rig.tires[j][0]
					var lift: float = rig.to_local(hub.global_position).y-wheel.anchor.y
					max_gap = maxf(max_gap,absf(lift-wheel.compression))
					if wheel.contact and rail.speed()>5.:
						moving+=1
	steps.sort()
	settle.sort()
	total.sort()
	print("Rail slide tick µs p50/p95/p99 ",total[250],"/",total[475],"/",total[495],
		"  drive p95 ",steps[475],"  settle p95 ",settle[475],"  pending ",peak,
		"  slip ",rad_to_deg(yaw),"  max lag ",max_gap)
	expect(absf(initial-volume(s))<.00001,"the work budget conserves volume including airborne sand")
	expect(moving>120 and yaw>.3 and s.shifted>0.,"loaded powerslide displaces the deep bed")
	expect(max_gap<=.0251,"all four hubs follow the suspension within 25 mm")
	rail.parked=false
	for i in 42:
		for w in rail.wheels:
			w.compression=.012 if i%2 else -.012
		rig.sync(DT)
		if i>=20:
			raw += absf(rail.wheels[0].compression)
			shown += absf(rig.hub_travel[0])
	expect(shown<raw*.25,"small contact vibrations are attenuated")
	rail.p.x+=45.
	rail.wheels[0].compression=-rail.wheels[0].sag
	rig.sync(DT)
	expect(is_equal_approx(rig.hub_travel[0],-rail.wheels[0].sag),"no stale wheel pose after a reset")
	rail.wheels[0].compression=rail.wheels[0].travel
	rig.sync(DT)
	expect(rig.hub_travel[0]>=rail.wheels[0].travel-.0251,"hard landing follows the full stroke")
	s.reseed(0)
	for x in [0,128,-128]:
		var at: float = x*spec.SandPitch
		s.add(Vector2i(x,0),.20)
		expect(absf(s.tire_height(at,0.)-s.height(at,0.)+.15)<.0001,"isolated clod across a tile boundary")
		s.add(Vector2i(x,0),-.2)
	rig.free()
	print("Rail slide: %d checks, %d failures" % [checks,failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, int(failures>0))
