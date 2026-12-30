extends SceneTree
# Riding in mud, in numbers. The same machines on a clay bank just above the
# water, and on the firm dry ground further up.
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")
const Bed = preload("res://tests/fixtures/FordPatch.cs")
const DT := 1./120.
const MUD := .05
const DRY := 1.5
const NAMES := ["MX","ATV","rail","twin","UTV","truck"]
const START := Vector2(-120.,0.)
var checks := 0
var failures := 0

func _initialize():
	run.call_deferred()

func expect(ok: bool, label: String):
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ",label)

# Lift is the height of the bed over the water table.
func launch(kind: int, lift: float, speed: float) -> Array:
	var bed := Bed.new()
	bed.Depth = -lift
	if lift>1.: bed.Roughness = .3
	bed.reseed(0)
	var m = MachineApi.Create(bed,kind)
	m.spawn(START,PI/2.)
	m.v = Vector3(speed,0.,0.)
	m.gear = 4 if speed>14. else 2 if speed>5. else 1
	for w in m.wheels: w.speed = speed/w.radius
	return [bed,m]

func step(ride: Array, gas: float, turn := 0., brake := 0., lever := false):
	ride[1].step(DT,gas,brake,turn,0.,0.,lever)
	ride[0].settle(DT)

func slip(m) -> float:
	return absf(rad_to_deg(m.slip_angle))

# Hold full lock and full power, then shut the throttle and centre the bars.
func slide(kind: int, lift: float) -> Array:
	var ride := launch(kind,lift,16.)
	var m = ride[1]
	var angle := 0.
	for i in 200:
		step(ride,1.,1.)
		if i>=140: angle += slip(m)/60.
	expect(m.crash_count==0 and m.v.length()>9.,NAMES[kind]+" powers through the slide")
	# Flick it sideways on the rear brake and let go.
	ride = launch(kind,lift,16.)
	m = ride[1]
	for i in 72: step(ride,0.,1.,0.,true)
	var at: Vector3 = m.p
	var time := 0.
	while slip(m)>8. and time<4.:
		step(ride,0.)
		time += DT
	expect(m.crash_count==0 and time<3.,NAMES[kind]+" gathers the slide up again")
	return [angle,time,at.distance_to(m.p)]

func slides(kind: int):
	var mud := slide(kind,MUD)
	var dry := slide(kind,DRY)
	print("  %s holds %.0f degrees in mud and %.0f on sand, a flick slides on for %.1f and %.1f m"%[NAMES[kind],mud[0],dry[0],mud[2],dry[2]])
	expect(mud[0]>dry[0]+5. and mud[0]<47.,NAMES[kind]+" slides wider in mud")
	expect(mud[1]>1.2*dry[1] and mud[2]>1.3*dry[2],NAMES[kind]+" slides on for longer in mud")

func stop(kind: int, lift: float) -> float:
	var ride := launch(kind,lift,14.)
	for i in 900:
		step(ride,0.,0.,1.)
		if ride[1].v.length()<1.: break
	return ride[1].p.x-START.x

# Momentum carries a machine through. Slow and gentle, the mud holds it.
func cross(kind: int, speed: float, gas: float) -> float:
	var ride := launch(kind,MUD,speed)
	for i in 720:
		step(ride,gas)
		if ride[1].p.x-START.x>25.: return ride[1].v.length()
	return 0.

func bog(kind: int):
	var crawl := cross(kind,3.,.35)
	var rolling := cross(kind,8.,.35)
	var fast := cross(kind,14.,.35)
	var full := cross(kind,3.,1.)
	var brake := stop(kind,MUD)
	var firm := stop(kind,DRY)
	print("  %s crosses 25 m on a third of the gas: 3 -> %.1f, 8 -> %.1f, 14 -> %.1f m/s. Full gas from 3 m/s: %.1f. Stops in %.0f m, on sand %.0f"%[NAMES[kind],crawl,rolling,fast,full,brake,firm])
	expect(crawl<2.5,NAMES[kind]+" bogs at a crawl")
	expect(rolling>2.5 and rolling<7.5 and fast>10.,NAMES[kind]+" is carried through by its momentum")
	expect(full>9.,NAMES[kind]+" spins its tread clean and drives out")
	expect(brake>1.4*firm and brake<24.,NAMES[kind]+" slides on under braking")

# Clay keeps its wall, and below the water table the rut fills.
func rut(kind: int):
	var ride := launch(kind,MUD,8.)
	for i in 160: step(ride,.6)
	var bed = ride[0]
	var hit: Vector3 = ride[1].wheels[-1].hit
	var at := Vector3(START.x+5.,0.,hit.z)
	var fresh := 0.
	for i in 11:
		var z := hit.z+(i-5)*.04
		if bed.offset(at.x,z)<fresh:
			fresh = bed.offset(at.x,z)
			at.z = z
	for i in 1800: bed.settle(DT)
	var left: float = bed.offset(at.x,at.z)
	print("  %s rut %.0f mm, %.0f mm after 15 s"%[NAMES[kind],-1000.*fresh,-1000.*left])
	expect(fresh<-.06 and left<.95*fresh,NAMES[kind]+" rut stays open")
	expect(bed.height(at.x,at.z)<bed.Level-.01,NAMES[kind]+" rut fills with water")

func run():
	# Godot drops the script of a class with its last instance. When a collection
	# does that while the next machine is being built, the engine aborts.
	var spare := launch(0,MUD,0.)
	for kind in 6:
		slides(kind)
		bog(kind)
		rut(kind)
		await process_frame
	spare.clear()
	print("Mud: %d checks, %d failures"%[checks,failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self,1 if failures else 0)
