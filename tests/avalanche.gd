extends SceneTree
const Sand = preload("res://src/simulation/terrain/sand.gd")
const Trails = preload("res://src/storage/trails.gd")
const DT := 1. / 120.
const AREA := Sand.PITCH * Sand.PITCH
var checks := 0
var failures := 0


# Set only the initial grade and material. Use the shared production bed,
# wheel, impact and slope solvers for all volume and pressure transfers.
class Pad:
	extends Sand

	func base(_x: float, _z: float) -> float:
		return .0

	func sheet(_x: float, _z: float) -> Vector2:
		return Vector2(.0, .88)

	func profile(_x: float, _z: float, _fresh_value: float) -> Vector2:
		return Vector2(.15, .0)


class Toe:
	extends Pad
	var obstacle := .0

	func base(_x: float, z: float) -> float:
		return maxf(.0, -z * .59) + (obstacle if z > .128 else .0)


func expect(condition: bool, label: String):
	checks += 1
	if not condition:
		printerr("FAIL ", label)
		failures += 1


func _initialize():
	var pad := Pad.new()
	for way: int in [-1, 1]:
		skid(pad, way)
		spin(pad, way)
	yield_rate(pad)
	impact(pad)
	runout(.0)
	runout(.36)
	print("Avalanche: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)


func volume(s: Sand) -> float:
	var total := s.tossed
	for tile in s.tiles.values():
		for amount in tile.get_data().to_float32_array():
			total += amount
	return total * AREA


# Centre of the positive part of a cross-section, measured in grid cells.
func crest(s: Sand, z: int, way: int) -> float:
	var moment := .0
	var mass := .0
	for i in range(1, 14):
		var h := maxf(.0, s.pixel(i * way, z))
		moment += i * h
		mass += h
	return moment / maxf(.000001, mass)


func skid(s: Pad, way: int):
	s.reseed(0)
	s.imprint(
		Vector3.ZERO, Vector3(-.1 * way, 0., 0.), .23, 1., 12., DT,
		.0, .34, .0, Vector2.DOWN, .0, 12. * way, .88, .0, 1., .11
	)
	var middle := crest(s, 0, way)
	expect(s.pixel(0, 0) < 1.2 * s.pixel(-2 * way, 0), "leading wall presses deeper")
	expect(s._packed(0, 0) > s._packed(-2 * way, 0), "pressure follows the cut")
	expect(
		middle > 5. and middle > maxf(crest(s, -5, way), crest(s, 5, way)) + .7,
		"bowed bank rolls round both ends of the buried sidewall"
	)
	expect(crest(s, 0, -way) == .0, "unloaded side leaves no bow")
	expect(absf(volume(s)) < .000001, "skid conserves both shoulders and the spray")
	for tick in 260:
		s.settle(DT)
	expect(s.in_flight.is_empty() and absf(volume(s)) < .000001, "skid settles across seams")


func spin(s: Pad, way: int):
	s.reseed(0)
	s.imprint(
		Vector3.ZERO, Vector3.ZERO, .20, 1., 28., DT,
		.0, .34, 82. * way, Vector2.DOWN, 28. * way, .0, .88, .0, .0, .10, 1.
	)
	expect(s.pixel(0, -way) < 1.08 * s.pixel(0, way), "rising tread shears the back of the pit")
	expect(absf(volume(s)) < .000001 and s.tossed > .0, "spin ejects the sheared volume")


# An isolated unstable bank should yield by a finite distance on the first
# visit. Halving the tick halves that distance while the face is steep.
func yield_rate(s: Pad):
	var fallen := []
	for dt: float in [DT, DT * .5]:
		s.reseed(0)
		s.add(Vector2i.ZERO, .24)
		s.settle(dt)
		fallen.append(.24 - s.pixel(0, 0))
	expect(fallen[0] > .01 and fallen[0] < .10, "a high bank collapses in stages")
	expect(is_equal_approx(fallen[0], 2. * fallen[1]), "steep face transfer scales with time")
	for i in 120:
		s.settle(DT)
	expect(
		s.pending_slopes == 0 and absf(volume(s) - .24 * AREA) < .0000001,
		"staged collapse settles without losing sand"
	)


func packet(s: Pad, p: Vector3, v: Vector3, wet: float):
	var piece := Sand.Parcel.new()
	piece.pos = p
	piece.velocity = v
	piece.amount = .058
	piece.bounced = true
	piece.moisture = wet
	piece.spread = Vector2(.0, 1.)
	s.in_flight.append(piece)
	s.tossed += piece.amount
	for tick in 4:
		s.settle(DT)


func impact(s: Pad):
	var distances := []
	for wet: float in [.0, .65, 1.]:
		s.reseed(0)
		packet(s, Vector3(.0, .02, .0), Vector3(8., -3., .0), wet)
		var moment := .0
		var mass := .0
		for x in range(-1, 13):
			for z in range(-3, 4):
				var amount := maxf(.0, s.pixel(x, z))
				moment += x * Sand.PITCH * amount
				mass += amount
		distances.append(moment / maxf(.000001, mass))
		expect((s.pixel(1, 0) < .0) == (wet == .0), "dry splash scours the impact point")
		expect(absf(volume(s) - .058 * AREA) < .0000001, "scour reappears in the tail")
	print("  Deposit centroids along the throw (m), dry to wet ", distances)
	expect(distances[0] > .16 and distances[0] > 2. * distances[1], "dry grains roll on")
	expect(distances[1] > distances[2] and distances[2] < .061, "wet clods arrest")
	s.reseed(0)
	s.add(Vector2i.RIGHT, -.001, .81, false)
	packet(s, Vector3(.0, .02, .0), Vector3(8., -3., .0), .0)
	expect(s.pixel(1, 0) > -.001, "packed floor resists the same scouring impact")
	s.reseed(0)
	s.add(Vector2i(2, 0), .17, .0, false)
	packet(s, Vector3(.0, .059, .0), Vector3(8., -.4, .0), 1.)
	expect(s.in_flight.is_empty(), "intercept a one-cell bank between clear segment endpoints")
	expect(absf(volume(s) - (.17 + .058) * AREA) < .0000001, "intercept conserves volume")


func runout(obstacle: float):
	var s := Toe.new()
	s.obstacle = obstacle
	var p := Vector3(0., 0., -2.35)
	s.imprint(p, p - Vector3.RIGHT * .20, .25, 1.25, 3., DT, 1., .33, 15., Vector2.RIGHT, .0, .0, .95)
	var store := Trails.new("res://build/runout-%d.cfg" % OS.get_process_id())
	var next := Toe.new()
	next.obstacle = obstacle
	for tick in 140:
		s.settle(DT)
	expect(s.slides.size() == 1, "wheel releases a travelling fan")
	var edits := s.edits
	s.settle(.0)
	expect(s.edits == edits, "paused slide holds")
	expect(store.save(s, []) and store.restore(next), "resume active front near the dune toe")
	var advance := .0
	for tick in 220:
		s.settle(DT)
		next.settle(DT)
		for front in s.slides:
			advance = maxf(advance, front.position.y)
	var deposit := .0
	var error := .0
	for x in range(-20, 21):
		for z in range(6, 33):
			deposit += s.pixel(x, z) * AREA
			error += absf(s.pixel(x, z) - next.pixel(x, z))
	print("  Step %.2f m, runout %.2f m, deposit %.3f L" % [obstacle, advance, deposit * 1000.])
	if obstacle > .0:
		expect(advance < .38 and absf(deposit) < .000001, "opposing face arrests the fan")
	else:
		expect(advance > .67 and deposit > .0002, "fan builds a deposit across the flat toe")
	expect(error < .00001, "same resumed deposit across the tile seam")
	expect(s.slides.is_empty() and absf(volume(s)) < .000001, "moving front settles in the bed")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(store.path_for(s.world_seed)))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(store.directory))
