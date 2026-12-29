extends SceneTree
# Drive the production solver on a deformable level survey. Match wheel speed
# and gear at entry so neither a launch nor a grade can mask load transfer.
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")
const Physics = preload("res://src/simulation/vehicles/VehicleDynamics.cs")
const Wheel = preload("res://src/simulation/vehicles/Tire.cs")
const Bed = preload("res://tests/fixtures/FordPatch.cs")
const DT := 1. / 120.
const START := Vector2(12868.,196.)
enum { COAST, STOP, SLALOM, RELEASE }
var drives := 0
var checks := 0
var failures := 0
var worst_pitch := 0.
var worst_yaw := 0.


func _initialize():
	run.call_deferred()


func expect(ok: bool, label: String):
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ",label)


func ride(model: int, tread: int, depth: float, speed: float, test: int) -> float:
	var s := Bed.new()
	s.Depth = depth
	s.reseed(0)
	var m = MachineApi.Create(s,model,[tread])
	m.spawn(START)
	m.v.z = speed
	m.gear = 4 if speed>16. else 2
	for w in m.wheels:
		w.speed = speed/w.radius

	drives += 1
	var ticks := 840 if test==STOP else 240 if test==COAST else 320
	var pitch := 0.
	var yaw := 0.
	var valid := true
	var cut := 0.
	for i in ticks:
		var gas := .60 if test in [SLALOM,RELEASE] else 0.
		var brake := 1. if test==STOP else .7 if test==RELEASE and i<105 else 0.
		var turn := .57*sin(i*DT*PI*1.4) if test==SLALOM and i<171 else .38 if test==RELEASE and i<105 else 0.
		m.step(DT,gas,brake,turn,0.,0.,false)
		s.settle(DT)
		valid = m.p.is_finite() and m.v.is_finite() and m.spin.is_finite() and m.basis.is_finite()
		pitch = maxf(pitch,absf(m.basis.z.y))
		yaw = maxf(yaw,absf(m.spin.y))
		cut = maxf(cut,m.rut_depth)
		if not valid or m.disabled>0. or (test==STOP and m.v.length()<3.):
			break

	var name := "rig %d tread %d water %.2f m entry %.0f m/s drive %d" % [model,tread,depth,speed,test]
	expect(valid and m.crash_count==0 and cut>.01,"upright with ruts "+name)
	if test==STOP:
		worst_pitch = maxf(worst_pitch,pitch)
		var distance:float = m.p.z-START.y
		var decel := (speed*speed - 9.) / (2.*maxf(.01,distance))
		expect(m.v.length()<3. and decel>3. and decel<15.,"slows against the measured ground "+name)
		expect(pitch<.38,"neutral rider avoids pitching over "+name)
		return distance
	if test==COAST:
		expect(m.v.length()>0. and m.v.length()<speed,"water cannot accelerate a coasting chassis "+name)
	else:
		worst_yaw = maxf(worst_yaw,absf(m.spin.y))
		expect(yaw>.24 and absf(m.spin.y)<.36,"steering takes hold and settles "+name)
	return m.v.length()


func run():
	var stress := "--stress" in OS.get_cmdline_user_args()
	for model in 6:
		var speeds := []
		var distances := []
		for depth in [-1.,0.,.06,.19,.38,.57] if stress else [-1.,.19]:
			await process_frame
			speeds.append(ride(model,0,depth,17.,COAST))
			if stress:
				for speed in [8.,28.]:
					ride(model,0,depth,speed,COAST)
			for tread in [0,1,2] if stress else [0]:
				var stop := ride(model,tread,depth,17.,STOP)
				if tread==0:
					distances.append(stop)
				if stress or depth>0.:
					ride(model,tread,depth,17.,SLALOM)
					ride(model,tread,depth,17.,RELEASE)
		expect(speeds[0]>speeds[-1]+2.,"wet coast loses speed, rig %d"%model)
		print("  rig ",model," coast speeds ",speeds," braking distances ",distances)
		if model in [0,1,3]:
			for speed in [12.,17.,23.,32.] if stress else [17.,32.]:
				await process_frame
				for depth in [-1.,0.,.03,.06,.10,.19,.27,.38,.57] if stress else [.38]:
					for tread in [0,1,2] if stress else [1]:
						ride(model,tread,depth,speed,STOP)
	print("  %d drives, peak brake pitch %.2f degrees, peak exit yaw rate %.3f rad/s" %
		[drives,rad_to_deg(asin(minf(1.,worst_pitch))),worst_yaw])
	print("Ford dynamics: %d checks, %d failures" % [checks,failures])
	quit(1 if failures else 0)
