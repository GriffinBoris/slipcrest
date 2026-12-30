extends SceneTree
# The swell on a plain beach that no map knows, then around the island. Physics,
# picture and sound read this one function, so its numbers are the waves.
const Lab = preload("res://tests/IslandFixture.cs")
const SET := 72.
const STEP := .125
var lab := Lab.new()
var checks := 0
var failures := 0


func _initialize():
	for height in [.25,1.6,2.2]: beach(height)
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
func gauge(run: float, depth: float, height: float) -> Array:
	var waves := []
	var low := INF
	var white := 0.
	for wave in 16:
		var a := INF
		var b := -INF
		for i in 72:
			var s: Vector2 = lab.Wave(run,40.,depth,height,wave*9.+i*STEP)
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
	for depth in [.3,.6,1.,1.5,2.,2.5,3.,4.,6.]:
		var g := gauge(depth*30.,depth,height)
		if g[0]>most:
			most = g[0]
			bar = depth
		expect(g[2]>-depth,"%.1f m sets leave water on %.1f m of depth"%[height,depth])
		if depth*.78>height*1.5: expect(g[3]<.12,"%.1f m sets do not break in %.1f m"%[height,depth])
		if depth*.78<height*.6: expect(g[3]>.6,"%.1f m sets are white in %.1f m"%[height,depth])
	var deep := gauge(600.,20.,height)
	var climb := 0.
	for i in 1200:
		for up in range(1,30):
			if lab.Wave(-up*.5,40.,-up/60.,height,i*.1).x>up/60.: climb = maxf(climb,up*.5)
	print("  %.2f m sets: up to %.2f m in %.1f m of water, %.2f m in a lull, %.2f m outside, runs %.1f m up the sand"%[
		height,most,bar,gauge(bar*30.,bar,height)[1],deep[0],climb])
	expect(most>.95*height and most<1.25*height+.15,"%.1f m sets are as high as they say"%height)
	expect(deep[0]>.35*height and deep[0]<most,"%.1f m sets come in as long low swell"%height)
	expect(gauge(bar*30.,bar,height)[1]<.45*most+.05,"%.1f m sets leave a lull to ride out in"%height)
	expect(climb>1. and climb<14.,"%.1f m sets run up the sand and stop"%height)


# No jumps in time or place, and the same sea a day of the sky later.
func still():
	var jump := 0.
	var tear := 0.
	for k in 4000:
		var run := -12.+fmod(k*7.31,400.)
		var depth := run/30.
		var side := fmod(k*13.7,900.)-450.
		var t := fmod(k*1.77,700.)
		var here: Vector2 = lab.Wave(run,side,depth,2.4,t)
		jump = maxf(jump,absf(here.x-lab.Wave(run,side,depth,2.4,t+1./120.).x))
		tear = maxf(tear,absf(here.x-lab.Wave(run+.02,side+.02,depth+.02/30.,2.4,t).x))
		if k%40==0: expect(here.is_equal_approx(lab.Wave(run,side,depth,2.4,t+720.)),"swell repeats with the sky")
	expect(jump<.08 and tear<.04,"swell without steps, %.3f m a tick, %.3f m in 2 cm"%[jump,tear])
	expect(lab.Wave(100.,0.,3.,0.,5.)==Vector2.ZERO,"no swell, no waves")


# The highest wave of a set anywhere between the beach and the open sea.
func surf(near: Vector2) -> float:
	var most := 0.
	for off in range(-130,-9,6):
		var p: Vector2 = lab.Offing(near,off)
		var a := INF
		var b := -INF
		for i in int(SET/STEP):
			var level: float = lab.SeaLevel(p,i*STEP)-lab.Tide(i*STEP)
			a = minf(a,level)
			b = maxf(b,level)
		most = maxf(most,b-a)
	return most


# The survey says how much of the swell arrives. The rest follows from the bed.
func coast():
	var places := {
		"Blackreach": [Vector2(-2280.,1560.),2.,3.], "the western cliffs": [Vector2(-2520.,-640.),2.,3.],
		"a bar off Long Beach": [Vector2(2340.,910.),1.6,2.4], "Long Beach": [Vector2(2420.,-60.),.9,1.6],
		"the crater lagoon": [Vector2(-1500.,300.),.02,.2], "Heron Flats": [Vector2(-120.,-1140.),.02,.25]}
	for place in places:
		var most := surf(places[place][0])
		print("  %.2f m at %s"%[most,place])
		expect(most>places[place][1] and most<places[place][2],"%.2f m waves at %s"%[most,place])
	for calm in [Vector2(1275.,-548.),Vector2(-880.,-150.)]:
		expect(lab.Level(calm,3.)==lab.Level(calm,9.),"no swell in the lake or the river, %s"%calm)
