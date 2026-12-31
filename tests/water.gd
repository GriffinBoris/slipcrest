extends SceneTree
# Riding in and on water, in numbers. Tires rise with speed and settle as it
# goes, all in one piece: wading, plowing and skimming are the same forces.
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")
const Bed = preload("res://tests/fixtures/FordPatch.cs")
const Island = preload("res://tests/IslandFixture.cs")
const Wake := preload("res://tests/WakeProbe.cs")
const DT := 1./120.
const LEVEL := 9.
const START := Vector2.ZERO
const NAMES := ["MX","ATV","rail","twin","UTV","truck"]
const Spray = preload("res://src/rendering/effects/WheelSpray.cs")
const PADDLES := 1
const LULL := 50.
var checks := 0
var failures := 0

func _initialize():
	run.call_deferred()

func expect(ok: bool, label: String):
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ",label)

func launch(kind: int, depth: float, speed: float, tread := 0) -> Array:
	var bed := Bed.new()
	bed.Depth = depth
	bed.reseed(0)
	var m = MachineApi.Create(bed,kind,[tread])
	m.spawn(START,PI/2.)
	if depth>1.5: m.p.y = LEVEL+m.com-.1
	m.v = Vector3(speed,0.,0.)
	m.gear = 5 if speed>22. else 4 if speed>14. else 2 if speed>5. else 1
	for w in m.wheels: w.speed = speed/w.radius
	return [bed,m]

func step(ride: Array, gas: float, turn := 0.):
	ride[1].step(DT,gas,0.,turn,0.,0.,false)
	ride[0].settle(DT)

func draft(m) -> float:
	var sum := 0.
	for w in m.wheels: sum += LEVEL-(m.p+m.basis*(w.anchor+Vector3.UP*w.compression)).y+w.radius
	return sum/m.wheels.size()

# Held at one speed over a bed the tires can reach. The water takes the weight
# little by little and there is no speed at which the machine jumps up.
func rise(kind: int):
	var drafts := []
	var shares := []
	var drags := []
	var speeds := [4.,6.5,9.,11.5,14.,16.5,19.,21.5,24.,26.5,29.,31.5]
	for speed in speeds:
		var ride := launch(kind,.3,speed)
		var m = ride[1]
		m.clutch_pressed = true
		var deep := 0.
		var share := 0.
		var drag := 0.
		for i in 180:
			step(ride,0.)
			if i>=120:
				deep += draft(m)/60.
				share += m.physics.Buoyed/60.
				drag += (speed-m.v.x)/DT/9.81/60.
			m.v.x = speed
			for w in m.wheels: w.speed = speed/w.radius
		drafts.append(deep)
		shares.append(share)
		drags.append(drag)
	var jump := 0.
	for i in range(1,speeds.size()): jump = maxf(jump,maxf(drafts[i-1]-drafts[i],shares[i]-shares[i-1]))
	var top: float = 0.
	for i in speeds.size():
		if top==0. and drafts[i]<.4*ride_radius(kind): top = speeds[i]
	print("  %s carries %.0f, %.0f and %.0f %% of its weight on the water at 4, 9 and 19 m/s, drag %.2f, %.2f and %.2f g"%
		[NAMES[kind],100.*shares[0],100.*shares[2],100.*shares[6],drags[0],drags[2],drags[6]])
	expect(shares[0]<.4 and shares[2]<.8,NAMES[kind]+" wades on its wheels at 20 mph")
	expect(drags[2]>.3,NAMES[kind]+" plows a lot of water at 20 mph")
	expect(jump<.31,NAMES[kind]+" rises without a jump, %.2f"%jump)
	expect(top>=[14.,14.,16.5,14.,19.,24.][kind] and top<=[19.,19.,24.,19.,26.5,31.5][kind],NAMES[kind]+" gets on top at %.1f m/s"%top)

func ride_radius(kind: int) -> float:
	return [.343,.328,.39,.276,.398,.477][kind]

# Shut the gas over deep water. It settles all the way down, level and ever
# faster the slower it gets.
func settle(kind: int):
	var ride := launch(kind,3.,28.)
	var m = ride[1]
	var half := 0.
	var sunk := 0.
	var tilt := 0.
	var drop := 0.
	var was := draft(m)
	var speed := 28.
	for i in 1200:
		step(ride,0.)
		if half==0. and m.v.x<14.: half = m.p.x-START.x
		if m.v.x<speed-1. and i>60:
			drop = maxf(drop,draft(m)-was) if m.v.x>11. else drop
			speed = m.v.x
			was = draft(m)
		tilt = maxf(tilt,absf(m.basis.z.y))
		if LEVEL-m.p.y>.5:
			sunk = i*DT
			break
	print("  %s loses half its speed in %.0f m, sinks after %.1f s and %.0f m at %.1f m/s"%[NAMES[kind],half,sunk,m.p.x-START.x,m.v.length()])
	expect(half>20. and half<80.,NAMES[kind]+" slows down once the gas is shut")
	expect(sunk>2. and m.v.length()<7.5,NAMES[kind]+" sinks only once it is slow")
	expect(drop<(.09 if kind<5 else .17),NAMES[kind]+" settles a little with each m/s, %.3f"%drop)
	expect(tilt<.4 and m.crash_count==0,NAMES[kind]+" settles without diving, %.2f"%tilt)

func skim(kind: int):
	var ride := launch(kind,3.,31. if kind==5 else 27.,PADDLES)
	var m = ride[1]
	var air := 0
	for i in 360:
		step(ride,1.)
		if not m.grounded: air += 1
	print("  %s holds %.1f m/s on paddles at full gas, %.0f cm deep"%[NAMES[kind],m.v.length(),100.*draft(m)])
	expect(m.v.length()>23. and m.v.length()<36. and draft(m)<.45*ride_radius(kind),NAMES[kind]+" stays on top under power")
	expect(air==0 and m.rut_depth==0.,NAMES[kind]+" rides on the water, not on the bed or through the air")

# The tires bite like rudders. A turn leans, scrubs speed and leaves a wide arc,
# and a machine thrown broadside stops skating at once.
func steer(kind: int):
	var turned := []
	var speeds := []
	for part in [[3.,.7],[3.,0.],[-1.,.7]]:
		var ride := launch(kind,part[0],[22.,22.,22.,22.,26.,28.][kind])
		var m = ride[1]
		for i in 60: step(ride,.8)
		var before := atan2(-m.v.z,m.v.x)
		var slide := 0.
		for i in 180:
			step(ride,.8,part[1])
			slide = maxf(slide,absf(atan2(m.v.dot(m.basis.x),m.v.dot(m.basis.z))))
		turned.append(absf(rad_to_deg(angle_difference(before,atan2(-m.v.z,m.v.x)))))
		speeds.append(m.v.length())
		if part[0]<0. or part[1]==0.: continue
		expect(m.crash_count==0 and slide<.55,NAMES[kind]+" carves instead of sliding, %.2f rad"%slide)
		for i in 120: step(ride,.8)
		expect(absf(m.spin.y)<.2,NAMES[kind]+" runs straight again")
	var ride := launch(kind,3.,20.)
	var m = ride[1]
	m.basis = Basis(Vector3.UP,PI/2.+1.2)
	for i in 120: step(ride,.3)
	print("  %s turns %.0f degrees in 1.5 s on water, %.0f on sand, and ends it %.1f m/s slower. Broadside it drops from 20 to %.1f m/s in 1 s"%
		[NAMES[kind],turned[0],turned[2],speeds[1]-speeds[0],m.v.length()])
	expect(turned[0]>10. and turned[0]<1.15*turned[2],NAMES[kind]+" turns in a wide arc")
	expect(speeds[1]-speeds[0]>1.,NAMES[kind]+" pays for the turn with speed")
	expect(m.v.length()<14. and m.crash_count==0,NAMES[kind]+" does not skate sideways")

func wade(kind: int):
	# Parked in deep water a machine stands on the bottom.
	var ride := launch(kind,.8,0.)
	ride[1].parked = false
	for i in 120: step(ride,0.)
	expect(ride[1].physics.Buoyed<.3 and ride[1].physics.Contacts==ride[1].wheels.size(),NAMES[kind]+" does not float, %.2f"%ride[1].physics.Buoyed)
	var speeds := []
	for depth in [.25,.8]:
		ride = launch(kind,depth,0.)
		for i in 480: step(ride,1.)
		speeds.append(ride[1].v.length())
	ride = launch(kind,.45,5.)
	var m = ride[1]
	for i in 180: step(ride,.8,.7)
	var turned := absf(angle_difference(0.,atan2(-m.basis.z.z,m.basis.z.x)))
	print("  %s gets to %.1f and %.1f m/s in 25 and 80 cm, turns %.2f rad in 1.5 s"%[NAMES[kind],speeds[0],speeds[1],turned])
	expect(speeds[0]>4.5 and speeds[1]>2.5 and speeds[1]<8.,NAMES[kind]+" drives through deep water")
	expect(turned>.6,NAMES[kind]+" steers while wading")
	# A fast entry slows by the drag of what is wet, not all at once.
	ride = launch(kind,.45,15.)
	m = ride[1]
	for i in 60: step(ride,.6)
	expect(m.v.length()>8. and m.crash_count==0,NAMES[kind]+" is not stopped by depth")
	# Front brake on while the machine still skips.
	ride = launch(kind,.38,12.)
	m = ride[1]
	var dive := 0.
	for i in 240:
		m.step(DT,0.,1.,0.,0.,0.,false)
		ride[0].settle(DT)
		dive = maxf(dive,-m.basis.z.y)
	expect(dive<.35 and m.crash_count==0,NAMES[kind]+" brakes in water without a nose dive, %.2f"%dive)

# What the water shows of the forces on it: wave, hole, foam, fan, how far and
# how high it is thrown, jet and how high that goes. The most of any tire or frame.
func splash(kind: int, depth: float, speed: float, gas: float, seconds := 1.) -> Array:
	var ride := launch(kind,depth,speed,PADDLES)
	for i in int(seconds/DT): step(ride,gas)
	var most := [0.,0.,0.,0.,0.,0.,0.,0.]
	for row in Wake.new().Splashes(ride[1]):
		for i in most.size(): most[i] = maxf(most[i],row[i])
	return most

func wake(kind: int):
	var fast := splash(kind,3.,30.,1.)
	var plow := splash(kind,3.,8.,1.,.6)
	var coast := splash(kind,3.,30.,0.,.3)
	var walk := splash(kind,.25,2.,.1,.4)
	print("  %s raises %.0f cm and throws %.1f m/s wide when it skims, %.0f cm and %.1f when it plows, jet %.1f m/s"%[
		NAMES[kind],fast[0]*100.,fast[4],plow[0]*100.,plow[4],fast[7]])
	expect(plow[0]>1.3*fast[0] and plow[1]>1.3*fast[1],NAMES[kind]+" piles up more water while it plows")
	expect(fast[4]>1.6*plow[4] and fast[4]>1.3*fast[5],NAMES[kind]+" throws flat and wide once it skims")
	expect(fast[6]>.5 and fast[7]>5. and coast[6]<.1,NAMES[kind]+" trails a rooster tail only under power")
	expect(walk[0]<.4*plow[0] and walk[3]<.25*plow[3],NAMES[kind]+" barely stirs the water at a walk")

# The water in the air is drawn from the same forces: a fan to each side of every tire,
# and a tail behind the ones that slip.
func thrown(kind: int):
	var ride := launch(kind,3.,20.,PADDLES)
	var m = ride[1]
	var spray := Spray.new()
	root.add_child(spray)
	for i in 84:
		step(ride,1.)
		if i%2==1: spray.Sync(m.physics,m.sand.soil,m.sand.revision,2.*DT,true)
	var rear: int = m.wheels.size()-1
	var right: Vector3 = spray.Throw(4+2*rear)
	var left: Vector3 = spray.Throw(5+2*rear)
	var tail: Vector3 = spray.Throw(rear)
	var across: Vector3 = Vector3.UP.cross(Vector3(m.v.x,0.,m.v.z).normalized())
	expect(spray.Water.Count>60 and spray.Sheets.Count==0,NAMES[kind]+" throws water and no soil in the deep")
	expect(left.dot(across)>2. and right.dot(across)<-2. and minf(left.y,right.y)>.5,NAMES[kind]+" parts the water to both sides")
	expect(tail.dot(m.v)<0. and tail.y>2.,NAMES[kind]+" throws its tail back and up")
	for i in 122: spray.Sync(m.physics,m.sand.soil,m.sand.revision,2.*DT,false)
	expect(spray.Water.Count==0,NAMES[kind]+" leaves nothing in the air for longer than two seconds")
	spray.free()

# A machine that falls in throws up a ring of water, one that is let down gently does not.
func plunge(kind: int):
	var most := []
	for height: float in [.1,4.]:
		var ride := launch(kind,3.,3.)
		var m = ride[1]
		m.p.y = LEVEL+m.com+height
		var spray := Spray.new()
		root.add_child(spray)
		var force := 0.
		for i in 240:
			step(ride,0.)
			if i%2==1:
				spray.Sync(m.physics,m.sand.soil,m.sand.revision,2.*DT,true)
				force = maxf(force,spray.CrownForce)
		most.append(force)
		spray.free()
	print("  %s throws up a crown of %.0f from 4 m and of %.0f when let down"%[NAMES[kind],most[1],most[0]])
	expect(most[1]>200. and most[0]<=most[1]/3.,NAMES[kind]+" throws up a crown when it falls in")

func sea(kind: int):
	var out = Island.new().PutToSea(kind,200.,30.,1.,0.,10.,false,PADDLES,LULL)
	print("  %s rides %.0f m out over the swell in %.1f s, then %s"%[NAMES[kind],out.distance,out.time,"sinks" if out.lost else "is still afloat"])
	expect(out.distance>65. and out.falls==0,NAMES[kind]+" skims out through a lull")
	expect(not out.lost or out.speed<9.,NAMES[kind]+" returns to shore only after sinking")
	var idle = Island.new().PutToSea(kind,-300.,16.,0.,0.,10.,false,0,0.)
	expect(idle.lost and idle.speed<7. and idle.distance<70.,NAMES[kind]+" sinks when it runs out of speed")

# Flat out from the sand of Long Beach at eight moments of a set. The big waves let
# nobody through and the lull behind them everybody.
func breakers(kind: int):
	var good := 0
	for k in 8:
		var out = Island.new().PutToSea(kind,200.,22.,1.,0.,9.,false,PADDLES,10.*k)
		good += int(not out.lost and out.falls==0 and out.distance>100.)
	print("  %s gets out through the big sets at %d moments of 8"%[NAMES[kind],good])
	expect(good>=2 and good<=5,NAMES[kind]+" has to time a run through the sets")

# A tire and a skid plate meet the water little by little. A big jump into the
# sea may jolt a bit more than one onto sand, never slam, and leaves some way.
func land(kind: int):
	var ride := launch(kind,3.,18.)
	var m = ride[1]
	m.p.y = LEVEL+m.com+2.
	m.grounded = false
	for w in m.wheels: w.compression = -w.sag
	var hit := 0.
	for i in 130:
		var was: float = m.v.y
		step(ride,1.)
		hit = maxf(hit,1.+(m.v.y-was)/DT/9.81)
	print("  %s lands on the sea from 2 m with %.1f g and keeps %.0f of 18 m/s"%[NAMES[kind],hit,m.v.length()])
	expect(hit>3. and hit<7.5 and m.crash_count==0,NAMES[kind]+" lands softly on water, %.1f g"%hit)
	expect(m.v.length()>8.,NAMES[kind]+" keeps way after a landing on water")

func run():
	for kind in 6:
		rise(kind)
		settle(kind)
		skim(kind)
		steer(kind)
		wade(kind)
		wake(kind)
		thrown(kind)
		plunge(kind)
		sea(kind)
		breakers(kind)
		land(kind)
		await process_frame
	print("Water: %d checks, %d failures"%[checks,failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self,1 if failures else 0)
