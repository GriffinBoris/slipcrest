extends SceneTree
# Riding in mud, in numbers. The same machines on a clay bank just above the
# water, on damp clay a little higher, on the thin mud of a wet wood, and on the
# firm dry ground further up. mud_classic.gd does it with the classic driving.
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")
const Bed = preload("res://tests/fixtures/FordPatch.cs")
const Shore = preload("res://tests/fixtures/ShorePatch.cs")
const Rocking = preload("res://tests/fixtures/rocking.gd")
const DT := 1./120.
const MUD := .05
const DAMP := .3
const WOODS := .36
const DRY := 1.5
const NAMES := ["MX","ATV","rail","twin","UTV","truck"]
const START := Vector2(-120.,0.)
var checks := 0
var failures := 0
var classic := false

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
	return [bed,machine(bed,kind,speed)]

func machine(bed, kind: int, speed: float):
	var m = MachineApi.Create(bed,kind)
	m.classic = classic
	m.spawn(START,PI/2.)
	m.parked = false
	m.v = Vector3(speed,0.,0.)
	m.gear = 4 if speed>14. else 3 if speed>10. else 2 if speed>5. else 1
	for w in m.wheels: w.speed = speed/w.radius
	return m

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
	print("  %s holds %.0f degrees in mud and %.0f on sand, a flick slides on for %.1f and %.1f m, %.1f and %.1f s"%[NAMES[kind],mud[0],dry[0],mud[2],dry[2],mud[1],dry[1]])
	# Nothing but the rider catches a slide, so on sand full lock has no angle
	# of its own to compare with.
	expect(mud[0]>15. and mud[0]<46.,NAMES[kind]+" slides wide in mud")
	expect(mud[2]>1.4*dry[2],NAMES[kind]+" slides further in mud")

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
	# The same finger opens the throttle of the classic driving less.
	var gas := .35 if classic else .25
	var crawl := cross(kind,3.,.25 if classic else .2)
	var rolling := cross(kind,8.,gas)
	var fast := cross(kind,14.,gas)
	var full := cross(kind,3.,1.)
	var brake := stop(kind,MUD)
	var firm := stop(kind,DRY)
	print("  %s crosses 25 m on little gas: 8 -> %.1f, 14 -> %.1f m/s, from 3 m/s on less: %.1f, on full gas: %.1f. Stops in %.0f m, on sand %.0f"%[NAMES[kind],rolling,fast,crawl,full,brake,firm])
	expect(crawl<2.5,NAMES[kind]+" bogs at a crawl")
	expect(rolling>2.5 and rolling<8.5 and fast>10.,NAMES[kind]+" is carried through by its momentum")
	expect(full>9.,NAMES[kind]+" spins its tread clean and drives out")
	expect(brake>1.3*firm and brake<24.,NAMES[kind]+" slides on under braking")

# Clay keeps its wall, though it slumps here and there, and below the water table
# the rut fills.
func rut(kind: int):
	var ride := launch(kind,MUD,8.)
	for i in 160: step(ride,.6)
	var bed = ride[0]
	var line: float = ride[1].wheels[-1].hit.z
	var places := []
	var fresh := 0.
	for k in 7:
		var at := Vector2(START.x+3.5+.5*k,line)
		for i in 11:
			var z := line+(i-5)*.04
			if bed.offset(at.x,z)<bed.offset(at.x,at.y): at.y = z
		places.append(at)
		fresh -= bed.offset(at.x,at.y)/7.
	for i in 1800: bed.settle(DT)
	var left := 0.
	var flooded := 0
	for at in places:
		left -= bed.offset(at.x,at.y)/7.
		if bed.height(at.x,at.y)<bed.Level-.01: flooded += 1
	print("  %s rut %.0f mm, %.0f mm after 15 s, water in %d of 7 places"%[NAMES[kind],1000.*fresh,1000.*left,flooded])
	expect(fresh>.06 and left>.75*fresh,NAMES[kind]+" rut stays open")
	expect(flooded>=5,NAMES[kind]+" rut fills with water")

# How far the feet of the tires are under the untouched ground, on average.
func depth(ride: Array) -> float:
	var m = ride[1]
	var low := 0.
	for w in m.wheels:
		var hub: Vector3 = m.p+m.basis*(w.anchor+Vector3.UP*w.compression)
		low += (ride[0].base(hub.x,hub.z)-hub.y+w.radius)/m.wheels.size()
	return low

# Seconds until a machine is 4 m from where it stood or spun for three.
func leave(kind: int, lift: float, spun: bool, way: String) -> float:
	var ride := launch(kind,lift,0.)
	var m = ride[1]
	for i in 360: step(ride,1. if spun else 0.,0.,1. if spun else 0.)
	var from: Vector3 = m.p
	var driver := Rocking.new()
	for i in 960:
		var input := Vector2(1.,0.)
		if way=="half": input.x = .5
		elif way=="back": input = Vector2(0.,1.)
		elif way=="rocking": input = driver.input(m,DT)
		step(ride,input.x,0.,input.y)
		if from.distance_to(m.p)>4.: return i*DT
	return 99.

# Whoever stops goes down, deeper the wetter it is. Nobody stays there for good.
func stuck(kind: int):
	var deep := []
	for lift in [MUD,DAMP]:
		var ride := launch(kind,lift,0.)
		for i in 60: step(ride,0.)
		deep.append(depth(ride))
		for i in 300: step(ride,0.)
		deep.append(depth(ride))
	var line := ""
	var last := 0.
	for run in [[MUD,false,"half"],[MUD,false,"rocking"],[MUD,true,"full"],[DAMP,true,"full"],[DAMP,true,"half"],[MUD,true,"back"]]:
		var time := leave(kind,run[0],run[1],run[2])
		last = maxf(last,time)
		line += ", %s after %s%s %.1f s"%[run[2],"spinning" if run[1] else "standing"," on damp ground" if run[0]>MUD else "",time]
	print("  %s stands %.0f mm deep after half a second and %.0f after three, %.0f and %.0f on damp ground. Out"%[NAMES[kind],1000.*deep[0],1000.*deep[1],1000.*deep[2],1000.*deep[3]],line)
	expect(deep[1]>1.15*deep[0] and deep[1]>1.2*deep[3],NAMES[kind]+" sinks as long as it stands")
	expect(last<7.,NAMES[kind]+" gets out again")

# How far the way of a machine turns in a second and a half, and how wide it slides.
func swing(ride: Array, lock: float) -> Vector2:
	var m = ride[1]
	var path := 0.
	var widest := 0.
	var last := PI/2.
	for i in 180:
		step(ride,.4,lock)
		widest = maxf(widest,slip(m))
		if Vector2(m.v.x,m.v.z).length()<.5: continue
		var now := atan2(m.v.x,m.v.z)
		path += absf(wrapf(now-last,-PI,PI))
		last = now
	return Vector2(rad_to_deg(path),widest)

# A front wheel pushes against the wall of its own rut. So a turn is slower than on
# firm ground, but it comes, and no nose turns without its machine.
func turn(kind: int):
	var line := ""
	for speed: float in [6.,12.]:
		var ride := launch(kind,MUD,speed)
		var mud := swing(ride,1.)
		var dry := swing(launch(kind,DRY,speed),1.)
		line += ", %.0f of %.0f degrees from %.0f m/s"%[mud.x,dry.x,speed]
		expect(mud.y<45. and ride[1].crash_count==0,NAMES[kind]+" does not swap ends in mud")
		expect(mud.x>.42*dry.x,NAMES[kind]+" steers through its rut from %.0f m/s"%speed)
	print("  %s turns"%NAMES[kind],line.substr(1))

# The floor of a wood, wet or dry. Its litter makes little mud, and that lies on
# firm ground.
func litter(kind: int, lift: float, speed: float) -> Array:
	var bed := Bed.new()
	bed.Clay = .6
	bed.Depth = -lift
	bed.reseed(0)
	return [bed,machine(bed,kind,speed)]

# So a turn comes nearly as far there as on dry ground, and nobody sinks in.
func woods(kind: int):
	var line := ""
	for speed: float in [8.,12.]:
		var wet := swing(litter(kind,WOODS,speed),.5)
		var dry := swing(litter(kind,DRY,speed),.5)
		line += ", %.0f of %.0f degrees from %.0f m/s"%[wet.x,dry.x,speed]
		expect(wet.x>.79*dry.x,NAMES[kind]+" turns on wet forest floor from %.0f m/s"%speed)
	var deep := []
	for lift in [WOODS,DRY]:
		var ride := litter(kind,lift,0.)
		for i in 360: step(ride,0.)
		deep.append(depth(ride))
	print("  %s turns on wet forest floor"%NAMES[kind],line.substr(1),". Stands %.0f mm deep, dry %.0f"%[1000.*deep[0],1000.*deep[1]])
	expect(deep[0]<1.1*deep[1],NAMES[kind]+" does not sink into wet forest floor")

# A slide starts easily on the slurry. Then the clay it heaps up holds it more and
# more, without a jump, until the nose has swung round. In g over tenths of a second.
func thicken(kind: int):
	var ride := launch(kind,MUD,6.)
	var m = ride[1]
	m.v.z = 6.
	var held := []
	while held.size()<3 or (slip(m)>8. and held.size()<30):
		var sum := 0.
		for i in 12:
			var before: Vector3 = m.v
			step(ride,0.)
			sum += Vector2(before.x-m.v.x,before.z-m.v.z).length()/DT/9.81/12.
		held.append(sum)
	var jump := 0.
	for i in held.size()-1: jump = maxf(jump,held[i+1]-held[i])
	print("  %s slides against %.2f g at first and %.2f g at most, for %.1f s"%[NAMES[kind],held[0],held.max(),.1*held.size()])
	expect(held[0]<.35 and held.max()>2.2*held[0] and jump<.32 and held.size()<16,NAMES[kind]+" slides in thick mud, not on ice")

# Thrown up from a standstill the same way, a machine leaves clay later and lower
# than sand, because the holes hold on to its tires.
func pull_out(kind: int):
	var height := []
	for lift in [MUD,DRY]:
		var ride := launch(kind,lift,0.)
		var m = ride[1]
		for i in 120: step(ride,0.)
		m.v.y += 3.5
		var from: float = m.p.y
		var top := 0.
		for i in 90:
			step(ride,0.)
			top = maxf(top,m.p.y-from)
		height.append(top)
	print("  %s jumps %.2f m out of mud and %.2f m off sand"%[NAMES[kind],height[0],height[1]])
	expect(height[0]<.97*height[1] and height[0]>.4*height[1],NAMES[kind]+" is held by the mud and comes free")

# A turn that begins in the clay and goes on over sand or firm dirt. No tire may carry
# the slurry along: the hold sideways, in g, grows at once and evenly.
func shore(kind: int):
	var line := ""
	for loose in [.6,.16]:
		for speed in [8.,12.,18.]:
			var bed := Shore.new()
			bed.Loose = loose
			bed.From = START.x+8.
			bed.reseed(0)
			var m = machine(bed,kind,speed)
			var hold := [0.,0.,0.]
			var ticks := [0,0,0]
			var widest := 0.
			for i in 600:
				var before: Vector3 = m.v
				m.step(DT,clampf(.25+.3*(speed-m.v.length()),0.,1.),0.,.6 if m.p.x>START.x+4. else 0.,0.,0.,false)
				bed.settle(DT)
				var out: float = m.p.x-bed.From
				if out>8. or m.crash_count>0: break
				if out<-2.: continue
				var way := Vector3(m.v.x,0.,m.v.z).normalized()
				var part := 0 if out<0. else 1 if out<2. else 2
				hold[part] += absf((m.v-before).dot(Vector3.UP.cross(way)))/DT/9.81
				ticks[part] += 1
				widest = maxf(widest,slip(m))
			for i in 3: hold[i] /= maxi(1,ticks[i])
			line += ", %.2f %.2f %.2f from %.0f m/s on %s"%[hold[0],hold[1],hold[2],speed,"sand" if loose>.3 else "dirt"]
			expect(m.crash_count==0 and widest<25. and hold[1]>.25 and hold[1]>hold[0] and hold[2]>hold[1],
				NAMES[kind]+" finds its grip again behind the mud")
	print("  %s holds in g before, on and behind the edge of the mud:"%NAMES[kind],line.substr(1))

func run():
	for kind in 6:
		if not classic and not MachineApi.renewed(kind): continue
		# The slides of the old driving begin with its lever.
		if classic: slides(kind)
		bog(kind)
		rut(kind)
		stuck(kind)
		turn(kind)
		woods(kind)
		thicken(kind)
		pull_out(kind)
		shore(kind)
		await process_frame
	print("%s: %d checks, %d failures"%["Classic mud" if classic else "Mud",checks,failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self,1 if failures else 0)
