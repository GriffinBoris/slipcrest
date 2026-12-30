extends SceneTree

const Sand = preload("res://src/simulation/terrain/Sand.cs")
const Pair = preload("res://src/simulation/multiplayer/RideSand.cs")
const Room = preload("res://src/simulation/multiplayer/RoomSand.cs")
const Island = preload("res://tests/IslandFixture.cs")
const Trail = preload("res://src/storage/TrailStore.cs")
static var Machine = load("res://src/simulation/vehicles/Machine.cs")
const DT := 1. / 120.
const PITCH := .0390625
# The top of a dune by the coast and the lee of another below The Blow.
const CREST := Vector2i(419, 118) * 128 + Vector2i(64, 64)
const HOLLOW := Vector2i(300, 100) * 128 + Vector2i(64, 64)
var checks := 0
var failures := 0


func expect(ok: bool, label: String):
	checks += 1
	if not ok:
		printerr("FAIL ", label)
		failures += 1


func advance(s: Sand, seconds: int):
	for i in seconds * 120:
		s.settle(DT)


func volume(s: Sand) -> float:
	var total := 0.
	for tile in s.tiles.values():
		for h in tile.get_data().to_float32_array():
			total += h
	return total * PITCH * PITCH


# A 23 cm tread with its excavated volume split between the shoulders.
func cut(s: Sand, at: Vector2i):
	for x in range(-25, 26):
		for z in range(-6, 6):
			s.add(at + Vector2i(x, z), -.02 if z >= -3 and z < 3 else .02, 0., false)


func depth(s: Sand, at: Vector2i) -> float:
	var sum := 0.
	for x in range(-20, 21):
		sum -= s.pixel(at.x + x, at.y)
	return sum / 41.


func weather():
	var s := Sand.new()
	cut(s, CREST)
	advance(s, 600)
	var ten := depth(s, CREST)
	advance(s, 3000)
	var hour := depth(s, CREST)
	print("  Breeze at ten minutes / one hour (mm) ", ten * 1000., " / ", hour * 1000.)
	expect(ten >= .018 and hour > .010 and hour < ten, "an exposed line ages slowly in a breeze")
	expect(absf(volume(s)) < 1.e-7, "dry volume")
	s.Reset()
	s.storm = true
	cut(s, CREST)
	cut(s, HOLLOW)
	advance(s, 60)
	var high := depth(s, CREST)
	var low := depth(s, HOLLOW)
	print("  One minute of storm on crest / in lee (mm) ", high * 1000., " / ", low * 1000.)
	expect(high < .014 and high < low * .75, "sandstorm scours an exposed crest first")
	expect(absf(volume(s)) < 1.e-7, "storm volume")
	s.Reset()
	s.storm = false
	# A wall of dust half a minute away, then its gale, then clear air again.
	s.fronts = true
	var spot := Vector3(CREST.x * PITCH, 0., CREST.y * PITCH)
	while absf(s.storm_due(s.clock, spot) - 30.) > 1.:
		s.sky_offset += 1.
	cut(s, CREST)
	for i in 160:
		s.add(Vector2i(128 * (i % 16), 128 * (i / 16)), -.001, 0., false)
	var before := volume(s)
	advance(s, 24)
	var waiting := depth(s, CREST)
	advance(s, 246)
	var buried := depth(s, CREST)
	print("  Before / after a passing storm (mm) ", waiting * 1000., " / ", buried * 1000.)
	expect(waiting > .0195 and buried < .009, "a passing storm buries tracks nobody is near")
	expect(absf(volume(s) - before) < 1.e-7, "passing storm volume")
	s.fronts = false
	s.sky_offset = 0.
	s.Reset()
	s.add(Vector2i.ZERO, -.18)
	s.settle(DT)
	expect(s.pixel(0, 0) > -.17, "a fresh steep wall collapses on the first tick")


func beach(distance: float) -> Vector2i:
	return Vector2i((Island.Strand(102.5, distance) / PITCH).round())


func swash():
	var s := Sand.new()
	var shore := beach(1.)
	var dune := beach(60.)
	# Glass Lake, thirty centimetres deep.
	var pool := Vector2i(Vector2(1272., -548.) / PITCH)
	cut(s, shore)
	s.sky_offset = 540.
	advance(s, 1)
	expect(is_equal_approx(depth(s, shore), .02), "no change at low tide")
	s.Reset()
	cut(s, shore)
	advance(s, 1)
	expect(depth(s, shore) < .02, "the first crest moves sand immediately")
	s.Reset()
	cut(s, shore)
	for i in range(1, 16):
		s.get_tile(Vector2i((Island.Strand(102.5 + 5 * i, 1.) / 5.).floor()))
	cut(s, dune)
	cut(s, pool)
	advance(s, 15)
	var early := depth(s, shore)
	advance(s, 60)
	var last := depth(s, shore)
	print("  Beach at 15 / 75 s (mm) ", early * 1000., " / ", last * 1000.)
	expect(early > .001 and early < .018 and absf(last) < .001, "waves and the tide erase a 2 cm track in about a minute")
	expect(is_equal_approx(depth(s, dune), .02), "above run-up")
	expect(is_equal_approx(depth(s, pool), .02), "standing water leaves tracks alone")
	expect(absf(volume(s)) < 1.e-7, "swash conserves volume")
	s.Reset()
	for x in range(-20, 21):
		for z in range(-10, 11):
			s.add(shore + Vector2i(x, z), -.10, 0., false)
	var before := volume(s)
	advance(s, 15)
	expect(depth(s, shore) > .098 and depth(s, shore + Vector2i(0, 10)) < .099,
		"several waves undercut the edges before reaching a deep floor")
	expect(absf(volume(s) - before) < 1.e-7, "deep rut volume")


func same(a: Sand, b: Sand) -> bool:
	if a.tiles.keys() != b.tiles.keys() or a.archived != b.archived:
		return false
	for key in a.tiles:
		if a.encoded_patch(key) != b.encoded_patch(key):
			return false
	return a.soil.WindState() == b.soil.WindState()


func resume():
	var a := Pair.new()
	var b := Pair.new()
	var room := Room.new()
	a.authority = true
	var pair := [Machine.Create(a), Machine.Create(a)]
	for s in [a, b, room]:
		s.storm = true
		s.sky_offset = 13.25
		cut(s, beach(1.))
		cut(s, CREST)
		s.clock = 27.
	var ok := true
	for tick in 480:
		a.finish(pair)
		room.settle(DT, 88)
		if a.ticks % 4 == 0:
			ok = ok and b.replay_batch(a.batches, a.history[a.batches])
	expect(ok and same(a, b) and same(a, room), "pair batches and room settlement agree")
	var store = Trail.Create("res://build/weather-%d.cfg" % OS.get_process_id())
	var copy := Sand.new()
	expect(store.save(a, []) and store.restore(copy), "checkpoint during run-up")
	advance(a, 8)
	advance(copy, 8)
	expect(same(a, copy), "restored storm and sea phase reproduce every channel")
	expect(store.restore(copy), "roll back to the same tick")
	advance(copy, 8)
	expect(same(a, copy), "resimulation from the checkpoint is identical")
	copy.storm = false
	copy.sky_offset = 0.
	expect(store.save(copy, []), "save in clear weather")
	copy.storm = true
	expect(store.save(copy, []) and store.restore(a) and a.storm, "save weather changes while paused")
	var tracks := Sand.new()
	tracks.resident_limit = 19
	copy.resident_limit = tracks.resident_limit
	for i in 23:
		tracks.add(Vector2i(128 * i + 4, 12), -.003 * (i + 1), 0., false)
	expect(store.save(tracks, []) and store.restore(copy) and same(tracks, copy),
		"cold tiles and multiple compression batches preserve order and contents")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(store.path_for(0)))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(store.directory))


func limits():
	var s := Sand.new()
	for i in 256:
		s.get_tile(Vector2i(i, 10)).set_pixel(64, 64, Color(-.02, 0., 0.))
	s.clock = 21.
	var loads: int = s.soil.PageLoads
	advance(s, 4)
	expect(s.soil.PageLoads - loads <= 32, "amortize sleeping page loads across wind strips")
	s.Reset()
	s.soil.Limits(2, 5, 1024 * 1024)
	for i in 6:
		s.add(Vector2i(128 * i, 0), -.001 if i == 1 else -.07, 0., false)
	expect(s.archived.size() == 3 and not s.archived.has(Vector2i.RIGHT), "drop the faint old track first")
	expect(is_equal_approx(s.pixel(0, 0), -.07), "keep the old deep cut")
	s.add(Vector2i.ZERO, -.01, 0., false)
	expect(is_equal_approx(s.pixel(0, 0), -.08) and s.tiles.has(Vector2i.ZERO), "ride back onto a cold track")
	s.add(Vector2i(768, 0), -.07, 0., false)
	expect(not s.archived.has(Vector2i(2, 0)), "break equal relief ties by age")
	s.Reset()
	s.soil.Limits(1, 5, 1)
	for i in 3:
		s.add(Vector2i(128 * i, 0), -.02, 0., false)
	expect(s.cold_bytes == 0 and s.tiles.size() == 1, "a full archive never blocks the next track")


func _initialize():
	weather()
	swash()
	resume()
	limits()
	print("Track weather: %d checks, %d failures" % [checks, failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, int(failures > 0))
