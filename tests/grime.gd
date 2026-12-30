extends SceneTree
# What a ride leaves on the machine: mud builds up in mud, dries and flakes off
# on sand, and a crossing washes it away below the waterline. None of it may
# reach the handling.
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")
const Rig = preload("res://src/rendering/vehicles/VehicleRig.cs")
const History = preload("res://src/camera/ReplayHistory.cs")
const Bed = preload("res://tests/fixtures/FordPatch.cs")
const DT := 1./120.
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


func patch(depth: float):
	var bed := Bed.new()
	bed.Depth = depth
	bed.reseed(0)
	return bed


# Drive on a level bed and start over before the wash ends.
func ride(m, depth: float, seconds: float, gas := .6):
	m.sand = patch(depth)
	for i in int(seconds/DT):
		if i==0 or m.p.x-START.x>180.:
			m.spawn(START,PI/2.)
			m.v = Vector3(8.,0.,0.)
			for w in m.wheels: w.speed = 8./w.radius
		m.step(DT,gas,0.,0.,0.,0.,false)
		m.sand.settle(DT)


func states(kind: int):
	var label: String = NAMES[kind]
	var m = MachineApi.Create(patch(1.),kind)
	var body = m.physics
	ride(m,-1.5,12.)
	expect(body.Mud==0. and body.Soak==0. and body.Rinse==0. and body.Dust>0.,label+" only gathers dust on dry sand")
	ride(m,-.05,12.)
	var fresh: float = body.Mud
	expect(fresh>.4 and body.Damp>.8,label+" is caked in fresh mud")
	ride(m,-1.5,45.,.35)
	expect(body.Damp>.2 and body.Damp<.8,label+" is still drying after 45 seconds")
	for i in 12000: body.Grime(DT)
	expect(body.Damp==0. and body.Mud<.95*fresh and body.Mud>.3*fresh,label+" keeps dry mud that slowly flakes off")
	var dried: float = body.Mud
	ride(m,.4,3.,1.)
	var line: float = body.Tide
	expect(body.Rinse>.9 and line>.2 and line<1.2 and body.Soak>.2,label+" is washed up to the waterline")
	expect(body.Mud>.6*dried,label+" keeps the mud above it")
	ride(m,-1.5,36.,.35)
	expect(body.Soak<.03 and body.Rinse>.3,label+" is dry again after half a minute and still clean")
	print("  %s mud %.2f, dried %.2f, waterline %.2f m, dust %.2f"%[label,fresh,dried,line,body.Dust])


func handling(kind: int):
	var beds := [patch(-.05),patch(-.05)]
	var pair := [MachineApi.Create(beds[0],kind),MachineApi.Create(beds[1],kind)]
	var body = pair[1].physics
	for m in pair: m.spawn(START,PI/2.)
	for k in ["Mud","Damp","Rinse","Tide","Soak"]: body.set(k,.9)
	for i in 600:
		for j in 2:
			pair[j].step(DT,.8,0.,sin(i*.02),0.,0.,i%200>170)
			beds[j].settle(DT)
	expect(pair[0].p==pair[1].p and pair[0].basis==pair[1].basis and pair[0].v==pair[1].v
		and pair[0].spin==pair[1].spin,NAMES[kind]+" rides the same clean and dirty")
	expect(body.Mud!=pair[0].physics.Mud,NAMES[kind]+" kept its own dirt")


# A pose from the network carries no mud. The local ground supplies it.
func remote():
	var bed = patch(-.05)
	var m = MachineApi.Create(bed,0)
	m.spawn(START,PI/2.)
	m.parked = false
	for w in m.wheels:
		w.contact = true
		w.speed = 10./w.radius
	for i in 600: m.physics.Weather(bed.soil,1./60.)
	expect(m.physics.Mud>.4 and m.physics.Damp>.8,"a remote rider gathers mud from the local ground")
	bed = patch(.5)
	m.p.y = 9.-.5+m.com
	for i in 120: m.physics.Weather(bed.soil,1./60.)
	expect(m.physics.Rinse>.9 and absf(m.physics.Tide-.5)<.05,"a remote rider is washed by the local water")


func looks():
	var sand = patch(-1.5)
	var m = MachineApi.Create(sand,0)
	m.spawn(START)
	var rig := Rig.new()
	root.add_child(rig)
	rig.setup(m,false)
	var coat: ShaderMaterial = rig.finishes.values()[0]
	var boot: ShaderMaterial = rig.outfit.values()[0]
	expect(not coat.get_shader_parameter("grime") and coat.get_shader_parameter("mud_map")!=null,"a new machine is clean")
	var wheel: MeshInstance3D = rig.casings[1][0]
	expect(absf(wheel.get_instance_shader_parameter("hub").y-m.wheels[1].anchor.z)<.06,"wheels know their hub")
	var history := History.new()
	history.Record(0.,[rig],null,[],null)
	rig.soil(Vector4(.8,1.,0.,0.),0.)
	history.Record(1.,[rig],null,[],null)
	rig.soil(Vector4(.8,.5,1.,.6),.6)
	history.CaptureLive()
	history.Seek(1.)
	expect(coat.get_shader_parameter("grime")==Vector4(.8,1.,0.,0.),"replay shows the mud of that moment")
	history.Seek(0.)
	expect(boot.get_shader_parameter("grime")==Vector4.ZERO,"replay starts before the mud")
	history.RestoreLive()
	expect(coat.get_shader_parameter("grime").is_equal_approx(Vector4(.8,.5,1.,.6))
		and absf(boot.get_shader_parameter("tide")-.6)<.001,"closing the replay restores the live coat")
	history.Reset()
	rig.free()


func run():
	for kind in 6:
		states(kind)
		handling(kind)
		await process_frame
	remote()
	looks()
	print("Grime: %d checks, %d failures"%[checks,failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self,1 if failures else 0)
