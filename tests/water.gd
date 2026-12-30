extends SceneTree
# Riding on water, in numbers: how fast each machine has to go to skim, how
# far it gets, how well it steers there, how it sinks and how it wades.
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")
const Bed = preload("res://tests/fixtures/FordPatch.cs")
const Coast = preload("res://tests/CoastalFixture.cs")
const Spray := preload("res://src/rendering/effects/WheelSpray.cs")
const DT := 1./120.
const LEVEL := 9.
const START := Vector2(320.,-1340.)
const NAMES := ["MX","ATV","rail","twin","UTV","truck"]
var checks := 0
var failures := 0

func _initialize():
	run.call_deferred()

func expect(ok: bool, label: String):
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ",label)

func launch(kind: int, depth: float, speed: float) -> Array:
	var bed := Bed.new()
	bed.Depth = depth
	bed.reseed(0)
	var m = MachineApi.Create(bed,kind)
	m.spawn(START,PI/2.)
	if depth>1.5:
		# Afloat, with the wheels hanging.
		m.p.y = LEVEL+m.com+m.sag-.03
		for w in m.wheels: w.compression = -w.sag
	m.v = Vector3(speed,0.,0.)
	m.gear = 5 if speed>22. else 4 if speed>14. else 2 if speed>5. else 1
	for w in m.wheels: w.speed = speed/w.radius
	return [bed,m]

func step(ride: Array, gas: float, turn := 0.):
	ride[1].step(DT,gas,0.,turn,0.,0.,false)
	ride[0].settle(DT)

# Coast over deep water. The machine rides level with its frame clear until
# it drops off the plane, and only then settles.
func plane(kind: int):
	var ride := launch(kind,3.,25.)
	var m = ride[1]
	var high := 0.
	var planing := 0.
	var sunk := 0.
	var fall := 0.
	var tilt := 0.
	for i in 1500:
		step(ride,0.)
		var height: float = m.p.y-LEVEL
		if i==120: high = height
		if i>120 and planing==0. and height<high-.1: planing = m.v.x
		if height>0.: tilt = maxf(tilt,absf(m.basis.z.y))
		fall = maxf(fall,-m.v.y) if i>60 else 0.
		if height<0.:
			sunk = i*DT
			break
	print("  %s planes above %.1f m/s, coasts %.0f m and sinks after %.1f s at %.1f m/s"%[NAMES[kind],planing,m.p.x-START.x,sunk,m.v.length()])
	var slow: Array = [8.5,8.5,8.5,8.5,9.5,11.5]
	var fast: Array = [12.,12.,12.5,12.,14.,17.]
	expect(planing>slow[kind] and planing<fast[kind],NAMES[kind]+" planing speed")
	expect(sunk>3. and m.v.length()<7.5,NAMES[kind]+" sinks only once it is slow")
	expect(fall<3.2 and tilt<.45 and m.crash_count==0,NAMES[kind]+" settles without diving")
	return planing

func skim(kind: int):
	var ride := launch(kind,3.,25.)
	var m = ride[1]
	var kept := 0.
	var air := 0
	for i in 1200:
		step(ride,1.)
		if not m.grounded: air += 1
		if m.p.x-START.x>100.:
			kept = m.v.length()
			break
	print("  %s keeps %.1f of 25 m/s over 100 m of deep water"%[NAMES[kind],kept])
	expect(kept>17. and kept<24.,NAMES[kind]+" keeps its speed but slows")
	expect(air<20,NAMES[kind]+" rides on the water, not through the air")
	expect(m.rut_depth==0.,NAMES[kind]+" never touched the bed")

# Bars, lean and a spinning wheel steer a little. Ground steers far more.
func steer(kind: int):
	var turned := []
	for depth in [3.,-1.]:
		var ride := launch(kind,depth,20.)
		var m = ride[1]
		for i in 60: step(ride,.8)
		var before := atan2(-m.v.z,m.v.x)
		for i in 180: step(ride,.8,.7)
		turned.append(absf(rad_to_deg(angle_difference(before,atan2(-m.v.z,m.v.x)))))
		expect(m.crash_count==0,NAMES[kind]+" stays up in a turn")
		if depth>0.:
			for i in 120: step(ride,.8)
			expect(absf(m.spin.y)<.2,NAMES[kind]+" runs straight again")
	print("  %s turns %.0f degrees in 1.5 s on water, %.0f on the ground"%[NAMES[kind],turned[0],turned[1]])
	expect(turned[0]>10. and turned[0]<.8*turned[1],NAMES[kind]+" steers a little on the water")

func wade(kind: int):
	var speeds := []
	for depth in [.25,.45]:
		var ride := launch(kind,depth,0.)
		for i in 480: step(ride,1.)
		speeds.append(ride[1].v.length())
	var ride := launch(kind,.45,5.)
	var m = ride[1]
	for i in 180: step(ride,.8,.7)
	var turned := absf(angle_difference(0.,atan2(-m.basis.z.z,m.basis.z.x)))
	print("  %s wades at %.1f and %.1f m/s in 25 and 45 cm, turns %.2f rad in 1.5 s"%[NAMES[kind],speeds[0],speeds[1],turned])
	expect(speeds[0]>4.5 and speeds[1]>3.,NAMES[kind]+" drives through deep water")
	expect(turned>.6,NAMES[kind]+" steers while wading")
	# A fast entry slows by the drag of what is wet, not all at once.
	ride = launch(kind,.45,15.)
	m = ride[1]
	for i in 60: step(ride,.6)
	expect(m.v.length()>8. and m.crash_count==0,NAMES[kind]+" is not stopped by depth")
	# Front brake on while the machine still half floats.
	ride = launch(kind,.38,12.)
	m = ride[1]
	var dive := 0.
	for i in 240:
		ride[1].step(DT,0.,1.,0.,0.,0.,false)
		ride[0].settle(DT)
		dive = maxf(dive,-m.basis.z.y)
	expect(dive<.25 and m.crash_count==0,NAMES[kind]+" brakes in water without a nose dive, %.2f"%dive)

# The highest throw of the sheets behind a machine, in metres per second.
func tail(kind: int, depth: float, speed: float, gas: float) -> float:
	var ride := launch(kind,depth,speed)
	var m = ride[1]
	var spray := Spray.new()
	root.add_child(spray)
	var high := 0.
	for i in 120:
		step(ride,gas)
		if i%4!=3: continue
		spray.Sync(m.physics,m.sand.soil,m.sand.revision,DT*4.,true)
		for puff in spray.DustCapacity:
			if spray.IsJet(puff) and spray.JetAge(puff)<4.*DT: high = maxf(high,spray.JetVelocity(puff).y)
	spray.free()
	return high

func rooster(kind: int):
	var fast := tail(kind,3.,22.,1.)
	var slow := tail(kind,.25,3.,.2)
	print("  %s throws its water up at %.1f m/s when it skims, %.1f at a walk"%[NAMES[kind],fast,slow])
	expect(fast>6. and slow<.6*fast,NAMES[kind]+" trails a tall sheet at speed only")

func sea(kind: int):
	var out = Coast.new().PutToSea(kind,-300.,27.,1.,0.,14.,false)
	print("  %s rides %.0f m out over the swell in %.1f s, then %s"%[NAMES[kind],out.distance,out.time,"sinks" if out.lost else "is still afloat"])
	expect(out.distance>90. and out.falls==0,NAMES[kind]+" skims out to sea")
	expect(not out.lost or out.speed<9.,NAMES[kind]+" returns to shore only after sinking")
	var idle = Coast.new().PutToSea(kind,-300.,16.,0.,0.,12.,false)
	expect(idle.lost and idle.speed<7. and idle.distance<70.,NAMES[kind]+" sinks when it runs out of speed")

func run():
	for kind in 6:
		plane(kind)
		skim(kind)
		steer(kind)
		wade(kind)
		rooster(kind)
		await process_frame
	for kind in 6: sea(kind)
	print("Water: %d checks, %d failures"%[checks,failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self,1 if failures else 0)
