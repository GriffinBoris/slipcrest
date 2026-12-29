extends SceneTree
const Parcel = preload("res://src/simulation/terrain/Parcel.cs")
const Tire = preload("res://src/simulation/vehicles/Tire.cs")

static var spec = preload("res://tests/RideFixtures.cs").new()
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")
static var ParcelApi = load("res://src/simulation/terrain/Parcel.cs")
static var SandApi = load("res://src/simulation/terrain/Sand.cs")
static var TrailStoreApi = load("res://src/storage/TrailStore.cs")
const Sand = preload("res://src/simulation/terrain/Sand.cs")
const Machine = preload("res://src/simulation/vehicles/Machine.cs")
const DT := 1. / 120.
static var AREA: float = spec.SandPitch * spec.SandPitch
var failures := 0
var checks := 0
var store = TrailStoreApi.Create("res://build/strata-%d.cfg" % OS.get_process_id())


# Fix only the underlying material and grade. Tires, the terrain cache,
# slope response, airborne transport and saves use the production paths.
const Patch = preload("res://tests/fixtures/StrataPatch.cs")


func expect(condition: bool, message: String):
	checks += 1
	if not condition:
		failures += 1
		printerr("FAIL ", message)


func _initialize():
	bed_profile()
	floor_memory()
	var dry := identical_pass(0.)
	var damp := identical_pass(1.)
	print("  Tire sink (m), cut (L), jet spread (cells), face flux (mm) ", dry, " / ", damp)
	expect(dry.x > damp.x * 1.12, "damp floor carries the same wheel load with less sink")
	expect(dry.y > damp.y * 1.05, "cohesion resists excavation by equally loaded knobs")
	expect(dry.z > damp.z * 1.36, "wet clods leave a narrower throw")
	expect(dry.w > damp.w * 1.4, "wet pit walls resist failure")
	impact(1.)
	impact(.2)
	runout()
	busy_slopes()
	legacy()
	for name in DirAccess.get_files_at(store.directory):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(store.directory.path_join(name)))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(store.directory))
	print("Strata: %d checks, %d failures" % [checks, failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)


func sum_mass(s: Sand) -> float:
	var total = s.tossed
	for tile in s.tiles.values():
		for sample in tile.get_data().to_float32_array():
			total += sample
	return total * AREA


func bed_profile():
	var s = SandApi.Create(74573)
	var first = s.profile(-1240., 651., .88)
	# North of the shelf the substrate is submerged. Compare dry tiles.
	var seam = s.profile(-1240. + spec.SandPeriod, 651. + spec.SandPeriod, .88)
	expect(s.profile(-1240. + spec.SandPeriod, 651. - spec.SandPeriod, .88).y == 1.,
		"submerged substrate stays saturated north of the coast")
	expect(seam.is_equal_approx(first), "damp pockets and sheet thickness meet across the seam")
	expect(s.profile(-1240., 651., .22).x < first.x, "looser wind deposits run deeper")
	expect(s.profile(11469., -42., .7).y == 0., "salt flat remains dry")
	var low := 1.
	var high := 0.
	for i in 170:
		var wet = s.profile(i * 2., i * 1.6, .5).y
		low = minf(low, wet)
		high = maxf(high, wet)
	expect(high - low > .58, "relative moisture varies across the same desert")
	s.reseed(91703)
	expect(first.distance_to(s.profile(-1240., 651., .88)) > .0001, "seed changes the profile")
	s.reseed(74573)
	expect(s.profile(-1240., 651., .88) == first, "same seed recovers the exact profile")


func floor_memory():
	var s := Patch.new()
	s.resident_limit = 2
	var top = s.strata(0., 0.)
	s.add(Vector2i.ZERO, -.51, .80, false)
	var floor_state = s.strata(0., 0.)
	expect(top.y < .08 and floor_state.y > .97, "a cut exposes the damp layer")
	expect(floor_state.z > .98 and floor_state.x < .21, "compact foundation")
	s.add(Vector2i.ZERO, .13, .0, false)
	var filled = s.strata(0., 0.)
	expect(filled.x > .92 and filled.z < .05, "loose fill covers the packed floor below grade")
	expect(filled.y < floor_state.y * .27, "fresh dry grains mask damp ground")
	s.add(Vector2i.LEFT, -.33, .52, false)
	s.add(Vector2i.LEFT, .10, .0, false)
	expect(absf(s.buried_floor(-.5 * spec.SandPitch, 0.) - .42) < .001, "interpolate across tiles")
	for i in range(1, 6):
		s.add(Vector2i(i * 128, 33), .01, .0, false)
	expect(s.archived.has(Vector2i.ZERO), "covered floor leaves the active set")
	var raw = s.read_patch(Vector2i.ZERO)[2].get_data()
	expect(store.save(s, []), "save archived foundation")
	s.reseed(0)
	expect(store.restore(s) and s.archived.has(Vector2i.ZERO), "restore archived foundation")
	expect(s.read_patch(Vector2i.ZERO)[2].get_data() == raw, "exact buried depth and density")
	expect(s.strata(0., 0.).is_equal_approx(filled), "reactivated fill still carries the tire")
	s.add(Vector2i.ZERO, -.13, .0, false)
	expect(s.packed(0., 0.) > .79, "re-exposure recovers the earlier packed floor")
	expect(s.strata(0., 0.).x < .21, "re-exposure restores support")
	s.reseed(0)
	expect(s.substrate.is_empty() and s.strata(0., 0.) == top, "reset clears burial history")


func identical_pass(wet: float) -> Vector4:
	var s := Patch.new()
	s.moisture = wet
	for x in range(-10, 11):
		for z in range(-38, 39):
			s.add(Vector2i(x, z), -.5, .0, false)
	var m = MachineApi.Create(s)
	m.spawn(Vector2.ZERO)
	m.parked = false
	for tick in 60:
		m.step(DT, 0., 0., 0., 0., 0., false)
	var tire: Tire = m.wheels.back()
	expect(tire.contact and is_equal_approx(tire.moisture, wet), "contact reads the local layer")
	var old := sum_mass(s)
	var before = s.shifted
	var p := Vector3(0., -.5, 0.)
	s.imprint(p, p - Vector3.BACK * .09, .24, 1., 6., DT, .0, .34, 69., Vector2.DOWN, 6.)
	var litres = (s.shifted - before) * 1000.
	expect(not s.in_flight.is_empty(), "wheel throws excavated material")
	var packet: Parcel = s.in_flight.back()
	expect(absf(packet.moisture - wet) < .001, "throw carries the moisture of the cut")
	expect(absf(sum_mass(s) - old) < .000001, "both dry and damp cuts preserve volume")
	s.reseed(0)
	for x in range(-1, 2):
		for z in range(-1, 2):
			var level := -.443 if x == 0 and z == 0 else -.50
			s.add(Vector2i(x, z), level, .0, false)
	s.wake(Vector2i.ZERO)
	s.settle(DT, 1)
	return Vector4(tire.sink, litres, packet.spread.length(), (-.443 - s.pixel(0, 0)) * 1000.)


func impact(wet: float):
	var s := Patch.new()
	var packet = ParcelApi.new()
	packet.pos = Vector3(.0, .026, .0)
	packet.velocity = Vector3(7., -1.6, 0.)
	packet.amount = .047
	packet.moisture = wet
	s.in_flight.append(packet)
	s.tossed = packet.amount
	var total := sum_mass(s)
	for tick in 4:
		s.settle(DT)
	expect(absf(sum_mass(s) - total) < .0000001, "first impact splits without adding volume")
	if wet > .9:
		expect(s.in_flight.is_empty() and absf(s.tossed) < .000001, "wet clump adheres on impact")
		return
	expect(packet.bounced and packet.amount < .02 and s.tossed > .0, "dry grains can skip")
	expect(store.save(s, []), "save a partial rebound")
	s.reseed(0)
	expect(store.restore(s), "load a partial rebound")
	var resumed: Parcel = s.in_flight.front()
	expect(resumed.bounced and resumed.moisture == wet, "rebound state persists")
	for tick in 180:
		s.settle(DT)
	expect(s.in_flight.is_empty() and absf(s.tossed) < .000001, "all skipped grains settle")
	expect(absf(sum_mass(s) - total) < .0000001, "final deposit preserves the launched volume")


func runout():
	var s := Patch.new()
	s.grade = .59
	s.moisture = .18
	var p := Vector3(2.5, .0, 2.5)
	s.imprint(p, p - Vector3.RIGHT * .20, .26, 1.25, 3., DT, 1., .33, 15., Vector2.RIGHT, .0, .0, .95)
	var width := .0
	var reach := .0
	for i in 380:
		s.settle(DT)
		for slide in s.slides:
			width = maxf(width, slide.width)
			reach = maxf(reach, slide.position.y - 2.5)
	print("  Slope front reach %.2f m, width %.2f m" % [reach, width])
	expect(reach > 4. and width > 1.12, "strong downhill flow entrains both margins")
	expect(s.slides.is_empty() and s.slid > .0003, "widening flow transfers sand and stops")
	expect(absf(sum_mass(s)) < .000001, "fan conserves the original wheel cut")


func busy_slopes():
	var s := Patch.new()
	# Place more pending slope samples than a single tick can process.
	# The 3x3 checker must cover negative coordinates without dropping
	# the original height cells or coalescing the saved queue twice.
	for z in range(-75, 75):
		for x in range(-75, 75):
			s.wake(Vector2i(x, z))
	s.add(Vector2i(-65, 51), -.15, .67)
	s.add(Vector2i(-64, 51), .15)
	s.settle(DT)
	expect(s.busy and s.grouped, "coalesce extreme slope loads")
	var pending = s.pending_cells()
	expect(store.save(s, []), "save pending slope checks")
	s.reseed(0)
	expect(store.restore(s) and s.busy and s.pending_cells() == pending, "resume every pending cell")
	for tick in 360:
		s.settle(DT)
	expect(not s.busy and s.pending_slopes == 0 and absf(sum_mass(s)) < .000001,
		"extreme queues drain without losing material")


func legacy():
	# A 0.10 header with hot and cold 5-byte cells and a six-field parcel.
	var s = SandApi.Create(221)
	s.resident_limit = 1
	var keys := [Vector2i.ZERO, Vector2i.RIGHT]
	var packet := [Vector3.UP, Vector3.LEFT, .05, Vector2.ZERO, 1., .03]
	var state := [447, .0, [], [], 0, 0]
	var file := FileAccess.open(store.path_for(221), FileAccess.WRITE)
	file.store_32(spec.TrailStoreMagic)
	file.store_32(221)
	store._block(file, var_to_bytes([1., [], keys, [], [packet], state]))
	for key in keys:
		var tile = s.get_tile(key)
		tile.set_pixel(0, 0, Color(-.31, .0, .0))
		store._block(file, tile.get_data() + s.packing[key].get_data())
	file.close()
	s.reseed(221)
	expect(store.restore(s), "read 0.10 hot and cold records")
	var original = s.encoded_patch(Vector2i.ZERO)
	s.add(Vector2i.RIGHT * spec.SandTile, .085, .0, false)
	expect(store.save(s, []), "write a mix of untouched old and newly covered patches")
	s.reseed(221)
	expect(store.restore(s) and s.encoded_patch(Vector2i.ZERO) == original, "legacy pass-through")
	expect(s.in_flight.size() == 1 and not s.in_flight.front().bounced, "migrate a suspended packet")
	expect(is_equal_approx(s.pixel(0, 0), -.31), "legacy cold heights reactivate")
	expect(s.buried_floor(0., 0.) == .0, "no invented earlier floor")
	s.add(Vector2i.ZERO, .18, .0, false)
	expect(absf(s.buried_floor(0., 0.) - .31) < .001, "new burial records migrated cuts")
