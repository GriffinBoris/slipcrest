extends SceneTree
# What the waves and the geyser of the island do to all six machines. Every fall comes
# from the force of the water, so the numbers move with the bed, the waves and the hulls.
const Lab = preload("res://tests/IslandFixture.cs")
const NAMES := ["MX","ATV","rail","twin","UTV","truck"]
const OPEN := [0,1,3]     # Machines without a cage
const LEAD := .5
var lab := Lab.new()
var checks := 0
var failures := 0


func _initialize():
	var bay := waves(Vector2(-1406.,-1906.),4.,60.,.8)
	var bar := waves(Vector2(2896.,910.),140.,200.,3.6)
	for kind in 6: small(kind,bay)
	var thrown := 0
	var met := 0
	for kind in 6:
		var falls := large(kind,bar)
		if kind in OPEN:
			thrown += falls
			met += 2*bar.events.size()
		early(kind,bar)
	expect(thrown>.6*met,"a big wave usually throws an open machine, %d of %d"%[thrown,met])
	var once: Dictionary = meet(1,bar,0,bar.side)
	var again: Dictionary = meet(1,bar,0,bar.side)
	expect(once.at==again.at and once.fell==again.fell,"the same wave does the same to everybody")
	geyser()
	cataract()
	print("Surf ride: %d checks, %d failures" % [checks,failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self,1 if failures else 0)


func expect(ok: bool, label: String):
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ",label)


# Times and places where waves of about this height break on the way in from a shore.
func waves(near: Vector2, from: float, to: float, want: float) -> Dictionary:
	var shore: Vector2 = lab.Offing(near,0.)
	var out: Vector2 = (lab.Offing(shore,-40.)-shore).normalized()
	var events := []
	var high := 0.
	var t := 20.
	while t<700. and events.size()<6:
		var found := false
		var r := from
		while r<to and not found:
			var p := shore+out*r
			if lab.Lip(p,t).y>.045*want or (want<1.3 and lab.Spill(p,t)>.8):
				var top := -9.
				for k in 24: top = maxf(top,lab.SeaLevel(p+out*(k*.5-2.),t)-lab.Tide(t))
				if absf(top-want)<.18*want:
					events.append([p,t])
					high += top
					found = true
			r += 2.
		t += 8. if found else .3
	print("%d waves with crests of %.1f m"%[events.size(),high/maxf(1.,events.size())])
	expect(events.size()>=4,"waves of %.1f m come in"%want)
	return {"events":events,"out":out,"side":Vector2(-out.y,out.x)}


func meet(kind: int, coast: Dictionary, wave: int, course: Vector2, speed := 16., gas := .6, lead := LEAD, ahead := 0., seconds := 4.) -> Dictionary:
	var event: Array = coast.events[wave]
	return lab.Meet(kind,event[0]+coast.out*ahead-course*speed*lead,course,speed,gas,event[1]-lead-ahead*.095,seconds,false)


# A metre of white water rocks a machine and never unseats anybody. Who rides on out
# to sea sinks soon after, and that is no work of the wave.
func small(kind: int, bay: Dictionary):
	var falls := 0
	var up := 1.
	for wave in bay.events.size():
		for course in [bay.side,-bay.side,bay.out]:
			var m := meet(kind,bay,wave,course,18.,.6,LEAD,0.,3.)
			falls += int(m.fell>=0.)
			up = minf(up,m.up)
			expect(m.finite,NAMES[kind]+" stays in one piece")
	print("  %s in small waves: %d falls, leans to %.2f"%[NAMES[kind],falls,up])
	expect(falls==0 and up>.2,NAMES[kind]+" rides through small waves")


# Caught along the crest under a lip that comes down.
func large(kind: int, bar: Dictionary) -> int:
	var falls := 0
	var rolled := 0
	var least := INF
	var up := 1.
	for wave in bar.events.size():
		for course in [bar.side,-bar.side]:
			var m := meet(kind,bar,wave,course)
			falls += int(m.fell>=0.)
			rolled += int(m.up<.1)
			least = minf(least,m.ashore)
			up = minf(up,m.up)
	print("  %s under big waves: %d falls, %d rolls in %d, leans to %.2f, carried at least %.0f m ashore"%[NAMES[kind],falls,rolled,2*bar.events.size(),up,least])
	expect(least>4.,NAMES[kind]+" is carried ashore by a big wave")
	return falls


# Whoever meets the same wave flat out before it breaks goes up its face and off the top.
func early(kind: int, bar: Dictionary):
	var flew := 0
	var stayed := 0
	var most := 0.
	for wave in bar.events.size():
		var m := meet(kind,bar,wave,bar.out,30.,1.,1.2,60.)
		flew += int(m.air>.5)
		stayed += int(m.fell<0.)
		most = maxf(most,m.rise)
	print("  %s over the top early: %d jumps, stays on in %d of %d, up to %.1f m over the tide"%[NAMES[kind],flew,stayed,bar.events.size(),most])
	expect(flew>=bar.events.size()/3 and most>2. and most<10.,NAMES[kind]+" jumps off the face of a big wave")
	expect(stayed>=bar.events.size()/2,NAMES[kind]+" can stay on over the top")


# The great geyser rests, spits twice and then breaks out. Who stands on it is thrown up
# by its water, a light machine higher than a heavy one, and comes down again.
# The river falls 23 m. Its water pushes down whoever is under it, and one can jump after it.
func cataract():
	var under: Vector4 = lab.Jet(Vector3(-776.6,79.,-276.3),50.)
	expect(under.y<-19. and under.w>.003,"the fall comes down at %.0f m/s, %.4f of it water"%[-under.y,under.w])
	expect(lab.Jet(Vector3(-776.6,79.,-276.3),50.)==under and lab.Jet(Vector3(-776.6,79.,-276.3),50.7)!=under,"its surges follow the clock")
	expect(lab.Jet(Vector3(-783.,79.,-271.5),50.).w<.0001 and lab.Jet(Vector3(-770.,79.,-281.),50.).w<.0001,"behind it and before it the air is dry")
	expect(lab.Jet(Vector3(-786.,80.,-291.3),50.).w>.0001,"a veil hangs over the mouth of the cave")
	for kind in 6:
		var ride: Dictionary = lab.Meet(kind,Vector2(-793.,-257.5),Vector2(.55,-.835),8.,.4,50.,9.,false)
		var last: Vector3 = ride.at
		print("  %s jumps off the fall: %.1f s in the air, then at %.0f, %.1f, %.0f"%[NAMES[kind],ride.air,last.x,last.y,last.z])
		expect(ride.finite and last.y<79. and last.x>-782. and last.x<-745.,NAMES[kind]+" lands in the pool")


func geyser():
	var great: Array = lab.Vents()[0]
	var vent: Vector2 = great[0]
	var start: float = great[3]+great[2]
	var ground: float = lab.Height(vent)
	var low := Vector3(vent.x,ground+.6,vent.y)
	var spurts := []
	var runs := false
	for k in range(-1400,300):
		var push: bool = lab.Jet(low,start+k*.1).w>0.
		if push and not runs: spurts.append(k*.1)
		runs = push
	print("  the great geyser runs from %s s"%[spurts])
	expect(spurts.size()==3 and spurts[0]<-5. and spurts[1]<-2. and absf(spurts[2])<.6,"two spurts warn of the outbreak")
	var high := 0.
	for k in 80:
		while lab.Jet(low+Vector3(0.,high,0.),start+k*.1).w>0.: high += .5
	expect(absf(high-lab.Outbreak(start).x)<2.,"the column stands %.0f m high"%high)
	# One outbreak is not like the next, and every clock knows which is which.
	var best := 0.
	var least := 99.
	for k in 12:
		var one: Vector2 = lab.Outbreak(great[3]+great[2]*k)
		var next: Vector2 = lab.Outbreak(great[3]+great[2]*(k+1))
		expect(one.distance_to(next)>1. and one.y>8. and one.y<23.,"outbreak %d stands %.0f m high for %.0f s"%[k,one.x,one.y])
		least = minf(least,one.x)
		if one.x>best:
			best = one.x
			start = great[3]+great[2]*k
	expect(best>22. and best<=great[1] and least<18.,"they reach from %.0f to %.0f m"%[least,best])
	expect(lab.Jet(low,start+5.)==lab.Jet(low,start+5.) and lab.Jet(low,start+5.)!=lab.Jet(low,start+5.+great[2]),"each has a push of its own")
	var tops := []
	for kind in 6:
		var rest: Dictionary = lab.Meet(kind,vent,Vector2(1.,0.),0.,0.,start-60.,3.,false)
		var ride: Dictionary = lab.Meet(kind,vent,Vector2(1.,0.),0.,0.,start-1.,22.,false)
		var top: float = ride.rise+lab.Tide(start)-ground
		var last: Vector3 = ride.at
		var over: float = last.y-lab.Height(Vector2(last.x,last.z))
		print("  %s on the geyser: up to %.1f m, %.1f s in the air"%[NAMES[kind],top,ride.air])
		expect(rest.rise+lab.Tide(start)-ground<1.6 and rest.fell<0.,NAMES[kind]+" stands still over the vent at rest")
		expect(top>(3. if kind==5 else 5.) and top<20.,NAMES[kind]+" is thrown up by the outbreak")
		expect(ride.finite and over<2.5,NAMES[kind]+" comes down again")
		tops.append(top)
	expect(tops[5]<tops[0],"the truck rises less than the dirt bike")
