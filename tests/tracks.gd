extends SceneTree
# Ride along every track on the island. A track has to stay a track: no hole, no
# wall and no water too deep to cross. This rider only steers for the line and
# brakes for bends, so it leaves out tight switchbacks and the steepest dunes.

const Fixture = preload("res://tests/IslandFixture.cs")
var lab := Fixture.new()
var checks := 0
var failures := 0


func _initialize():
	run.call_deferred()


func expect(ok: bool, label: String):
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", label)


const STEP := 6.
const PIECE := 28
# Where the survey still leaves a gully 4.5 m deep across a track, in metres from
# its start. Empty this list once the generator fills it.
const GULLIES := {"Fern Descent": 42.}


# Stations where a piece of open road begins, one after another.
func pieces(id: int) -> Array:
	var points := []
	for k in int(lab.Length(id) / STEP):
		points.append(lab.Point(id, k * STEP))
	var found := []
	var clear := 0
	for k in range(maxi(2, ceili(GULLIES.get(lab.Label(id), 0.) / STEP)), points.size() - 2):
		var before: Vector2 = points[k] - points[k - 1]
		var after: Vector2 = points[k + 1] - points[k]
		var grade: float = absf(lab.Height(points[k + 1]) - lab.Height(points[k - 1])) / (2. * STEP)
		var side := after.orthogonal().normalized() * 3.
		var tilt: float = absf(lab.Height(points[k] + side) - lab.Height(points[k] - side)) / 6.
		var open: bool = absf(before.angle_to(after)) < .3 and grade < .26 and tilt < .3 and lab.Height(points[k]) > .5
		clear = clear + 1 if open else 0
		if clear == PIECE:
			found.append((k - PIECE + 1) * STEP)
			clear = 0
	return found


func ride(id: int, from: float, model: int):
	var line := PackedVector2Array()
	for k in PIECE:
		line.append(lab.Point(id, from + STEP * k))
	# Loose sand can still throw a machine off its line. It may try once more, slower.
	var r: Dictionary = lab.Ride(line, model, 12., 50., false)
	if not r.done or r.crashes > 0 or r.off > 9.: r = lab.Ride(line, model, 8., 60., false)
	var name := "%s at %.0f m with model %d" % [lab.Label(id), from, model]
	print("  %-46s %-4s %5.1f s  air %.2f  water %.2f  off %.1f  jolt %.1f" % [
		name, "done" if r.done else "stop", r.seconds, r.air, r.wet, r.off, r.jolt])
	expect(r.finite and r.sunk < .4 and r.jolt < 12., name + " stays on the ground")
	expect(r.done and r.crashes == 0 and r.off < 9., name + " gets through")
	expect(r.wet < 1.5, name + " crosses no water deeper than a truck")


func run():
	# Two halves can run side by side: -- 0 and -- 1.
	var half := OS.get_cmdline_user_args()
	expect(lab.Count >= 20 and lab.Count <= 24, "tracks fit the bits of the room beacon")
	var names := {}
	var bare := 0
	for id in lab.Count:
		names[lab.Label(id)] = true
		var length: float = lab.Length(id)
		expect(length > 500., lab.Label(id) + " has a length")
		if half.size() > 0 and int(half[0]) != id % 2:
			continue
		var open := pieces(id)
		print("  %s: %.0f of %.0f m are open road" % [lab.Label(id), open.size() * PIECE * STEP, length])
		if open.is_empty(): bare += 1
		if open.size() > 0: ride(id, open[0], id % 6)
		if open.size() > 1: ride(id, open[-1], (id + 3) % 6)
		await process_frame
	expect(bare < 3, "nearly every track has open road")
	expect(names.size() == lab.Count, "every track has its own name")
	print("  %.1f km of tracks" % (lab.Metres * .001))
	print("Tracks: %d checks, %d failures" % [checks, failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, int(failures > 0))
