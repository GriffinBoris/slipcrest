extends SceneTree
# The swell on two plain beaches that no map knows, then around the island. Physics,
# picture and sound read this one function, so its numbers are the waves.
const Lab = preload("res://tests/IslandFixture.cs")
const WAVE := 10.
const SET := 80.
const STEP := .125
const GENTLE := 1./30.
const REEF := 1./8.
var lab := Lab.new()
var checks := 0
var failures := 0


func _initialize():
	for height in [.25,1.,3.5]: beach(height)
	curl()
	push()
	still()
	coast()
	print("Swell: %d checks, %d failures" % [checks,failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self,1 if failures else 0)


func expect(ok: bool, label: String):
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ",label)


# Trough to crest of every wave that passes in two sets, the lowest level and the
# most white water.
func gauge(run: float, depth: float, slope: float, height: float) -> Array:
	var waves := []
	var low := INF
	var white := 0.
	for wave in int(2.*SET/WAVE):
		var a := INF
		var b := -INF
		for i in int(WAVE/STEP):
			var s: Vector3 = lab.Wave(run,40.,depth,slope,height,wave*WAVE+i*STEP)
			a = minf(a,s.x)
			b = maxf(b,s.x)
			white = maxf(white,s.y)
		waves.append(b-a)
		low = minf(low,a)
	waves.sort()
	return [waves[-1],waves[0],low,white]


# A beach that falls one metre in thirty.
func beach(height: float):
	var most := 0.
	var bar := 0.
	for depth in [.3,.6,1.,1.5,2.,3.,4.,5.,6.,8.]:
		var g := gauge(depth/GENTLE,depth,GENTLE,height)
		if g[0]>most:
			most = g[0]
			bar = depth
		expect(g[2]>-depth,"%.1f m sets leave water on %.1f m of depth"%[height,depth])
		if depth*.78>height*1.5: expect(g[3]<.12,"%.1f m sets do not break in %.1f m"%[height,depth])
		if depth*.78<height*.6: expect(g[3]>.6,"%.1f m sets are white in %.1f m"%[height,depth])
	var deep := gauge(600.,20.,GENTLE,height)
	var lull: float = gauge(bar/GENTLE,bar,GENTLE,height)[1]
	var climb := 0.
	for i in 1200:
		for up in range(1,60):
			if lab.Wave(-up*.5,40.,-up*.5*GENTLE,GENTLE,height,i*.1).x>up*.5*GENTLE: climb = maxf(climb,up*.5)
	print("  %.2f m sets: up to %.2f m in %.1f m of water, %.2f m in a lull, %.2f m outside, runs %.1f m up the sand"%[
		height,most,bar,lull,deep[0],climb])
	expect(most>.95*height and most<1.25*height+.2,"%.1f m sets are as high as they say"%height)
	expect(deep[0]>.35*height and deep[0]<most,"%.1f m sets come in as long low swell"%height)
	expect(lull<.35*most+.08,"%.1f m sets leave a lull to ride out in"%height)
	expect(climb>1. and climb<20.,"%.1f m sets run up the sand and stop"%height)


# What a coast throws in two sets: how many lips, the thickest and the highest.
func lips(slope: float, height: float) -> Array:
	var most := Vector2.ZERO
	var count := 0
	var hung := false
	for i in int(2.*SET/STEP):
		var here := false
		for k in range(1,60):
			var depth := k*.2
			var lip: Vector4 = lab.Hang(depth/slope,40.,depth,slope,height,i*STEP)
			if lip.x<=.02: continue
			here = true
			most = most.max(Vector2(lip.x,lip.y))
			expect(lip.y<1.05*height and lip.x<.2*height and lip.z>3. and lip.z<25. and lip.w>=0.,"a lip of the size of its wave")
		if here and not hung: count += 1
		hung = here
	return [count,most.x,most.y]


# A wave crumbles over a gentle bed and throws its crest over a steep one, and no
# small one ever does.
func curl():
	var flat := lips(GENTLE,3.5)
	var small := lips(REEF,1.)
	var medium := lips(REEF,3.5)
	var large := lips(REEF,6.)
	print("  lips on a reef in two sets: %d of %.1f m waves, %d of %.1f m, thickest %.2f and %.2f m"%[medium[0],3.5,large[0],6.,medium[1],large[1]])
	expect(flat[0]==0,"a gentle beach throws no lip")
	expect(small[0]==0,"small waves throw no lip")
	expect(medium[0]>=5 and large[0]>=5,"big waves curl over a reef")
	expect(large[1]>1.4*medium[1] and large[2]>1.4*medium[2],"a bigger wave throws more water from higher up")


# White water runs ashore and the trough drains back.
func push():
	for height in [1.,3.5]:
		var out := 0.
		var into := 0.
		for i in int(SET/STEP):
			var s: Vector3 = lab.Wave(.4*height/GENTLE,40.,.4*height,GENTLE,height,i*STEP)
			if s.y>.8: into = maxf(into,s.z)
			out = minf(out,s.z)
		print("  %.1f m sets push %.1f m/s ashore and drain at %.1f"%[height,into,-out])
		expect(into>(3. if height>2. else 1.) and into<11.,"%.1f m white water carries ashore"%height)
		expect(out<-.4 and -out<into,"%.1f m sets drain back more slowly"%height)


# No jumps in time or place, and the same sea a day of the sky later.
func still():
	for slope in [GENTLE,REEF]:
		var jump := 0.
		var tear := 0.
		for k in 4000:
			var depth := -.4+fmod(k*.0731,10.)
			var side := fmod(k*13.7,900.)-450.
			var t := fmod(k*1.77,700.)
			var here: Vector3 = lab.Wave(depth/slope,side,depth,slope,4.,t)
			jump = maxf(jump,absf(here.x-lab.Wave(depth/slope,side,depth,slope,4.,t+1./120.).x))
			tear = maxf(tear,absf(here.x-lab.Wave(depth/slope+.02,side+.02,depth+.02*slope,slope,4.,t).x))
			if k%40==0: expect(here.is_equal_approx(lab.Wave(depth/slope,side,depth,slope,4.,t+720.)),"swell repeats with the sky")
		expect(jump<.2 and tear<.06,"swell without steps, %.3f m a tick, %.3f m in 2 cm"%[jump,tear])
	expect(lab.Wave(100.,0.,3.,GENTLE,0.,5.)==Vector3.ZERO,"no swell, no waves")


# The highest crest over the tide between the beach and the open sea, and how many
# waves throw a lip on the way in.
func surf(near: Vector2) -> Vector2:
	var most := 0.
	var last := -9.
	var count := 0
	for i in int(2.*SET/.25):
		var t := i*.25
		var hung := false
		for off in range(-240,-9,6):
			var p: Vector2 = lab.Offing(near,off) if i==0 else places[off]
			places[off] = p
			most = maxf(most,lab.SeaLevel(p,t)-lab.Tide(t))
			hung = hung or lab.Lip(p,t).y>.06
		if hung and t-last>2.: count += 1
		if hung: last = t
	return Vector2(most,count)

var places := {}

# The survey says how much of the swell arrives. The rest follows from the bed.
func coast():
	var spots := {
		"Blackreach": [Vector2(-2280.,1560.),3.5,6.,8], "the western cliffs": [Vector2(-2520.,-640.),3.,6.,8],
		"a bar off Long Beach": [Vector2(2896.,910.),3.,5.5,6], "Long Beach": [Vector2(2992.,-60.),1.6,3.5,2],
		"the crater lagoon": [Vector2(-1500.,300.),.01,.4,0], "Heron Flats": [Vector2(-120.,-1140.),.01,.4,0]}
	for spot in spots:
		var wants: Array = spots[spot]
		var got := surf(wants[0])
		print("  crests up to %.2f m over the tide at %s, %d curl in %d s"%[got.x,spot,got.y,2.*SET])
		expect(got.x>wants[1] and got.x<wants[2],"%.2f m crests at %s"%[got.x,spot])
		expect(got.y>=wants[3] if wants[3]>0 else got.y==0.,"%d curls at %s"%[got.y,spot])
	for calm in [Vector2(1275.,-548.),Vector2(-880.,-150.)]:
		expect(lab.Level(calm,3.)==lab.Level(calm,9.),"no swell in the lake or the river, %s"%calm)
