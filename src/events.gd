extends Node3D
# The course lives in world XZ. Crossings are swept over physics ticks, even
# when two racers' HUDs are rendered at different resolutions.
const Parks = preload("res://src/parks.gd")
const Rig = preload("res://src/rig.gd")
const Machine = preload("res://src/machine.gd")
enum { FREE, SPRINT, CLIMB, STYLE, FOLLOW, BUILD, CUSTOM, DRAG }
const NAMES := [
	"Free ride",
	"Valley sprint",
	"Hill climb",
	"Freestyle",
	"Follow the leader",
	"Build a course",
	"Custom race",
	"Half-mile drag"
]
const HELP := [
	"Choose a drop zone and explore together. Both riders share the same sand.",
	"Race through five gates in Launch Valley. Beat your best ghost.",
	"Climb Wall Run in 30 seconds. Reach the crest first or gain the most height.",
	"Score for 60 seconds. Drift, hold a wheelie or land a trick.",
	"P1 lays a trail. P2 has 15 seconds after the last flag to follow it in order.",
	"Drive your line. P1 drops gates with D-pad right or F, then pauses to save.",
	"Race through your saved gates in order. Change the route in Build a course.",
	"Go flat out on the Salt Flats. Compare 0–60, finish time and trap speed."
]
const TRACE_HZ := 12.
const LIMIT := 180.
const GAP := 28.
const FLAGS := 10
var kind := FREE
var clock := 0.
var countdown := 0.
var limit := 0.
var origin := Vector2.ZERO
var direction := 0.
var course := PackedVector2Array()
var worlds := {}
var records := {}
var credits := 0
var gates := []
var run := []
var follow_distance := 0.
var ended := false
var message := ""
var start_height := 0.
var record_id := ""
var fresh_best := false
var ghost: Node3D
var glass := StandardMaterial3D.new()
var ghost_samples := []
var last_score := 0
var visible_ghost := true
var width := 10.
var race_seed := 0


class Run:
	var next := 0
	var finished := 0.
	var rise := 0.
	var score := 0.
	var sixty := 0.
	var trap := 0.
	var tricks := ""
	var flash := 0.
	var rotation := Vector3.ZERO
	var whip := 0.
	var was_airborne := false
	var last := Vector2.ZERO
	var pending := 0.
	var settle := 0.
	var samples := []
	var invalid := false


func restore(cfg: ConfigFile):
	credits = maxi(0, int(cfg.get_value("playground", "credits", 0)))
	var routes = cfg.get_value("playground", "routes", {})
	if routes is Dictionary:
		for key in routes:
			var route = routes[key]
			if route is PackedVector2Array and route.size() in range(3, 26):
				var valid := true
				for j in route.size():
					if (
						not route[j].is_finite()
						or (j > 0 and route[j].distance_to(route[j - 1]) < 14.95)
					):
						valid = false
				if valid:
					worlds[key] = route
	var stats = cfg.get_value("playground", "records", {})
	if stats is Dictionary:
		records = stats
	visible_ghost = bool(cfg.get_value("playground", "ghost", true))


func store(cfg: ConfigFile):
	cfg.set_value("playground", "credits", credits)
	cfg.set_value("playground", "records", records)
	cfg.set_value("playground", "routes", worlds)
	cfg.set_value("playground", "ghost", visible_ghost)


func is_race() -> bool:
	return kind in [SPRINT, CLIMB, CUSTOM, DRAG]


func timed() -> bool:
	return kind not in [FREE, BUILD]


func stop():
	for gate in gates:
		gate.free()
	gates.clear()
	if ghost:
		ghost.free()
	ghost = null
	ghost_samples.clear()
	run.clear()
	kind = FREE
	course.clear()
	countdown = 0.
	ended = false


# Times and ghost transforms are specific to a terrain revision. Keep the
# earlier entries intact, including the unchanged Salt Flats record.
static func record_key(mode: int) -> String:
	# Only user-built routes can cross the reshaped open dunes.
	if mode == CUSTOM:
		return str(mode) + "-r4"
	return str(mode) + ("-r3" if mode in [SPRINT, CLIMB] else "")


# ConfigFile serializes decimal seconds. An accumulated 120 Hz clock can
# change by one floating-point step on reload, making an identical run win
# a new ghost. Give stored records and old bests the same microsecond clock.
static func record_seconds(seconds: float) -> float:
	return roundf(seconds * 1_000_000.) / 1_000_000.


func prepare(mode: int, pos: Vector2, yaw: float, world, count: int):
	stop()
	race_seed = world.world_seed
	kind = mode
	origin = pos
	direction = yaw
	clock = 0.
	width = 11.
	message = ""
	last_score = 0
	follow_distance = 0.
	limit = 0.
	if kind == FREE:
		return
	if kind == SPRINT:
		origin = Vector2.ZERO
		direction = 0.
		width = 14.
		limit = 90.
		for p in [
			Vector2(0, 58), Vector2(0, 135), Vector2(-2, 210), Vector2(-5, 312), Vector2(-9, 425)
		]:
			course.append(p)
	elif kind == DRAG:
		origin = Parks.SITES[5]
		direction = 0.
		width = 16.
		limit = 60.
		for z in [201.168, 402.336, 603.504, 804.672]:
			course.append(origin + Vector2(0, z))
	elif kind == CLIMB:
		origin = Parks.SITES[0]
		direction = 0.
		width = 16.
		limit = 30.
		for z in [34., 72., 108.]:
			course.append(origin + Vector2(0., z))
	elif kind == CUSTOM:
		limit = 180.
		var saved: PackedVector2Array = worlds[race_seed]
		origin = saved[0]
		course = saved.slice(1)
		var along := course[0] - origin
		direction = atan2(along.x, along.y)
	elif kind == STYLE:
		limit = 60.
	elif kind == FOLLOW:
		width = 14.
		limit = 90.
	elif kind == BUILD:
		width = 11.
	countdown = 3. if timed() else 0.
	start_height = world.height(origin.x, origin.y)
	fresh_best = false
	record_id = record_key(kind)
	if kind == CUSTOM:
		# Use the on-disk route identity, including its start.
		var points := PackedInt32Array()
		for point in worlds[race_seed]:
			points.append(roundi(point.x * 10.))
			points.append(roundi(point.y * 10.))
		record_id += "_%d_%d" % [race_seed, hash(points)]
	for i in count:
		var r := Run.new()
		r.last = origin
		run.append(r)
	for i in course.size():
		add_gate(i, world, i == course.size() - 1)


func place(point: Vector2, world) -> String:
	if course.size() >= 24:
		return "24 gate limit   •   Pause to save"
	var previous := course[course.size() - 1] if course.size() else origin
	if point.distance_to(previous) < 15.:
		return "Leave 50 ft between gates"
	course.append(point)
	add_gate(course.size() - 1, world, false)
	return "Gate %02d placed" % course.size()


func undo() -> String:
	if course.is_empty():
		return "Ride out and place the first gate"
	course.resize(course.size() - 1)
	if gates:
		gates.pop_back().free()
	return "Last gate removed"


func save_course() -> bool:
	if course.size() < 2:
		return false
	var route := PackedVector2Array([origin])
	route.append_array(course)
	worlds[race_seed] = route
	return true


func heading(k: int) -> Vector2:
	var from := origin if k == 0 else course[k - 1]
	return from.direction_to(course[k])


func add_gate(k: int, world, finish: bool):
	if DisplayServer.get_name() == "headless":
		return
	var group := Node3D.new()
	add_child(group)
	gates.append(group)
	var forward := heading(k)
	var across := forward.orthogonal()
	for side in [-1., 1.]:
		var spot: Vector2 = course[k] + across * width * side
		var stake := Node3D.new()
		group.add_child(stake)
		stake.position = Vector3(spot.x, world.height(spot.x, spot.y) - .4, spot.y)
		stake.rotation.y = atan2(forward.x, forward.y)
		var paint := Color("fff0bf") if finish else Color("ff541b")
		if kind == FOLLOW and not finish:
			paint = Color("33ccff")
		var metal := Color("212633")
		part(stake, Vector3(0, 2.9, 0), Vector3(.095, 5.8, .095), metal)
		part(stake, Vector3(0, 1.12, 0), Vector3(.19, 1.68, .19), paint)
		# Tall double-sided fabric pylons leave the flight path open.
		part(stake, Vector3(0, 4.42, 0), Vector3(.93, 3.4, .07), paint)
		for j in 3:
			for dx in [-1., 1.]:
				var band := part(
					stake, Vector3(dx * .197, 3.4 + j * .67, 0), Vector3(.54, .17, .08), metal
				)
				band.rotation.z = -dx * .68
		part(stake, Vector3(0, 5.94, 0), Vector3(.96, .11, .08), metal)
		if finish:
			for a in 4:
				for b in 4:
					if (a + b) % 2:
						part(
							stake,
							Vector3((a - 1.5) * .23, 5.98 + b * .23, 0),
							Vector3(.231, .231, .09),
							metal
						)
			part(stake, Vector3(0, 6.32, 0), Vector3(.92, .92, .07), paint)


func part(parent: Node3D, p: Vector3, size: Vector3, color: Color) -> Node3D:
	var node := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	node.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = .38
	mat.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_OBJECT_DITHER
	mat.distance_fade_min_distance = 2.
	mat.distance_fade_max_distance = 4.
	mesh.material = mat
	node.position = p
	parent.add_child(node)
	return node


func crossed(k: int, a: Vector2, b: Vector2) -> bool:
	var dir := heading(k)
	var d0 := (a - course[k]).dot(dir)
	var d1 := (b - course[k]).dot(dir)
	if d0 > 0. or d1 <= 0.:
		return false
	return a.lerp(b, -d0 / (d1 - d0)).distance_squared_to(course[k]) <= width * width


func recover(i: int, where: Vector2):
	if not timed() or ended:
		return
	var r: Run = run[i]
	r.last = where
	r.rotation = Vector3.ZERO
	r.was_airborne = false
	r.pending = 0.
	if is_race():
		r.invalid = true
		r.sixty = 0.


func style(r: Run, m, dt: float):
	r.flash -= dt
	if m.disabled > 0.:
		r.pending = 0.
		r.was_airborne = false
		return
	if m.flying:
		if not r.was_airborne:
			r.rotation = Vector3.ZERO
			r.whip = 0.
		# Count flips and rolls around the chassis, spins around the horizon.
		var rate: Vector3 = m.basis.transposed() * m.spin
		r.rotation += Vector3(rate.x, m.spin.y, rate.z) * dt
		var dir := Vector2(m.basis.z.x, m.basis.z.z)
		var launch := Vector2(m.launch_direction.x, m.launch_direction.z)
		r.whip = maxf(r.whip, absf(launch.angle_to(dir)))
	elif r.was_airborne and m.touchdown > .2:
		var flips := floori((absf(r.rotation.x) + .86) / TAU)
		var rolls := floori((absf(r.rotation.z) + .45) / TAU)
		var spins := floori((absf(r.rotation.y) + .88) / TAU)
		var whipped := r.whip > .54 and absf(r.rotation.x) < 1.8 and flips + rolls + spins == 0
		var points := (
			roundi(m.last_air * 120 + m.last_distance * 2.)
			+ 900 * flips
			+ 750 * rolls
			+ 720 * spins
			+ (280 if whipped else 0)
		)
		r.pending += points
		r.settle = .28
		if flips:
			r.tricks = "BACKFLIP" if r.rotation.x < 0 else "FRONT FLIP"
		elif rolls:
			r.tricks = "ROLL"
		elif spins:
			r.tricks = "%d° SPIN" % (360 * spins)
		else:
			r.tricks = "WHIP" if whipped else "AIR"
	r.was_airborne = m.flying
	if r.pending > 0. and m.grounded:
		r.settle -= dt
		if r.settle <= 0.:
			r.score += r.pending
			r.tricks += "   +%d" % roundi(r.pending)
			r.pending = 0.
			r.flash = 1.6
	if m.stunt and m.grounded and m.v.length() > 2.:
		r.score += dt * 96.
		if r.flash <= .1:
			r.tricks = m.stunt.to_upper()
			r.flash = .25
	elif m.drift_angle() > 0.:
		# Credit distance actually travelled sideways, bounded at a broad
		# slide. Holding A in a straight line or pivoting in place earns nothing.
		var angle: float = m.drift_angle()
		var speed := Vector2(m.v.x, m.v.z).length()
		r.score += dt * speed * minf(sin(angle), .55) * 15.
		if r.flash <= .1 and r.pending == 0.:
			r.tricks = "DRIFT   %d°" % roundi(rad_to_deg(angle))
			r.flash = .25


func tick(dt: float, riders: Array, world, profile: String) -> bool:
	if not timed() or ended:
		return false
	clock += dt
	for i in riders.size():
		var m = riders[i]
		var r: Run = run[i]
		if r.finished:
			continue
		var xz := Vector2(m.p.x, m.p.z)
		if kind == DRAG and not r.sixty and Vector2(m.v.x, m.v.z).length() >= 26.8224:
			r.sixty = clock
		if kind == STYLE:
			style(r, m, dt)
		elif kind == FOLLOW and i == 0:
			follow_distance += minf(2., r.last.distance_to(xz))
			var from := origin if course.is_empty() else course[course.size() - 1]
			if follow_distance >= GAP and from.distance_to(xz) > 19. and m.disabled <= 0.:
				course.append(xz)
				r.next += 1
				add_gate(r.next - 1, world, r.next == FLAGS)
				follow_distance = 0.
				if r.next == FLAGS:
					r.finished = clock
					limit = clock + 15.
		else:
			if kind == CLIMB and m.grounded and m.disabled <= 0. and absf(xz.x - origin.x) <= width:
				r.rise = maxf(r.rise, world.height(xz.x, xz.y) - start_height)
			if is_race() and clock <= LIMIT and r.samples.size() <= floori(clock * TRACE_HZ):
				r.samples.append(Transform3D(m.basis, m.p))
			if r.next < course.size() and m.disabled <= 0.:
				var passed := crossed(r.next, r.last, xz)
				if kind == FOLLOW:
					passed = xz.distance_to(course[r.next]) <= width
				if passed:
					r.next += 1
					if r.next == (FLAGS if kind == FOLLOW else course.size()):
						r.finished = clock
						if is_race():
							r.trap = Vector2(m.v.x, m.v.z).length() * 2.2369363
							limit = clock + 12. if limit == 0. else minf(limit, clock + 12.)
							var best: float = records.get(record_id, INF)
							var time := record_seconds(clock)
							if not r.invalid and time < record_seconds(best):
								records[record_id] = time
								fresh_best = true
								if profile and clock < LIMIT:
									var path := ghost_path(profile)
									var file := FileAccess.open(path, FileAccess.WRITE)
									if file:
										file.store_var([record_id, m.kind, r.samples])
		r.last = xz
	if kind == STYLE:
		ended = clock >= limit
	else:
		ended = (limit > 0. and clock >= limit) or run.all(func(r): return r.finished > 0.)
	if not ended:
		return false
	summarize()
	credits += last_score
	return true


func summarize():
	var a: Run = run[0]
	var b: Run = run[1] if run.size() == 2 else null
	var won := 0
	if kind == FOLLOW:
		last_score = 250 if b.next == FLAGS else 0
		message = "TRAIL COMPLETE" if last_score else "%d / 10   FLAGS" % b.next
		return
	if kind == STYLE:
		var points := maxi(roundi(a.score), roundi(b.score) if b else 0)
		records[record_id] = maxi(points, records.get(record_id, 0))
		last_score = mini(500, ceili(points * .12))
		message = "%d PTS" % points
		if b:
			won = signi(roundi(a.score) - roundi(b.score))
	elif not a.finished and (not b or not b.finished):
		message = "TIME UP"
		if kind == CLIMB:
			var height := maxf(a.rise, b.rise if b else 0.)
			message = "%d FT CLIMBED" % roundi(height / .3048)
			last_score = mini(100, floori(height * 2))
			if b:
				won = int(signf(a.rise - b.rise)) if absf(a.rise - b.rise) > .15 else 0
	else:
		var both: bool = b and b.finished and a.finished
		var time := (
			a.finished
			if not b or not b.finished
			else (minf(a.finished, b.finished) if a.finished else b.finished)
		)
		message = "%.2f S" % time
		if not b:
			message = (
				("NEW BEST   " if fresh_best else ("UNRANKED   " if a.invalid else "FINISH   "))
				+ message
			)
		last_score = 200 if both else 125
		if b:
			won = int(signf(b.finished - a.finished)) if both else (1 if a.finished else -1)
	if b:
		message = (
			("P1 WINS" if won > 0 else ("P2 WINS" if won < 0 else "TIE")) + "   /   " + message
		)


func ghost_path(profile: String) -> String:
	var key := record_key(kind) + ("-" + str(race_seed) if kind == CUSTOM else "")
	return profile.get_basename() + "-ghost-" + key + ".dat"


func load_ghost(profile: String, world):
	if not profile or not visible_ghost or not is_race() or run.size() != 1:
		return
	var path := ghost_path(profile)
	if not FileAccess.file_exists(path):
		return
	var file := FileAccess.open(path, FileAccess.READ)
	if not file or file.get_length() > 256000:
		return
	var data = file.get_var()
	if (
		not data is Array
		or data.size() != 3
		or data[0] != record_id
		or not data[1] is int
		or data[1] not in range(6)
	):
		return
	if not data[2] is Array or data[2].size() < 2 or data[2].size() > int(LIMIT * TRACE_HZ) + 2:
		return
	for pose in data[2]:
		if not pose is Transform3D or not pose.is_finite():
			return
	ghost_samples = data[2].duplicate()
	if DisplayServer.get_name() == "headless":
		return
	var machine := Machine.new(world, data[1])
	machine.spawn(origin, direction)
	var rig := Rig.new()
	ghost = rig
	add_child(ghost)
	rig.setup(machine, false)
	rig.sync()
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glass.albedo_color = Color(.15, .91, 1., .088)
	for mesh in ghost.find_children("*", "MeshInstance3D", true, false):
		# Replace the per-surface finish so teardown never exposes stale
		# layer overrides while removing the transparent vehicle.
		for k in mesh.mesh.get_surface_count():
			mesh.set_surface_override_material(k, glass)
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ghost.visible = false


func sync(position_now: Vector3):
	if ghost:
		var n := clock * TRACE_HZ
		var k := floori(n)
		ghost.visible = (
			not ended
			and k + 1 < ghost_samples.size()
			and ghost_samples[k].origin.distance_squared_to(position_now) > 6.
		)
		if ghost.visible:
			ghost.transform = ghost_samples[k].interpolate_with(ghost_samples[k + 1], n - k)
