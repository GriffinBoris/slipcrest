extends SceneTree
# A towing tank for the six machines with the classic driving and, as numbers 6 to 11, with
# the new one. Prints what the water does to them, for comparing before and after a change of the physics.
#   tools/godot --headless --audio-driver Dummy -s tools/tow_tank.gd -- tow drive stop turn fall kind=2,5
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")
const Bed = preload("res://tests/fixtures/FordPatch.cs")
const DT := 1./120.
const LEVEL := 9.
const START := Vector2.ZERO
const NAMES := ["MX","ATV","rail","twin","UTV","truck","new MX","new ATV","new rail","new twin","new UTV","new truck"]
const DEPTHS := [.2,.4,.8]
var bed
var m

func _initialize():
	run.call_deferred()

func launch(kind: int, depth: float, speed: float, tread := 0):
	bed = Bed.new()
	bed.Depth = depth
	bed.reseed(0)
	m = MachineApi.Create(bed,kind%6,[tread])
	m.classic = kind<6
	m.spawn(START,PI/2.)
	if speed>14. and depth>.3:
		# Fast entries arrive at the surface, as they would off a beach.
		m.p.y = LEVEL+m.com-.1
	m.v = Vector3(speed,0.,0.)
	m.gear = 5 if speed>22. else 4 if speed>14. else 2 if speed>5. else 1
	for w in m.wheels: w.speed = speed/w.radius

# The tank is short. Carry the machine back to fresh ground before it ends.
func step(gas: float, turn := 0.):
	m.step(DT,gas,0.,turn,0.,0.,false)
	bed.settle(DT)
	var off := Vector3(m.p.x,0.,m.p.z)
	if off.length()<90.: return
	bed.reseed(0)
	m.p -= off
	for w in m.wheels:
		w.hit -= off
		w.previous -= off
		if m.classic: w.stand -= off

func draft() -> float:
	var sum := 0.
	for w in m.wheels:
		var hub: Vector3 = m.p+m.basis*(w.anchor+Vector3.UP*w.compression)
		sum += LEVEL-hub.y+w.radius
	return sum/m.wheels.size()

# Pulled along at a fixed speed with the engine off and the wheels rolling free.
func tow(kind: int):
	for depth in DEPTHS:
		var line := "  %-6s %.1f m "%[NAMES[kind],depth]
		for speed in [5.,10.,15.,20.,25.,30.,35.]:
			launch(kind,depth,speed)
			m.clutch_pressed = true
			var pull := 0.
			var lift := 0.
			var deep := 0.
			for i in 360:
				step(0.)
				if i>=180:
					pull += (speed-m.v.x)/DT/9.81/180.
					lift += m.physics.Buoyed/180.
					deep += draft()/180.
				# The rope pulls at the axles, not at the centre of mass.
				var rope: float = (speed-m.v.x)*m.mass*(m.com-m.wheels[0].radius)/m.physics.Inertia.x
				m.spin -= m.basis.x*rope
				m.v.x = speed
				m.v.z = 0.
				m.spin.y = 0.
				for w in m.wheels: w.speed = speed/w.radius
			line += "| %2.0f: %3.0f cm %3.0f%% %.2f%s"%[speed,deep*100.,lift*100.,pull,"!" if m.basis.y.y<.8 else " "]
		print(line)

func drive(kind: int):
	for tread in [0,1]:
		var line := "  %-6s %s "%[NAMES[kind],["stock  ","paddles"][tread]]
		for depth in [.2,.4,.8,3.]:
			for entry in [0.,25.]:
				if depth>2. and entry==0.: continue
				launch(kind,depth,entry,tread)
				var sunk := 0.
				for i in 1200:
					step(1.)
					if LEVEL-m.p.y>.5 or m.crash_count>0:
						sunk = i*DT
						break
				line += "| %.1f m from %2.0f: "%[depth,entry]
				line += "%s %.1f s "%["fell" if m.crash_count>0 else "sank",sunk] if sunk>0. else "%4.1f m/s %2.0f cm "%[m.v.length(),draft()*100.]
		print(line)

func stop(kind: int):
	var line := "  %-6s "%NAMES[kind]
	for depth in [.2,.4,.8,3.]:
		launch(kind,depth,25.)
		var way := 0.
		var half := 0.
		for i in 2400:
			step(0.)
			way += m.v.length()*DT
			if half==0. and m.v.length()<12.5: half = way
			if m.v.length()<1. or LEVEL-m.p.y>.5: break
		line += "| %.1f m: half speed %3.0f m, end %3.0f m at %.1f "%[depth,half,way,m.v.length()]
	print(line)

func turn(kind: int):
	for depth in [.4,3.]:
		var line := "  %-6s %.1f m "%[NAMES[kind],depth]
		for speed in [10.,20.,30.]:
			launch(kind,depth,speed)
			for i in 30: step(.8)
			var from := atan2(-m.v.z,m.v.x)
			var start: float = m.v.length()
			var way := 0.
			var slide := 0.
			for i in 180:
				step(.8,1.)
				way += Vector2(m.v.x,m.v.z).length()*DT
				if i>=60: slide = maxf(slide,absf(atan2(m.v.dot(m.basis.x),m.v.dot(m.basis.z))))
			var turned := absf(angle_difference(from,atan2(-m.v.z,m.v.x)))
			line += "| %2.0f: radius %4.0f m slide %2.0f deg %4.1f to %4.1f m/s%s "%[speed,way/maxf(.01,turned),rad_to_deg(slide),start,m.v.length()," fell" if m.crash_count else ""]
		print(line)

# How deep the deepest wheel stays at its highest after the dive (below 0 it left the water
# again), the share of the speed that is left after a second and when it is down.
func fall(kind: int):
	for high in [.25,1.,2.,4.]:
		var line := "  %-6s %.2f m "%[NAMES[kind],high]
		for speed in [14.,20.,28.,36.]:
			launch(kind,3.,speed)
			m.p.y = LEVEL+m.com+high
			m.grounded = false
			for w in m.wheels: w.compression = -w.sag
			var most := 0.
			var again := 0.
			var kept := 0.
			var wet := 0
			while LEVEL-m.p.y<.5 and wet<600:
				step(1.)
				var deep := -INF
				for w in m.wheels: deep = maxf(deep,LEVEL-(m.p+m.basis*(w.anchor+Vector3.UP*w.compression)).y+w.radius)
				if deep>0. or wet>0: wet += 1
				if deep>most:
					most = deep
					again = deep
				again = minf(again,deep)
				if wet==120: kept = m.v.length()/speed
			line += "| %2.0f: %3.0f cm %3.0f%% %s "%[speed,100.*again,100.*kept,"down after %.1f s"%(wet*DT) if wet<600 else "skims on       "]
		print(line)

func run():
	var kinds := range(NAMES.size())
	var parts := []
	for a in OS.get_cmdline_user_args():
		if a.begins_with("kind="): kinds = Array(a.substr(5).split(",")).map(func(s): return int(s))
		else: parts.append(a)
	for part in parts if parts else ["tow","drive","stop","turn","fall"]:
		print({"tow":"Towed: draft of the tires, share of the weight on the water, drag in g","drive":"Full gas for ten seconds",
			"stop":"Gas closed at 25 m/s","turn":"Full lock at 80 % gas for 1.5 s","fall":"Falls onto the water: deepest wheel at its highest after the dive, speed left after 1 s"}[part])
		for kind in kinds:
			call(part,kind)
			await process_frame
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self,0)
