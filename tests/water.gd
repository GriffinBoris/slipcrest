extends SceneTree
# Riding in and on water, in numbers, for all six machines. One pressure holds a machine
# back, carries it while it moves and takes its falls, so wading, plowing, skimming and
# going under are the same forces.
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")
const Bed = preload("res://tests/fixtures/FordPatch.cs")
const Island = preload("res://tests/IslandFixture.cs")
const Wake := preload("res://tests/WakeProbe.cs")
const DT := 1./120.
const LEVEL := 9.
const START := Vector2.ZERO
const NAMES := ["MX","ATV","rail","twin","UTV","truck"]
const RADII := [.343,.328,.39,.276,.398,.477]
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

func launch(kind: int, depth: float, speed: float, tread := 0, parts := []) -> Array:
	var bed := Bed.new()
	bed.Depth = depth
	bed.reseed(0)
	var m = MachineApi.Create(bed,kind,[tread]+parts)
	m.spawn(START,PI/2.)
	if depth>1.5: m.p.y = LEVEL+m.com-.1
	m.v = Vector3(speed,0.,0.)
	m.gear = 5 if speed>22. else 4 if speed>14. else 2 if speed>5. else 1
	for w in m.wheels: w.speed = speed/w.radius
	return [bed,m]

func step(ride: Array, gas: float, turn := 0.):
	ride[1].step(DT,gas,0.,turn,0.,0.,false)
	ride[0].settle(DT)

func pace(m) -> float: return Vector2(m.v.x,m.v.z).length()
func course(m) -> float: return atan2(-m.v.z,m.v.x)
func slide(m) -> float: return absf(atan2(m.v.dot(m.basis.x),m.v.dot(m.basis.z))) if pace(m)>5. else 0.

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
		if top==0. and drafts[i]<.4*RADII[kind]: top = speeds[i]
	print("  %s carries %.0f, %.0f and %.0f %% of its weight on the water at 4, 9 and 19 m/s, drag %.2f, %.2f and %.2f g"%
		[NAMES[kind],100.*shares[0],100.*shares[2],100.*shares[6],drags[0],drags[2],drags[6]])
	expect(shares[0]<.4 and shares[2]<.8,NAMES[kind]+" wades on its wheels at 20 mph")
	expect(drags[2]>.3,NAMES[kind]+" plows a lot of water at 20 mph")
	expect(jump<.37,NAMES[kind]+" rises without a jump, %.2f"%jump)
	expect(top>=[14.,14.,16.5,14.,19.,24.][kind] and top<=[21.5,19.,24.,19.,26.5,31.5][kind],NAMES[kind]+" gets on top at %.1f m/s"%top)

# Flat out straight ahead over the deep. Drag beats thrust: stock tires slow down little by
# little, paddles about hold their speed and nobody gains any, not with the strongest engine
# on the largest paddles either. Whoever comes in slowly goes down.
func hold(kind: int):
	var paces := []
	for tread in [0,PADDLES]:
		var ride := launch(kind,3.,28.,tread)
		var m = ride[1]
		var air := 0
		for i in 480:
			step(ride,1.)
			if not m.grounded: air += 1
			if i==239: paces.append(pace(m))
		paces.append(pace(m))
		expect(air==0 and m.physics.RutDepth==0. and draft(m)<(.8 if tread==0 else .5)*RADII[kind],NAMES[kind]+" rides on the water, not on the bed or through the air, %.0f cm deep"%(100.*draft(m)))
	var gain := -INF
	for speed in [20.,28.,40.]:
		var ride := launch(kind,3.,speed,PADDLES,[4,4])
		ride[1].equip([1,0,0,0,0,2,0,0])
		for i in 480:
			step(ride,1.)
			gain = maxf(gain,pace(ride[1])-speed)
	var ride := launch(kind,3.,14.)
	var sunk := 0
	while LEVEL-ride[1].p.y<.5 and sunk<600:
		step(ride,1.)
		sunk += 1
	print("  %s flat out from 28 m/s does %.1f after 4 s on stock tires and %.1f on paddles. From 14 m/s it is down after %.1f s"%[NAMES[kind],paces[1],paces[3],sunk*DT])
	expect(gain<.05,NAMES[kind]+" gains no speed on flat water, %+.1f m/s"%gain)
	expect(paces[0]<27. and paces[1]<paces[0]-.8 and paces[1]>19.,NAMES[kind]+" slows down little by little on stock tires")
	expect(paces[3]>25. and paces[3]>paces[1]+1.,NAMES[kind]+" about holds its speed on paddles")
	expect(sunk*DT<4.,NAMES[kind]+" cannot climb onto the water from a slow start")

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
	var deep := []
	for i in 1200:
		step(ride,0.)
		deep.append(draft(m))
		if half==0. and m.v.x<14.: half = m.p.x-START.x
		if m.v.x<speed-1. and i>60:
			drop = maxf(drop,draft(m)-was) if m.v.x>11. else drop
			speed = m.v.x
			was = draft(m)
		tilt = maxf(tilt,absf(m.basis.z.y))
		# The wheels stand 1.3 m deep, wherever its weight lies.
		if LEVEL-m.p.y+m.com>1.3:
			sunk = i*DT
			break
	var part: int = deep.size()/4
	print("  %s loses half its speed in %.0f m, sinks after %.1f s and %.0f m at %.1f m/s"%[NAMES[kind],half,sunk,m.p.x-START.x,m.v.length()])
	expect(half>20. and half<90.,NAMES[kind]+" slows down once the gas is shut")
	expect(sunk>2. and m.v.length()<7.5,NAMES[kind]+" sinks only once it is slow")
	expect(deep[2*part]-deep[part]<deep[3*part]-deep[2*part] and deep[3*part]-deep[2*part]<deep[-1]-deep[3*part],NAMES[kind]+" sinks faster and faster")
	expect(drop<(.09 if kind!=5 else .17),NAMES[kind]+" settles a little with each m/s, %.3f"%drop)
	expect(tilt<.4 and m.crash_count==0,NAMES[kind]+" settles without diving, %.2f"%tilt)

# The face of a wave may push. Down a slope of 1 in 8 even paddles gain, and up it the
# same slope takes more than flat water does.
func slope(kind: int):
	var paces := []
	for tilt in [.125,0.,-.125]:
		var ride := launch(kind,3.,28.,PADDLES)
		var m = ride[1]
		ride[0].Slope = tilt
		m.v.y = -28.*tilt
		m.basis = Basis(Vector3.BACK,-atan(tilt))*m.basis
		for i in 240: step(ride,1.)
		paces.append(pace(m))
	print("  %s does %.1f m/s down a wave, %.1f on the flat and %.1f up one, 2 s from 28"%([NAMES[kind]]+paces))
	expect(paces[0]>28.3 and paces[1]<28. and paces[2]<paces[1]-1.,NAMES[kind]+" gains speed only down the face of a wave")

# A turn in the water is a brake. The bars do little there, any turn costs speed and makes
# the run shorter, and neither a touch of the stick nor all of it starts a long slide.
func steer(kind: int):
	var paces := []
	var runs := []
	var turned := 0.
	for stick in [0.,.4,1.]:
		var ride := launch(kind,3.,28.)
		var m = ride[1]
		var most := 0.
		var run := 0.
		for i in 960:
			step(ride,1.,stick)
			run += pace(m)*DT
			most = maxf(most,slide(m))
			if i==179: turned = absf(course(m))
			if i==359: paces.append(pace(m))
			if LEVEL-m.p.y>.5: break
		runs.append(run)
		expect(most<.28 and m.crash_count==0,NAMES[kind]+" does not slide on water, %.2f rad with %.1f of the stick"%[most,stick])
	# All of the gas would lift a light nose off the sand.
	var sand := launch(kind,-1.,28.)
	for i in 180: step(sand,.4,1.)
	var ride := launch(kind,3.,28.)
	for i in 300: step(ride,1.,.7 if i<120 else 0.)
	expect(absf(ride[1].spin.y)<.15,NAMES[kind]+" runs straight again")
	# Thrown broadside it stops skating at once.
	ride = launch(kind,3.,20.)
	var m = ride[1]
	m.basis = Basis(Vector3.UP,PI/2.+1.2)
	for i in 120: step(ride,.3)
	print("  %s turns %.0f degrees in 1.5 s on water, %.0f on sand. After 3 s it does %.1f m/s straight on, %.1f with a little stick and %.1f with all of it, and gets %.0f, %.0f and %.0f m far. Broadside it drops from 20 to %.1f m/s in 1 s"%(
		[NAMES[kind],rad_to_deg(turned),rad_to_deg(absf(course(sand[1])))]+paces+runs+[m.v.length()]))
	expect(turned>.04 and turned<.7*absf(course(sand[1])),NAMES[kind]+" steers weakly on water")
	expect(paces[1]<paces[0]-.8 and paces[2]<paces[1]-.6,NAMES[kind]+" pays for every turn with speed")
	expect(runs[1]<.96*runs[0] and runs[2]<.93*runs[1],NAMES[kind]+" does not get as far in a turn")
	expect(m.v.length()<14. and m.crash_count==0,NAMES[kind]+" does not skate sideways")

# Out of the water onto a beach with the stick held over. The tires bite as they do on dry
# clay and nothing slides on.
func ashore(kind: int):
	var ride := launch(kind,2.,28.)
	var m = ride[1]
	ride[0].Beach = 1./12.
	m.p.x = -10.
	var most := 0.
	var dry := 0
	for i in 720:
		step(ride,1.,1.)
		most = maxf(most,slide(m))
		if ride[0].base(m.p.x,m.p.z)>LEVEL: dry += 1
		if dry>180: break
	expect(dry>180 and most<.62 and m.crash_count==0,NAMES[kind]+" rides out onto the beach without a skid, %.2f rad"%most)

# Whoever comes down on the sea dives in, however fast, and the water keeps the fall: it does
# not throw anybody out again, takes most of the speed within a second and then swallows
# them. It carries on only from low down and flat.
func fall(kind: int):
	var hit := 0.
	for part in [[2.,14.],[2.,20.],[2.,28.],[2.,36.],[4.,20.],[4.,28.],[.25,28.]]:
		var ride := launch(kind,3.,part[1])
		var m = ride[1]
		m.p.y = LEVEL+m.com+part[0]
		m.grounded = false
		for w in m.wheels: w.compression = -w.sag
		var most := 0.
		var again := 0.
		var kept := 0.
		var wet := 0
		for i in 480:
			var was: float = m.v.y
			step(ride,1.)
			if part[0]==2. and part[1]==20.: hit = maxf(hit,1.+(m.v.y-was)/DT/9.81)
			var deep := -INF
			for w in m.wheels: deep = maxf(deep,LEVEL-(m.p+m.basis*(w.anchor+Vector3.UP*w.compression)).y+w.radius)
			if deep>0. or wet>0: wet += 1
			if deep>most:
				most = deep
				again = deep
			again = minf(again,deep)
			if wet==120: kept = pace(m)/part[1]
			if LEVEL-m.p.y>.5: break
		if part[0]<1.: expect(LEVEL-m.p.y<0. and kept>.75,NAMES[kind]+" skims on after a low flat landing and keeps %.0f %% of its speed"%(100.*kept))
		else: expect(again>.1 and kept<.5 and LEVEL-m.p.y>.5,NAMES[kind]+" dives in from %.0f m at %.0f m/s, but comes up to %.2f m deep and keeps %.0f %% of its speed"%[part[0],part[1],again,100.*kept])
	print("  %s comes down on the sea from 2 m with %.1f g"%[NAMES[kind],hit])
	expect(hit>2. and hit<7.5,NAMES[kind]+" lands softly on water, %.1f g"%hit)

# Shallow water on firm wet sand, flat out. A thin sheet is thrown aside and leaves the tires on
# the ground, so 5 cm cost next to nothing. From there on every depth has a pace of its own.
func shallow(kind: int):
	var paces := []
	var starts := []
	var bends := []
	for depth in [0.,.05,.12,.25,.4]:
		var ride := launch(kind,depth,15.)
		ride[0].Clay = 0.
		for i in 960: step(ride,1.)
		paces.append(pace(ride[1]))
	for depth in [0.,.05]:
		var ride := launch(kind,depth,0.)
		ride[0].Clay = 0.
		for i in 120: step(ride,1.)
		starts.append(pace(ride[1]))
	for depth in [0.,.12]:
		var ride := launch(kind,depth,14.)
		ride[0].Clay = 0.
		for i in 150: step(ride,clampf(.3+.5*(14.-pace(ride[1])),0.,1.),.5)
		bends.append(absf(course(ride[1])))
	print("  %s does %.1f m/s on damp sand, %.1f in 5 cm, %.1f in 12, %.1f in 25 and %.1f in 40. A stand and 1 s of gas give %.1f and %.1f in 5 cm. It turns %.2f rad and %.2f in 12 cm"%(
		[NAMES[kind]]+paces+starts+bends))
	expect(starts[1]>.95*starts[0],NAMES[kind]+" starts in 5 cm as on damp sand")
	expect(paces[1]>.9*paces[0],NAMES[kind]+" hardly notices 5 cm")
	expect(paces[2]>22. and paces[2]<.93*paces[1],NAMES[kind]+" crosses 12 cm at speed, but not for nothing")
	expect(paces[3]>10. and paces[3]<(30. if kind==5 else 19.),NAMES[kind]+" plows through 25 cm")
	expect(paces[4]>6. and paces[4]<(16. if kind==5 else 13.),NAMES[kind]+" wades through 40 cm")
	expect(bends[1]>.5*bends[0],NAMES[kind]+" keeps its tires on the ground and steers in 12 cm")

# From the sand into the deep. Held at 12 m/s, every 5 cm more add some drag and take some
# weight off the bed, and no depth does it all at once or brakes much harder than the
# deeper water behind it. So nobody gets a blow on the way down a beach.
func enter(kind: int):
	var drags := []
	var shares := []
	for i in 17:
		var ride := launch(kind,.05*i,12.)
		var m = ride[1]
		ride[0].Clay = 0.
		m.clutch_pressed = true
		drags.append(0.)
		shares.append(0.)
		for k in 120:
			step(ride,0.)
			if k>=60:
				drags[i] += (12.-m.v.x)/DT/9.81/60.
				shares[i] += m.physics.Buoyed/60.
			m.v.x = 12.
			for w in m.wheels: w.speed = 12./w.radius
	var brake := 0.
	var lift := 0.
	var bump := 0.
	for i in range(1,17):
		brake = maxf(brake,drags[i]-drags[i-1])
		lift = maxf(lift,shares[i]-shares[i-1])
		bump = maxf(bump,drags.slice(0,i).max()-drags[i])
	var loss := 0.
	var climb := 0.
	var falls := 0
	for speed in [10.,20.]:
		var ride := launch(kind,-.5,speed)
		var m = ride[1]
		ride[0].Clay = 0.
		ride[0].Beach = -1./12.
		var was := []
		var deep := 0.
		while deep<1.2 and m.crash_count==0:
			step(ride,1.)
			deep = LEVEL-ride[0].base(m.p.x,m.p.z)
			if deep<0.: continue
			was.append(pace(m))
			climb = maxf(climb,m.v.y)
			if was.size()>12: loss = maxf(loss,(was[-13]-was[-1])/.1/9.81)
		falls += m.crash_count
	print("  %s takes at most %.2f g more drag and %.0f %% more of its weight on the water with 5 cm of depth, and at 12 m/s the shallow brakes %.2f g harder than the deep. Down a beach it brakes with %.1f g and comes up at %.1f m/s"%[NAMES[kind],brake,100.*lift,bump,loss,climb])
	expect(brake<.4 and lift<.3,NAMES[kind]+" goes from the ground to the water without a step")
	expect(bump<.55,NAMES[kind]+" meets no wall before the deep")
	expect(falls==0 and loss<3. and climb<1.3,NAMES[kind]+" rides from the beach into the sea without a blow")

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
	expect(speeds[0]>4.5 and speeds[1]>2.5 and speeds[1]<(8. if kind<5 else 11.5),NAMES[kind]+" drives through deep water")
	expect(turned>.5,NAMES[kind]+" steers while wading")
	# The bars work in the shallow nearly as they do on wet ground.
	var bends := []
	for depth in [-1.,.2]:
		ride = launch(kind,depth,6.)
		for i in 120: step(ride,clampf(.3+.5*(6.-pace(ride[1])),0.,1.),.5)
		bends.append(absf(course(ride[1])))
	expect(bends[1]>.45*bends[0],NAMES[kind]+" keeps its steering in the shallow, %.2f of %.2f rad"%[bends[1],bends[0]])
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
# how high it is thrown and the jet. The most of any tire or frame.
func splash(kind: int, depth: float, speed: float, gas: float, seconds := 1.) -> Array:
	var ride := launch(kind,depth,speed,PADDLES)
	for i in int(seconds/DT): step(ride,gas)
	var most := [0.,0.,0.,0.,0.,0.,0.]
	for row in Wake.new().Splashes(ride[1]):
		for i in most.size(): most[i] = maxf(most[i],row[i])
	return most

func wake(kind: int):
	var fast := splash(kind,3.,30.,1.)
	var plow := splash(kind,3.,8.,1.,.6)
	var coast := splash(kind,3.,30.,0.,.3)
	var walk := splash(kind,.25,2.,.1,.4)
	print("  %s raises %.0f cm and throws %.1f m/s wide when it skims, %.0f cm and %.1f when it plows, jet %.2f"%[
		NAMES[kind],fast[0]*100.,fast[4],plow[0]*100.,plow[4],fast[6]])
	expect(plow[0]>1.3*fast[0] and plow[1]>1.3*fast[1],NAMES[kind]+" piles up more water while it plows")
	expect(fast[4]>1.6*plow[4] and fast[4]>1.3*fast[5],NAMES[kind]+" throws flat and wide once it skims")
	expect(fast[6]>.25 and coast[6]<.05,NAMES[kind]+" trails a rooster tail only under power")
	expect(walk[0]<.4*plow[0] and walk[3]<.45*plow[3],NAMES[kind]+" barely stirs the water at a walk")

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
	# The tread sheds what it carries for a tenth of a second. Then the last drops fly for two.
	for i in 130: spray.Sync(m.physics,m.sand.soil,m.sand.revision,2.*DT,false)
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

# Flat out on the bottom, with the engine under and with the rider's head under too. It
# creeps on, and its nose stays down.
func drown(kind: int):
	var high := 0.
	var paces := []
	for depth in [1.3,3.]:
		var ride := launch(kind,depth,0.)
		var m = ride[1]
		for i in 840:
			step(ride,1.)
			if i>120: high = maxf(high,m.basis.z.y)
		paces.append(pace(m))
		expect(m.crash_count==0,NAMES[kind]+" stays on its wheels under %.1f m of water"%depth)
	print("  %s creeps at %.1f and %.1f m/s under 1.3 and 3 m of water and lifts its nose by %.2f"%[NAMES[kind],paces[0],paces[1],high])
	expect(high<.45 and paces.min()>.8 and paces[1]<3.,NAMES[kind]+" creeps along the bottom")

func sea(kind: int):
	var out = Island.new().PutToSea(kind,200.,30.,1.,0.,10.,false,PADDLES,LULL)
	print("  %s rides %.0f m out over the swell in %.1f s, then %s"%[NAMES[kind],out.distance,out.time,"sinks" if out.lost else "is still afloat"])
	expect(out.distance>65. and out.falls==0,NAMES[kind]+" skims out through a lull")
	expect(not out.lost or out.speed<9.,NAMES[kind]+" returns to shore only after sinking")
	var idle = Island.new().PutToSea(kind,-300.,16.,0.,0.,10.,false,0,0.)
	expect(idle.lost and idle.speed<7. and idle.distance<70.,NAMES[kind]+" sinks when it runs out of speed")

# Flat out from the sand of Long Beach at eight moments of a set. The big waves let
# nobody through, and the lull behind them takes everybody well out before they sink.
func breakers(kind: int):
	var good := 0
	for k in 8:
		var out = Island.new().PutToSea(kind,200.,22.,1.,0.,9.,false,PADDLES,10.*k)
		good += int(out.falls==0 and out.distance>60.)
	print("  %s gets out through the big sets at %d moments of 8"%[NAMES[kind],good])
	expect(good>=1 and good<=4,NAMES[kind]+" has to time a run through the sets")

func run():
	for kind in 6:
		rise(kind)
		hold(kind)
		settle(kind)
		slope(kind)
		steer(kind)
		ashore(kind)
		fall(kind)
		shallow(kind)
		enter(kind)
		wade(kind)
		drown(kind)
		wake(kind)
		thrown(kind)
		plunge(kind)
		sea(kind)
		breakers(kind)
		await process_frame
	print("Water: %d checks, %d failures"%[checks,failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self,1 if failures else 0)
