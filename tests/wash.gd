extends SceneTree
static var SandApi = load("res://src/simulation/terrain/Sand.cs")
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")
const Spec = preload("res://tests/RideFixtures.cs")
const DT := 1. / 120.
var checks := 0
var failures := 0

func expect(ok:bool, message:String):
	checks+=1
	if not ok:
		failures+=1
		printerr("FAIL ",message)

func _initialize():
	run.call_deferred()

func run():
	var spec := Spec.new()
	var start:Vector2 = spec.PlaceAt(14)
	var s = SandApi.new()
	for z in [0.,78.,150.]:
		expect(s.base(start.x,start.y+z)>9.73,"dry entry, gravel bar and exit")
	for z in [46.,106.]:
		expect(s.base(start.x,start.y+z)<8.8,"both submerged channels")
	for i in 64:
		var rim := Vector2.from_angle(i*TAU/64.)*148.
		expect(s.base(start.x+rim.x,start.y+78.+rim.y/1.45)>10.,"dry water boundary")
	var stress := "--stress" in OS.get_cmdline_user_args()
	for model in 6:
		if stress:
			for throttle in [.75,.9,1.]:
				crossing(start,model,throttle)
		else:
			crossing(start,model,.9)
	drift()
	print("Heron Wash: %d checks, %d failures" % [checks, failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)

func crossing(start:Vector2, model:int, throttle:float):
	var s = SandApi.new()
	var m = MachineApi.Create(s,model)
	m.spawn(start)
	var wet_ticks := 0
	var dry_exit := false
	var rut := 0.
	var valid := true
	for tick in 2400:
		m.step(DT,throttle,0.,0.,0.,0.,false)
		s.settle(DT)
		valid = valid and m.p.is_finite() and m.v.is_finite()
		var wet := false
		for w in m.wheels:
			if w.contact and w.hit.y+w.sink<8.95 and w.moisture>.96:
				wet = true
				rut = maxf(rut,-s.offset(w.hit.x,w.hit.z))
			if w.contact and m.p.z>start.y+145. and w.moisture<.96:
				dry_exit=true
		wet_ticks += int(wet)
		if dry_exit or m.disabled>0. or not valid:
			break
	print("  model %d gas %.2f reached %.1f m, %d submerged ticks, %.3f m cut" % [model,throttle,m.p.z-start.y,wet_ticks,rut])
	expect(valid and wet_ticks>40,"sustained wet contact with finite pose %d"%model)
	expect(rut>.01,"deforming submerged bed %d"%model)
	expect(dry_exit and m.crash_count==0,"drive out under power %d"%model)

func drift():
	var spec := Spec.new()
	var s = SandApi.new()
	var rail = MachineApi.Create(s,2,[1,4,4,0,0])
	rail.spawn(spec.WashCenter+Vector2(0.,-56.))
	rail.v.z = 33.
	rail.gear = 4
	for wheel in rail.wheels:
		wheel.speed = 33./wheel.radius
	var angle := 0.
	var slip := 0.
	for tick in 240:
		rail.step(DT,1.,0.,.88 if tick>=48 else 0.,0.,0.,tick>=48)
		s.settle(DT)
		for wheel in rail.wheels:
			if wheel.contact and wheel.hit.y < 9.05 and wheel.moisture>.96 and rail.v.length()>8.:
				# It skims the ford and touches down at the soaked edge. The drift
				# gauge reads nothing until the rear is down, so read the tail itself.
				angle = maxf(angle,absf(rail.slip_angle))
				slip = maxf(slip,absf(wheel.lateral_slip))
	print("  rail wet slide %.1f degrees, %.1f m/s lateral slip" % [rad_to_deg(angle),slip])
	expect(rail.p.is_finite() and rail.crash_count==0, "controlled wet entry under power")
	expect(angle>.18 and slip>2., "wet handbrake turn breaks traction")
