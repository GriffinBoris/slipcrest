extends SceneTree

static var spec = preload("res://tests/RideFixtures.cs").new()
const Game = preload("res://src/main.tscn")
var checks := 0
var failures := 0


func expect(condition: bool, label: String):
	checks += 1
	if not condition:
		printerr("FAIL ", label)
		failures += 1


func _initialize():
	run.call_deferred()


# Keep the rider parked so this counts fixed work, independent of the
# number of new terrain pages crossed or the speed of the machine.
func steady_ticks(g):
	const HOLD := [[0., 0., 0., 0., 0., false]]
	var metrics := preload("res://tests/ManagedMetrics.cs").new()
	g.selection[0] = spec.MachineRail
	g.launch()
	for i in 150:
		g.advance(1./120., HOLD)
	var start: int = metrics.ThreadBytes
	for i in 150:
		g.advance(1./120., HOLD)
	var per_tick: int = (metrics.ThreadBytes - start) / 150
	expect(per_tick < 900, "parked ride allocated %d bytes per tick" % per_tick)
	g.garage()


# The hill over a tunnel has its own ground. Whoever is below stays there.
func tunnel(g):
	var way: PackedVector2Array = preload("res://tests/PassageFixture.cs").new().Way("lava", 0, 0., false)
	var at := way[way.size() / 2]
	g.launch()
	var m = g.riders[0]
	m.spawn(at, 0., -100.)
	var floor_y: float = m.p.y
	expect(g.sand.height(at.x, at.y) > floor_y + 20., "a hill above the bore")
	for i in 30:
		g.advance(1./120., [[0., 0., 0., 0., 0., false]])
	g.pause_ride()
	g.cursor = g.rows().find("Mark start")
	g.press(-2, "ok")
	g.pause_ride()
	g.cursor = g.rows().find("Swap vehicle")
	g.press(-2, "right")
	g.press(-2, "ok")
	expect(g.riders[0] != m and absf(g.riders[0].p.y - floor_y) < 1., "the new machine stays in the tunnel")
	m = g.riders[0]
	m.spawn(Vector2.ZERO)
	g.recover(0, true)
	expect(m.p.distance_to(Vector3(at.x, floor_y, at.y)) < 1.5, "a marked start in a tunnel")
	g.garage()
	g.site = spec.RideGameMarked
	g.launch()
	expect(absf(g.riders[0].p.y - floor_y) < 1., "a new ride from it")
	g.garage()
	# Older marks have no height.
	g.saved_marks = [g.saved_marks[0].slice(0, 2)]
	g.launch()
	expect(g.riders[0].p.y > floor_y + 20., "an older mark lies on open ground")
	g.garage()
	g.saved_marks = []
	g.site = spec.PlaceIds[0]


func run():
	var g = Game.instantiate()
	g.demo = true
	root.add_child(g)
	g.site = 0
	g.activity = spec.RideEventsFree
	steady_ticks(g)
	for layout in [0, 1, 2]:
		g.layout = layout
		g.launch()
		for slot in g.active:
			var old = g.riders[slot]
			var world = g.sand
			var partner = g.riders[1 - slot] if layout else null
			var label := "Swap vehicle" if layout == 0 else ("Swap P1" if slot == 0 else "Swap P2")
			var model: int = (old.kind + 1) % spec.RideGameRides.size()
			g.builds[slot][model][2] = 3
			g.pause_ride()
			g.cursor = g.rows().find(label)
			expect(g.cursor > 0, "free ride has a swap option")
			g.press(-2, "right")
			expect(g.value(label) == spec.RideGameRides[model] and g.riders[slot] == old, "preview only")
			g.press(-2, "back")
			expect(g.selection[slot] == old.kind, "cancel leaves the original")
			g.pause_ride()
			g.cursor = g.rows().find(label)
			g.press(-2, "right")
			g.press(-2, "ok")
			var m = g.riders[slot]
			expect(g.mode == spec.RideGameModeRide and m.kind == model and m.power == 3, "selected workshop machine resumes")
			expect(g.sand == world and m.p.distance_to(old.p) < 1. and m.v.is_zero_approx(), "same place and ground")
			expect(g.riders.size() == g.active and g.rigs.size() == g.active, "no duplicate rigs")
			if layout:
				expect(g.riders[1 - slot] == partner, "other rider unaffected")
		g.garage()
	g.layout = 0
	tunnel(g)
	g.activity = spec.RideEventsSprint
	g.launch()
	g.pause_ride()
	expect(g.rows().find("Swap vehicle") == -1, "no mid-event machine swap")
	g.free()
	print("Swaps: %d checks, %d failures" % [checks, failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)
