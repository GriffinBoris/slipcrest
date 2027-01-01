extends SceneTree
# Drive the production solver on a deformable level survey. Match wheel speed
# and gear at entry so neither a launch nor a grade can mask load transfer.
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")
const Physics = preload("res://src/simulation/vehicles/VehicleDynamics.cs")
const Wheel = preload("res://src/simulation/vehicles/Tire.cs")
const Bed = preload("res://tests/fixtures/FordPatch.cs")
const DT := 1. / 120.
const START := Vector2.ZERO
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


func skim(model: int, immersion: float, inside: bool) -> Vector3:
	var s := Bed.new()
	s.Depth = .6
	s.reseed(0)
	var m = MachineApi.Create(s,model)
	m.spawn(START if inside else Vector2(600.,0.))
	m.basis = Basis.IDENTITY
	m.p.y = 9.+m.com+m.sag-immersion
	m.grounded = false
	m.parked = false
	for w in m.wheels: w.compression = -w.sag
	m.v = Vector3(2.,-.25,12.)
	m.step(DT,0.,0.,0.,0.,0.,false)
	expect(m.physics.Contacts==0 and m.physics.RutDepth==0.,"an airborne tire cannot cut the bed")
	return m.v


func water_forces():
	for bike in [false,true]:
		var full := Bed.Immersion(-.4,1.,0.,bike)
		var half := Bed.Immersion(0.,1.,0.,bike)
		var lean := Bed.Immersion(-.4,1.,.85,bike)
		var shallow := Bed.Immersion(0.,.04,0.,bike)
		expect(full.y>0. and is_equal_approx(full.z,9810.*full.y),"buoyancy follows displaced volume")
		expect(is_equal_approx(full.y,half.y*2.),"symmetric half immersion")
		expect(lean.x<full.x and is_equal_approx(lean.y,full.y),"lean preserves enclosed volume")
		expect(shallow.y>0. and shallow.y<half.y,"bed clips submerged volume")
	for v in [Vector3(3.,-.4,17.),Vector3(-6.,3.,-11.),Vector3(.2,0.,0.),Vector3(0.,-8.,0.)]:
		var clear := Bed.Pressure(v,.4,.10)
		var trail := Bed.Pressure(v,0.,.10)
		var filled := Bed.Pressure(v,0.,3.)
		expect(clear.dot(v)<0. and trail.dot(v)<0.,"pressure dissipates energy")
		expect(trail.length()<filled.length() and filled.length()<=clear.length(),"trailing tire sees refilling water")
	for model in 6:
		var outside := skim(model,.13,false)
		var above := skim(model,-.02,true)
		var edge := skim(model,.03,true)
		var deep := skim(model,.13,true)
		expect(outside.is_equal_approx(above),"no drag above water, rig %d"%model)
		expect(deep.z<edge.z and edge.z<above.z and deep.x<edge.x,"skim slows both axes, rig %d"%model)
		expect(deep.y>edge.y and edge.y>above.y,"fluid supports falling tire, rig %d"%model)


func ride(model: int, tread: int, depth: float, speed: float, test: int) -> float:
	var s := Bed.new()
	s.Depth = depth
	s.reseed(0)
	var m = MachineApi.Create(s,model,[tread])
	m.spawn(START)
	# A fast entry arrives at the surface, as it would off a beach.
	if speed>14. and depth>.3: m.p.y = 9.+m.com-.1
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
	var carried := 0.
	for i in ticks:
		var gas := .60 if test in [SLALOM,RELEASE] else 0.
		var brake := 1. if test==STOP else .7 if test==RELEASE and i<105 else 0.
		var turn := .57*sin(i*DT*PI*1.4) if test==SLALOM and i<171 else .38 if test==RELEASE and i<105 else 0.
		m.step(DT,gas,brake,turn,0.,0.,false)
		s.settle(DT)
		valid = m.p.is_finite() and m.v.is_finite() and m.spin.is_finite() and m.basis.is_finite()
		pitch = maxf(pitch,absf(m.basis.z.y))
		yaw = maxf(yaw,absf(m.spin.y))
		cut = maxf(cut,m.physics.RutDepth)
		carried = maxf(carried,m.physics.Buoyed)
		if not valid or m.disabled>0. or (test==STOP and m.v.length()<3.):
			break

	var name := "rig %d tread %d water %.2f m entry %.0f m/s drive %d" % [model,tread,depth,speed,test]
	# A machine that the water carries leaves no ruts below it.
	expect(valid and m.crash_count==0 and (cut>.01 or carried>.8 and speed>12.),"upright with ruts "+name)
	if test==STOP:
		worst_pitch = maxf(worst_pitch,pitch)
		var distance:float = m.p.z-START.y
		var decel := (speed*speed - 9.) / (2.*maxf(.01,distance))
		expect(m.v.length()<3. and decel>3. and decel<15.,"slows against the measured ground "+name)
		# Locked wheels hand their spin to a machine that skips off the water.
		expect(pitch<.64,"neutral rider avoids pitching over "+name)
		return distance
	if test==COAST:
		expect(m.v.length()>0. and m.v.length()<speed,"water cannot accelerate a coasting chassis "+name)
	else:
		worst_yaw = maxf(worst_yaw,absf(m.spin.y))
		expect(yaw>(.24 if depth<=0. else .15) and absf(m.spin.y)<.36,"steering takes hold and settles, %.2f to %.2f rad/s, %s"%[yaw,absf(m.spin.y),name])
	return m.v.length()


func run():
	var stress := "--stress" in OS.get_cmdline_user_args()
	water_forces()
	for model in 6:
		var speeds := []
		var distances := []
		for depth in [-1.,0.,.06,.19,.38,.57] if stress else [-1.,.19]:
			await process_frame
			speeds.append(ride(model,0,depth,17.,COAST))
			if stress:
				for speed in [8.,28.]:
					ride(model,0,depth,speed,COAST)
			ride(model,0,depth,6.,SLALOM)
			for tread in [0,1,2] if stress else [0]:
				var stop := ride(model,tread,depth,17.,STOP)
				if tread==0:
					distances.append(stop)
				if stress or depth>0.:
					ride(model,tread,depth,17.,SLALOM)
					ride(model,tread,depth,17.,RELEASE)
		expect(speeds[0]>speeds[-1]+1.,"wet coast loses speed, rig %d"%model)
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
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)
