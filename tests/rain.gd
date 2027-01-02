extends SceneTree
# Rain on the surveyed island. RainFixture.cs looks at the ground itself, here all machines ride
# on it, at the same places before the first drop and at the end of a thunderstorm.
const Rain = preload("res://tests/RainFixture.cs")
const Sand = preload("res://src/simulation/terrain/Sand.cs")
const Pair = preload("res://src/simulation/multiplayer/RideSand.cs")
const Trail = preload("res://src/storage/TrailStore.cs")
const Spray = preload("res://src/rendering/effects/WheelSpray.cs")
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")
const DT := 1. / 120.
const MACHINES := ["MX", "ATV", "rail", "Twin", "UTV", "truck"]
# Level ground of one kind.
const HARD := {"turf": Vector2(-48., 688.), "sandstone": Vector2(-144., 1936.), "lava": Vector2(-1008., 2240.), "salt": Vector2(-1456., 1936.)}
const DUNES := Vector2(1456., -688.)
const SOAKED := 190.
var checks := 0
var failures := 0


func _initialize():
	run.call_deferred()


func expect(ok: bool, label: String):
	checks += 1
	if not ok:
		printerr("FAIL ", label)
		failures += 1


func run():
	var ground: Vector2i = Rain.new().Check()
	checks += ground.x
	failures += ground.y
	for kind in MACHINES.size():
		corners(kind)
		dunes(kind)
		mud(kind)
	dust()
	shared()
	print("Rain: %d checks, %d failures" % [checks, failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)


func weather(sand, wet: bool, second := SOAKED):
	sand.Reset()
	sand.monsoon = wet
	sand.sky_offset = second if wet else 0.
	sand.sample_air()
	return sand


func machine(sand, kind: int, at: Vector2, yaw: float, speed: float):
	var m = MachineApi.Create(sand, kind)
	m.spawn(at, yaw)
	m.parked = false
	m.v = m.basis.z * speed
	m.gear = clampi(1 + int(speed / 9.), 1, 5)
	for w in m.wheels: w.speed = speed / w.radius
	return m


func step(m, gas: float, turn := 0., brake := 0.):
	m.step(DT, gas, brake, turn, 0., 0., false)
	m.sand.settle(DT)


# A wet corner is slower and not looser, and so is stopping. Whoever asks for a slide with all
# of the gas gets a longer one, and stays on.
func corners(kind: int):
	var sand := Sand.new()
	var worst := 1.
	var tail := 0.
	for name in HARD:
		# Metres a second that the way bends by from the first quarter of a second to the end.
		var pull := [0., 0.]
		var slip := [0., 0.]
		var way := [0., 0.]
		for wet in 2:
			var m = machine(weather(sand, wet == 1), kind, HARD[name], 0., 12.)
			for i in 150:
				var before := Vector2(m.v.x, m.v.z)
				step(m, .4, 1.)
				if i > 30: pull[wet] += absf(before.angle_to(Vector2(m.v.x, m.v.z))) * before.length()
				slip[wet] = maxf(slip[wet], absf(rad_to_deg(m.physics.SlipAngle)))
			m = machine(weather(sand, wet == 1), kind, HARD[name], 0., 12.)
			for i in 240:
				step(m, 1., 1.)
				tail = maxf(tail, absf(rad_to_deg(m.physics.SlipAngle)))
			expect(m.crash_count == 0, "%s falls in a power slide on %s" % [MACHINES[kind], name])
			m = machine(weather(sand, wet == 1), kind, HARD[name], 0., 14.)
			var from: Vector3 = m.p
			for i in 600:
				step(m, 0., 0., 1.)
				if m.v.length() < 1.: break
			way[wet] = m.p.distance_to(from)
		worst = minf(worst, pull[1] / pull[0])
		expect(pull[1] > .8 * pull[0] and pull[1] < pull[0] and slip[1] < slip[0] + 2.,
			"%s on wet %s turns with %.1f instead of %.1f m/s² and slips by %.0f instead of %.0f degrees" % [MACHINES[kind], name, pull[1], pull[0], slip[1], slip[0]])
		expect(way[1] > .98 * way[0] and way[1] < 1.2 * way[0], "%s on wet %s stops in %.1f instead of %.1f m" % [MACHINES[kind], name, way[1], way[0]])
	print("  %-5s keeps at least %.0f %% of its pull in a corner, full gas hangs the tail out by %.0f degrees" % [MACHINES[kind], 100. * worst, tail])


# Damp sand carries a little better than dry sand.
func dunes(kind: int):
	var sand := Sand.new()
	var fast := []
	for wet in 2:
		var m = machine(weather(sand, wet == 1), kind, DUNES, 0., 3.)
		for i in 360: step(m, 1.)
		fast.append(m.v.length())
	print("  %-5s after 3 s of gas: %.1f m/s in dry and %.1f in damp sand" % [MACHINES[kind], fast[0], fast[1]])
	expect(fast[1] > .99 * fast[0] and fast[1] < 1.1 * fast[0], "%s is not slower in damp sand" % MACHINES[kind])


# A worn track turns to mud that costs time and holds nobody.
func mud(kind: int):
	var place: Vector3 = Rain.Muddiest()
	var sand := Sand.new()
	var far := []
	var cut := []
	for wet in 2:
		var m = machine(weather(sand, wet == 1), kind, Vector2(place.x, place.y), place.z, 0.)
		var from: Vector3 = m.p
		for i in 360: step(m, 1.)
		far.append(m.p.distance_to(from))
		var deep := 0.
		for i in 40:
			var at: Vector3 = from.lerp(m.p, .1 + .02 * i)
			for side in range(-8, 9):
				deep = minf(deep, sand.offset(at.x + side * .1 * cos(place.z), at.z - side * .1 * sin(place.z)))
		cut.append(-deep)
	print("  %-5s starting on a worn track: %.1f m in 3 s dry and %.1f m in the mud, ruts %.0f and %.0f mm deep" % [MACHINES[kind], far[0], far[1], 1000. * cut[0], 1000. * cut[1]])
	expect(far[1] < far[0] and far[1] > .45 * far[0], "%s gets %.1f m far in the mud" % [MACHINES[kind], far[1]])
	expect(cut[1] > cut[0] + .01 and cut[1] < .25, "%s cuts the mud %.2f m deep" % [MACHINES[kind], cut[1]])


# Wet grains do not hang in the air.
func dust():
	var sand := Sand.new()
	var seen := []
	for wet in 2:
		var m = machine(weather(sand, wet == 1), 4, DUNES, 0., 8.)
		var spray := Spray.new()
		root.add_child(spray)
		for i in 240:
			step(m, 1.)
			if i % 2: spray.Sync(m.physics, sand.soil, sand.revision, 2. * DT, true)
		seen.append([spray.LiveDust, spray.LiveClods])
		spray.free()
	expect(seen[0][0] > 20 and seen[1][0] < .1 * seen[0][0] and seen[1][1] > 0, "a wheel raises %d puffs of dust from dry sand and %d from wet, but still throws it" % [seen[0][0], seen[1][0]])


func same(a: Sand, b: Sand) -> bool:
	if a.tiles.keys() != b.tiles.keys(): return false
	for key in a.tiles:
		if a.encoded_patch(key) != b.encoded_patch(key): return false
	return true


# Everybody has the same rain: the friend who gets the cuts of the host, and whoever comes back
# to a saved camp while it pours.
func shared():
	var place: Vector3 = Rain.Muddiest()
	var host := Pair.new()
	var friend := Pair.new()
	host.authority = true
	for s in [host, friend]: weather(s, true, 20.)
	var pair := [machine(host, 4, Vector2(place.x, place.y), place.z, 0.), machine(host, 0, Vector2(place.x + 4., place.y), place.z, 0.)]
	var ok := true
	var store = Trail.Create("res://build/rain-%d.cfg" % OS.get_process_id())
	var copy := Sand.new()
	for tick in 1800:
		for m in pair: m.step(DT, .5 if tick % 400 < 200 else 0., 0. if tick % 400 < 200 else .6, .3, 0., 0., false)
		host.finish(pair)
		if host.ticks % 4 == 0:
			ok = ok and friend.replay_batch(host.batches, host.history[host.batches])
			host.history.erase(host.batches)
		if tick == 900: ok = ok and store.save(host, []) and store.restore(copy)
	expect(ok and same(host, friend), "a friend cuts the same ruts while the ground gets wet")
	expect(copy.monsoon and copy.sky_offset == host.sky_offset and copy.clock > 7., "a camp keeps its rain")
	var again := Sand.new()
	expect(store.restore(again), "read it twice")
	var ends := []
	for s in [copy, again]:
		var m = machine(s, 2, Vector2(place.x, place.y - 6.), place.z, 2.)
		for i in 480: step(m, .8, .2)
		ends.append(m.p)
	expect(ends[0] == ends[1] and same(copy, again), "and goes on the same each time")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(store.path_for(0)))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(store.directory))
