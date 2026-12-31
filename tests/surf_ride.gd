extends SceneTree
# What the waves of the island do to all six machines, and to the dirt bike with
# the new driving. Every fall comes from the force of the water, so the numbers
# move with the bed, the waves and the hulls.
const Lab = preload("res://tests/IslandFixture.cs")
const NAMES := ["MX","ATV","rail","twin","UTV","truck","new MX"]
const OPEN := [0,1,3,6]     # Machines without a cage
const LEAD := .5
var lab := Lab.new()
var checks := 0
var failures := 0


func _initialize():
	var bay := waves(Vector2(-1406.,-1906.),4.,60.,.8)
	var bar := waves(Vector2(2340.,910.),180.,240.,3.6)
	for kind in 7: small(kind,bay)
	var thrown := 0
	var met := 0
	for kind in 7:
		var falls := large(kind,bar)
		if kind in OPEN:
			thrown += falls
			met += 2*bar.events.size()
		early(kind,bar)
	expect(thrown>.6*met,"a big wave usually throws an open machine, %d of %d"%[thrown,met])
	var once: Dictionary = meet(1,bar,0,bar.side)
	var again: Dictionary = meet(1,bar,0,bar.side)
	expect(once.at==again.at and once.fell==again.fell,"the same wave does the same to everybody")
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
	return lab.Meet(kind%6,event[0]+coast.out*ahead-course*speed*lead,course,speed,gas,event[1]-lead-ahead*.095,seconds,false,kind<6)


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
