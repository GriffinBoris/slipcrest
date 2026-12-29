extends SceneTree

static var spec = preload("res://tests/RideFixtures.cs").new()
static var SandApi = load("res://src/simulation/terrain/Sand.cs")
const Sand = preload("res://src/simulation/terrain/Sand.cs")
const DT := 1. / 120.
var checks := 0
var failures := 0


const Face = preload("res://tests/fixtures/SandMotionFace.cs")


func expect(ok: bool, message: String):
	checks += 1
	if not ok:
		printerr("FAIL ", message)
		failures += 1


func _initialize():
	run.call_deferred()


func run():
	drifts()
	cascade()
	weather()
	nearby()
	dust()
	print("Sand motion: %d checks, %d failures" % [checks, failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)


func drifts():
	var s = SandApi.Create(241)
	var deepest := 0.
	var firmest := 1.
	var slope := 0.
	for i in 1440:
		var x := 205. + i * .38
		var z := -851. + i * .53
		var zone = s.drift(x, z)
		if zone > .87:
			deepest = maxf(deepest, s.looseness(x, z))
		if zone < -.87:
			firmest = minf(firmest, s.looseness(x, z))
		slope = maxf(slope, absf(zone - s.drift(x + .2, z)))
	expect(deepest > .92 and firmest < .19, "loose ribbons alternate with firm crust")
	expect(slope < .105, "softness is coherent across a tire")
	expect(s.drift(6., 188.) == 0., "training line remains stable")
	expect(is_equal_approx(s.drift(-481., 721.), s.drift(-481. + spec.SandPeriod, 721.)), "seam")
	var initial = s.drift(-551., 920.)
	s.reseed(103)
	expect(absf(s.drift(-551., 920.) - initial) > .02, "seed changes footing")


func cut(s: Sand, x: float, z: float, loose: float):
	var p := Vector3(x, s.height(x, z), z)
	s.imprint(
		p, p - Vector3.RIGHT * .2, .22, 1.25, 3., DT, 1., .33, 15., Vector2.RIGHT, 0., 0., loose
	)


func volume(s: Sand) -> float:
	var total = s.tossed
	for tile in s.tiles.values():
		for depth in tile.get_data().to_float32_array():
			total += depth
	return total * spec.SandPitch * spec.SandPitch


func cascade():
	var s := Face.new()
	for tick in 120:
		s.settle(DT)
	expect(s.tiles.is_empty() and s.slides.is_empty(), "undisturbed face remains stable")
	cut(s, 2.51, 2.48, .08)
	expect(s.slides.is_empty(), "firm crust resists release")
	s.reseed(0)
	cut(s, 2.51, 2.48, .95)
	expect(s.slides.size() == 1, "crossing a loose face releases a front")
	var before := Vector2(2.51, 2.48)
	var advance := 0.
	var crest := 0.
	for tick in 360:
		s.settle(DT)
		if not s.slides.is_empty():
			var front: Vector2 = s.slides[0].position
			advance = maxf(advance, front.y - before.y)
			if advance > .5:
				crest = maxf(crest, s.offset(front.x, front.y))
	print("  Slough distance ", advance, " m, moving lip ", crest, " m")
	expect(
		advance > 1. and crest > .001, "downhill grains change terrain beyond the wheel footprint"
	)
	expect(s.slides.is_empty() and s.slid > .0001, "cascade runs out")
	expect(absf(volume(s)) < .000001, "cascade conserves volume")
	s.reseed(0)
	s.grade = 0.
	cut(s, 2.51, 2.48, .95)
	expect(s.slides.is_empty() and s.slid == 0., "level sand has no downhill acceleration")


func relief(s: Sand) -> float:
	var measure := 0.
	for tile in s.tiles.values():
		for h in tile.get_data().to_float32_array():
			measure += h * h
	return sqrt(measure)


func weather():
	var s := Face.new()
	s.grade = 0.
	for i in 16:
		cut(s, .88 + i * .2, 4.91, .89)
	for tick in 600:
		s.settle(DT)
	var fresh := relief(s)
	for tick in 1200:
		s.settle(DT)
	expect(fresh > 0. and fresh == relief(s) and s.blown == 0., "fresh tread remains crisp")
	s.resume_wind()
	for tick in 120 * 72:
		s.settle(DT)
	var mid := relief(s)
	var shift = s.blown
	for tick in 120:
		s.settle(0.)
	expect(mid == relief(s) and s.blown == shift, "paused wind does not edit ground")
	for tick in 120 * 90:
		s.settle(DT)
	var old := relief(s)
	print("  Cross-seam relief ", fresh, " -> ", mid, " -> ", old)
	expect(mid < fresh * .95 and old < mid * .93, "wind progressively softens old tracks")
	expect(old > fresh * .08 and s.blown > .0001, "old tracks persist through multiple gusts")
	expect(absf(volume(s)) < .000001, "cross-seam redistribution conserves sand")
	s.reseed(0)
	expect(s.blown == 0. and s.soil.ResidentCount == 0, "new seed clears the wind index")


func nearby():
	var s := Face.new()
	s.grade = 0.
	var first := Vector2i.ZERO
	var second := Vector2i(21, 15)
	for i in 128:
		s.get_tile(Vector2i(i, 100))
	s.get_tile(first)
	s.get_tile(second)
	s.resume_wind()
	var factory = load("res://src/simulation/vehicles/Machine.cs")
	var observers := [factory.Create(s), factory.Create(s)]
	observers[0].p = Vector3(2., 0., 2.)
	observers[1].p = Vector3(106., 0., 76.)
	for tick in 120 * 19:
		s.settle(DT)
		s.wind_near(observers)
	expect(s.soil.WindState()[-2][2] == 0, "reloaded patches respect the initial hold")
	for tick in 120 * 6:
		s.settle(DT)
		s.wind_near(observers)
	expect(s.soil.WindState()[-2][2] > 10, "nearby tracks receive extra erosion visits")
	expect(s.soil.WindState()[-1][2] > 10, "second player has the same erosion budget")


func dust():
	var s := Face.new()
	var view := preload("res://src/rendering/effects/SandPlumes.cs").new()
	root.add_child(view)
	var observer = load("res://src/simulation/vehicles/Machine.cs").Create(s)
	observer.p = Vector3(2., 0., 2.)
	var watchers := [observer]
	cut(s, 2.5, 2.5, .98)
	for tick in 60:
		s.settle(DT)
		if tick % 4 == 3:
			view.sync(s, watchers, 4. * DT)
	var active = view.pulses.size()
	expect(active > 0 and active <= spec.SandPlumesCap, "dust comes from the active front")
	var quantity := volume(s)
	view.sync(s, watchers, DT)
	expect(view.pulses.size() == active, "repeated view does not emit twice")
	expect(quantity == volume(s), "visual grains never duplicate deposited volume")
	view.clear()
	expect(view.pulses.is_empty() and view.grit.visible_instance_count == 0, "clear old effects")
	for tick in 120:
		s.settle(DT)
		observer.p = Vector3(0., 0., 80.)
		view.sync(s, watchers, DT)
	expect(view.pulses.is_empty(), "distant slope does not emit")
	view.free()
