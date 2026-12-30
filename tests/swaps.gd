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
	g.activity = spec.RideEventsSprint
	g.launch()
	g.pause_ride()
	expect(g.rows().find("Swap vehicle") == -1, "no mid-event machine swap")
	g.free()
	print("Swaps: %d checks, %d failures" % [checks, failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)
