extends SceneTree
# The swell on a plain beach that no map knows, then on Kestrel Coast. Physics,
# picture and sound read this one function, so its numbers are the waves.
const Lab = preload("res://tests/CoastalFixture.cs")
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


# Rise and fall in one set at a place of the map.
func tide(p: Vector2) -> float:
	var a := INF
	var b := -INF
	for i in int(SET/STEP):
		var level: float = lab.Level(p,i*STEP)
		a = minf(a,level)
		b = maxf(b,level)
	return b-a


func coast():
	var most := {}
	for x in [60.,-1180.,-4400.]:
		most[x] = 0.
		for off in range(-120,-10,5): most[x] = maxf(most[x],tide(lab.Strand(x,off)))
	print("  Kestrel Beach %.2f m, below Whaleback Dunes %.2f m, elsewhere %.2f m"%[most[60.],most[-1180.],most[-4400.]])
	expect(most[60.]>1.5 and most[60.]<2.1,"real surf on Kestrel Beach")
	expect(most[-1180.]>2.2 and most[-1180.]<3.,"the biggest surf below Whaleback Dunes")
	expect(most[-4400.]>.6 and most[-4400.]<1.15,"an easy shore elsewhere")
	for calm in [Vector2(215.,-2350.),Vector2(0.,-2405.),Vector2(216.,-2200.)]:
		expect(tide(calm)<.06,"calm water at %s"%calm)
