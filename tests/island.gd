extends SceneTree
# The survey, the sea around it and the way back to shore.

static var spec = preload("res://tests/RideFixtures.cs").new()
const Game = preload("res://src/main.tscn")
const Sand = preload("res://src/simulation/terrain/Sand.cs")
const DT := 1. / 120.
const GAS := [1., 0., 0., 0., 0., false]
const PARK := [0., 0., 0., 0., 0., false]
enum { SAND, TURF, LITTER, MUD, LAVA, STONE, SALT, GRAVEL }
var lab := preload("res://tests/IslandFixture.cs").new()
var checks := 0
var failures := 0


func _initialize():
	run.call_deferred()


func expect(ok: bool, label: String):
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", label)


func survey(s: Sand):
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var whole := true
	var smooth := true
	var same := true
	var ship: Vector2 = preload("res://tests/DriftFixture.cs").new().At(Vector2.ZERO)
	for i in 4000:
		var p := Vector2(rng.randf_range(-4200., 4200.), rng.randf_range(-4200., 4200.))
		whole = whole and absf(lab.Shares(p) - 1.) < .02
		# Around the ship lies sand that storms move.
		same = same and (absf(s.base(p.x, p.y) - lab.Height(p)) < 1.5 or p.distance_to(ship) < 100.)
		# The ground has no step at the edge of a survey cell.
		var cell := (p / 4.).round() * 4.
		for step in [Vector2(.002, 0.), Vector2(0., .002)]:
			var at := Vector2(cell.x, p.y) if step.x > 0. else Vector2(p.x, cell.y)
			var h := [-3., -1., 1., 3.].map(func(k): return s.base(at.x + k * step.x, at.y + k * step.y))
			smooth = smooth and absf(h[2] - h[1] - .5 * (h[1] - h[0] + h[3] - h[2])) < .01
	expect(whole, "materials cover the whole ground")
	expect(smooth, "no seam between survey cells")
	expect(same, "ground follows the survey")
	# The finer sheets begin without a step. The one of the gravel pit holds a lip that two metres could not.
	for sheet: Rect2 in lab.Sheets():
		var step := 0.
		for k in 400:
			var u := k / 400.
			for p in [sheet.position + Vector2(u * sheet.size.x, 0.), sheet.position + Vector2(0., u * sheet.size.y),
					sheet.end - Vector2(u * sheet.size.x, 0.), sheet.end - Vector2(0., u * sheet.size.y)]:
				var out := Vector2(.001, 0.) if is_equal_approx(p.x, sheet.position.x) or is_equal_approx(p.x, sheet.end.x) else Vector2(0., .001)
				for inside in [0., .5, 1.]:
					var at: Vector2 = p + inside * (sheet.get_center() - p).sign() * out.sign()
					step = maxf(step, absf(lab.Height(at + out) - 2. * lab.Height(at) + lab.Height(at - out)))
		expect(step < .002, "no seam around the sheet at %s, %.4f m" % [sheet.position, step])
	var grades := range(248, 258).map(func(k): return lab.Height(lab.Point(22, k + 1.)) - lab.Height(lab.Point(22, k)))
	expect(grades.max() > .27 and grades.min() < .06, "the first tabletop has a straight face and a lip, %s" % [grades])
	# Nobody falls off the edge of the numbers, whichever way they leave.
	var deep := true
	for k in 81:
		var out := 4090. + k * .1
		for p in [Vector2(out, 7.), Vector2(-out, 7.), Vector2(7., out), Vector2(7., -out)]:
			deep = deep and lab.Height(p) < -40.
	expect(deep, "the survey ends in deep sea on all four sides")
	for p in [Vector2(5000., 0.), Vector2(-9000., 4000.), Vector2(0., -4500.)]:
		expect(lab.Height(p) < -40. and lab.Depth(s, p) > 40., "open sea beyond the survey")
	var names := {}
	for id in spec.PlaceIds:
		var at: Vector2 = spec.PlaceAt(id)
		var place: String = spec.PlaceName(id)
		names[place] = true
		var grade := Vector2(lab.Height(at + Vector2(2., 0.)) - lab.Height(at - Vector2(2., 0.)),
			lab.Height(at + Vector2(0., 2.)) - lab.Height(at - Vector2(0., 2.))).length() / 4.
		expect(lab.Height(at) > 1. and lab.Height(at) > lab.Standing(at) + .3, place + " starts on dry ground")
		expect(grade < .45, place + " starts on ground that holds a machine, grade %.2f" % grade)
	expect(names.size() == 21 and not names.has(""), "twenty-one starts with their own names")
	for id in [0, 7, 14, 15, 22, 99, -3]:
		expect(spec.PlaceAt(id) == spec.PlaceAt(spec.PlaceIds[0]), "retired start %d leads to Long Beach" % id)


# Cut stone stands sheer, the road winds down past it, and the hole at the bottom has a way out.
func quarry():
	var sheer := 0
	for z in range(664, 700, 2):
		var most := 0.
		for x in range(-545, -528): most = maxf(most, lab.Height(Vector2(x - 1., z)) - lab.Height(Vector2(x + 1., z)))
		sheer += int(most > 5.5)
	expect(sheer > 13, "the lowest face drops sheer at %d of 18 places" % sheer)
	var road: Array = Array(lab.Worn(Vector2(-400., 1022.))).filter(func(p): return p.y < 860.)
	var line := PackedVector2Array()
	for k in range(0, road.size(), 3): line.append(road[k])
	expect(lab.Height(line[0]) > 70. and lab.Height(line[-1]) < 36., "the haul road leads from the rim to the floor")
	for model in [0, 5]:
		var r: Dictionary = lab.Ride(line, model, 11., 80., false)
		print("  down the haul road with model %d: %.1f s, off %.1f m, air %.2f s" % [model, r.seconds, r.off, r.air])
		expect(r.done and r.crashes == 0 and r.off < 4., "model %d rides down the haul road" % model)
	var hole := Vector2(-526., 700.)
	expect(lab.Standing(hole) - lab.Height(hole) > 6., "deep water under the first bench")
	var steep := 0.
	var out := func(k): return Vector2(-528., 710.).lerp(Vector2(-456., 722.), k / 18.)
	for k in 18: steep = maxf(steep, (lab.Height(out.call(k + 1)) - lab.Height(out.call(k))) / 4.)
	expect(steep < .3 and lab.Height(out.call(18)) > lab.Standing(hole) + .3, "a slope leads out from the bottom, %.2f at most" % steep)


func falls():
	var lip := Vector2(-785., -270.)
	var out := Vector2(.8, -.6)
	var drop: float = lab.Height(lip - 2. * out) - lab.Height(lip + 6. * out)
	expect(drop > 21., "the river falls %.1f m" % drop)
	var hanging := range(-6, 7).filter(func(s): return lab.Standing(lip + s * out) > lab.Height(lip + s * out))
	expect(hanging.is_empty(), "no sheet of water hangs in the air, but at %s" % [hanging])
	var deep: Vector2 = lip + 20. * out
	expect(lab.Standing(lip + 11. * out) - lab.Height(lip + 11. * out) > 2. and lab.Standing(deep) - lab.Height(deep) > 5.5, "it lands in deep water")
	var steep := 0.
	for k in range(20, 46): steep = maxf(steep, .5 * (lab.Height(lip + (k + 2.) * out) - lab.Height(lip + k * out)))
	expect(steep < .5, "a slope leads out of the pool, %.2f at most" % steep)
	for way in [["foot", Vector2(-572., -633.), 78.], ["edge", Vector2(-646., -329.), 102.]]:
		var line: PackedVector2Array = lab.Worn(way[1])
		# The one to the foot goes on into the cave, where the hill stands over it.
		if way[0] == "foot": line = line.slice(0, -5)
		expect(absf(lab.Height(line[-1]) - way[2]) < 3., "a trail leads to the %s, %.1f" % [way[0], lab.Height(line[-1])])
		for model in [0, 5]:
			var r: Dictionary = lab.Ride(line, model, 11., 90., false)
			print("  to the %s of the fall with model %d: %.1f s, off %.1f m, air %.2f s" % [way[0], model, r.seconds, r.off, r.air])
			expect(r.done and r.crashes == 0 and r.off < 4., "model %d rides to the %s of the fall" % [model, way[0]])


func materials(s: Sand):
	var most := {
		SAND: Vector2(1376., -740.), TURF: Vector2(57., 675.), LITTER: Vector2(-400., -700.), MUD: Vector2(-60., -1100.),
		LAVA: Vector2(-2120., 1500.), SALT: spec.PlaceAt(spec.PlaceIds[9])
	}
	for soil in most:
		expect(lab.Share(most[soil], soil) > .5, "soil %d where the plan puts it, %.2f" % [soil, lab.Share(most[soil], soil)])
	var wet: Vector2 = lab.Strand(130., 1.)
	var dune: Vector2 = most[SAND]
	var bog: Vector2 = most[MUD]
	expect(lab.Moisture(wet) > .5 and lab.Moisture(dune) < .3, "wet at the waterline, dry in the dunes")
	var loose := Vector2.ZERO
	for i in 40:
		var shore: Vector2 = lab.Strand(130. + i * 3., 1.)
		loose += Vector2(s.soil.Layers(shore.x, shore.y, 0.).x, s.soil.Layers(dune.x, dune.y + i * 3., 0.).x) / 40.
	expect(loose.x < .8 * loose.y, "wet sand is firmer than dune sand, %.2f and %.2f" % [loose.x, loose.y])
	expect(s.contact_layers(dune.x, dune.y, 0).y < .15, "dry sand above high tide")
	expect(lab.Bed(s, bog).x > lab.Bed(s, most[TURF]).x, "mud gives way where turf holds")
	# One ground, several colours of sand.
	var gold := lab.Tint(dune)
	var black := lab.Tint(spec.PlaceAt(spec.PlaceIds[12]))
	expect(gold.r > gold.b + .1 and gold.get_luminance() > 2. * black.get_luminance(), "gold dunes, black ash")


# What a steep slope does to soil, to sand and to rock.
func slopes(s: Sand):
	var rng := RandomNumberGenerator.new()
	rng.seed = 23
	var soil := 0.
	var steep := 0
	var slide := 0.
	var slides := 0
	var gentle := 0.
	var level := 0
	var ledge := 0.
	var step := 0.
	for i in 60000:
		var p := Vector2(rng.randf_range(-2700., 2700.), rng.randf_range(-2900., 2400.))
		var h: float = lab.Height(p)
		if h < 3. or lab.Wear(p) > .02: continue
		var slope: float = lab.Slope(p)
		var sand: float = lab.Share(p, SAND)
		if slope > .95:
			steep += 1
			soil += lab.Share(p, TURF) + lab.Share(p, LITTER) + lab.Share(p, MUD)
		elif slope > .60 and slope < .68 and sand > .9:
			slides += 1
			slide += lab.Grip(s, p)
		elif slope < .3 and sand > .98:
			level += 1
			gentle += lab.Grip(s, p)
		if slope > 1.7 and steep % 12 == 0:
			# Down the wall a centimetre at a time.
			var fall := Vector2(lab.Height(p - Vector2(1., 0.)) - lab.Height(p + Vector2(1., 0.)),
				lab.Height(p - Vector2(0., 1.)) - lab.Height(p + Vector2(0., 1.))).normalized()
			var last: float = s.height(p.x, p.y)
			for k in 300:
				var q := p + fall * k * .01
				var top: float = s.height(q.x, q.y)
				step = maxf(step, absf(top - last))
				ledge = maxf(ledge, absf(top - lab.Height(q)))
				last = top
	expect(steep > 500 and soil / steep < .05, "rock shows where it is steep, %.3f soil on %d spots" % [soil / steep, steep])
	expect(slides > 60 and slide / slides < .62 * gentle / level,
		"a slip face gives way, grip %.2f against %.2f on %d spots" % [slide / slides, gentle / level, slides])
	expect(ledge > .8 and ledge < 4., "beds step out of a wall, %.2f m" % ledge)
	expect(step < .30, "every ledge can be followed, %.2f m in a centimetre" % step)


# Wheels have pressed two lines into the soft ground of a track.
func ruts(s: Sand):
	var rise := {0.: 0., .82: 0., 1.75: 0.}
	var spots := 0
	var step := 0.
	for id in lab.Count:
		for at in range(30, int(lab.Length(id)) - 30, 23):
			var p: Vector2 = lab.Point(id, at)
			var ahead: Vector2 = lab.Point(id, at + 2.) - p
			if lab.Wear(p) < .6 or lab.Share(p, TURF) + lab.Share(p, SAND) < .8: continue
			var side := ahead.normalized().orthogonal()
			spots += 1
			for away in rise:
				for hand in [-1., 1.]:
					var q: Vector2 = p + side * away * hand
					rise[away] += .5 * (s.height(q.x, q.y) - lab.Height(q))
			var last := 3.
			for k in 120:
				var line: float = lab.Line(p + side * (.05 * k - 3.))
				if k > 0: step = maxf(step, absf(line - last))
				last = line
	for away in rise: rise[away] *= 100. / maxi(1, spots)
	expect(spots > 100 and rise[.82] < rise[0.] - .8 and rise[.82] < rise[1.75] - 1.2,
		"ruts lie %.1f cm deep, the crown %.1f, the banks %.1f, on %d spots" % [-rise[.82], rise[0.], rise[1.75], spots])
	expect(step < .09, "and no sample shows in them, %.3f m in 5 cm" % step)


# The nearest water two metres deep.
func afloat(from: Vector2) -> Vector2:
	for r in range(10, 600, 10):
		for i in 24:
			var p := from + Vector2.from_angle(TAU * i / 24.) * r
			if lab.Height(p) < -2.: return p
	return from


func tide(s: Sand):
	var low := INF
	var high := -INF
	for i in 72:
		var t := i * 10.
		low = minf(low, lab.Tide(t))
		high = maxf(high, lab.Tide(t))
		expect(absf(lab.Tide(t) - lab.Tide(t + 720.)) < 1e-9, "one tide each day")
	expect(low < -.85 and low > -1. and high > .85 and high < 1., "tide of about .9 m")
	# The waterline walks up and down the beach.
	var line: Vector2 = lab.Strand(130., 0.)
	var dry := 0
	var under := 0
	for i in 72:
		if lab.Level(line, i * 10.) > s.height(line.x, line.y): under += 1
		else: dry += 1
	expect(dry > 12 and under > 12, "the mean waterline is both dry and covered, %d and %d" % [dry, under])
	var swing := func(p: Vector2) -> float:
		var lo := INF
		var hi := -INF
		for i in 720:
			var h: float = lab.Level(p, i * .1) - lab.Tide(i * .1)
			lo = minf(lo, h)
			hi = maxf(hi, h)
		return hi - lo
	var open: float = swing.call(lab.Offing(Vector2(-2280., 1560.), -45.))
	var beach: float = swing.call(lab.Strand(130., -45.))
	var bay: float = swing.call(afloat(spec.PlaceAt(spec.PlaceIds[4])))
	var crater: float = swing.call(afloat(spec.PlaceAt(spec.PlaceIds[6])))
	print("  Swell in one set: Blackreach %.2f m, Long Beach %.2f m, Heron Flats %.2f m, crater %.2f m" % [open, beach, bay, crater])
	expect(open > 1.5 and beach > .9, "surf on the open shores")
	expect(bay < .25 * beach and crater < .4 * beach, "calm water behind the spit and in the crater")
	var lake := Vector2(1272., -548.)
	expect(lab.Standing(lake) > 20. and absf(lab.Level(lake, 0.) - lab.Level(lake, 360.)) < .05, "the lake keeps its own level")
	expect(lab.Depth(s, lake) > .1 and lab.Flow(lake).length() < .1, "water without a current in the lake")
	expect(lab.Flow(Vector2(-492., -572.)).length() > .3, "the river runs")


func dispatch():
	var g = Game.instantiate()
	g.demo = true
	root.add_child(g)
	for id in [spec.PlaceIds[0], spec.PlaceIds[1], spec.PlaceIds[12]]:
		g.site = id
		g.launch()
		# Steep dunes may leave no level spot in reach. The game then says so.
		var found := 0
		for i in 10:
			g.atlas.calls = i
			g.atlas.dispatch(g)
			if not g.atlas.stranded: continue
			found += 1
			var at: Vector2 = g.atlas.origin
			expect(lab.Height(at) > lab.Standing(at) + .5 and lab.Height(at) > 1.4,
				"recovery call %d on dry land near %s" % [i, spec.PlaceName(id)])
			g.atlas.dispatch(g)
		expect(found > 7, "recovery calls near %s, %d of 10" % [spec.PlaceName(id), found])
		g.garage()
	g.free()


func shore():
	# Up to the body and not over the engine, wherever the weight lies.
	var body := [.78, .66, .54, .61, .76, .88]
	var engine := [1.03, .86, .85, .78, 1., 1.25]
	for model in 6:
		var depth: float = lab.Wades(model)
		print("  model %d stands in %.2f m of water" % [model, depth])
		expect(depth > body[model] and depth < engine[model], "model %d may stand in water up to its body, %.2f m" % [model, depth])
	var g = Game.instantiate()
	g.demo = true
	root.add_child(g)
	g.layout = 1
	var inland: Vector2 = lab.Strand(-300., 40.)
	var sea: Vector2 = lab.Strand(-300., -40.) - inland
	for model in [0, 5]:
		g.selection[0] = model
		g.selection[1] = 4
		g.launch()
		var m = g.riders[0]
		var parked: Vector3 = g.riders[1].p
		m.spawn(inland, atan2(sea.x, sea.y))
		var wet := false
		var back := false
		var out := 0.
		for tick in 30 * 120:
			var before: Vector3 = m.p
			g.advance(DT, [GAS if lab.Shore(Vector2(m.p.x, m.p.z)).x > -12. else PARK, PARK])
			out = maxf(out, -lab.Shore(Vector2(before.x, before.z)).x)
			for w in m.wheels: wet = wet or w.contact and w.moisture > .8
			back = m.p.distance_to(before) > 6.
			if back: break
		var at := Vector2(m.p.x, m.p.z)
		print("  model %d went %.0f m past the waterline and came back to %s, %.1f m up" % [model, out, at, lab.Height(at)])
		expect(wet and out > 8., "rides into the sea")
		expect(back and m.v.length() < .01, "sinking brings the rider back")
		expect(lab.Depth(g.sand, at) < .05 and at.distance_to(inland) < 60., "to the dry ground it came from")
		expect(g.riders[1].p.distance_to(parked) < .01, "the other rider stays put")
	g.riders[0].spawn(Vector2(-3600., -3600.))
	for tick in 4: g.advance(DT, [PARK, PARK])
	var home := Vector2(g.riders[0].p.x, g.riders[0].p.z)
	expect(lab.Depth(g.sand, home) < .05 and lab.Height(home) > .5, "even from open sea")
	g.garage()
	g.free()


# The game leaves the sea out where the walls of a valley hide it.
func horizon():
	var eye := func(p: Vector2, up: float): return Vector3(p.x, maxf(lab.Height(p), lab.Standing(p)) + up, p.y)
	expect(not lab.SeaDrawn(eye.call(Vector2(-815., -243.), 3.), .5 * PI), "no sea in the gorge of the falls")
	expect(lab.SeaDrawn(eye.call(lab.Strand(-300., 20.), 3.), 0.), "the sea on Long Beach")
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var hidden := 0
	var lost := []
	for i in 700:
		var at: Vector3 = eye.call(Vector2(rng.randf_range(-2400., 2400.), rng.randf_range(-2400., 2400.)), rng.randf_range(1., 6.))
		var yaw := rng.randf() * TAU
		if at.y < 1. or lab.SeaDrawn(at, yaw):
			continue
		hidden += 1
		if lab.SeaSeen(at, yaw):
			lost.append(at.round())
	expect(hidden > 20, "only %d valleys hide the sea" % hidden)
	expect(lost.is_empty(), "the sea is missing at %s" % [lost])


func run():
	var children := root.get_child_count()
	var s := Sand.new()
	survey(s)
	quarry()
	falls()
	materials(s)
	slopes(s)
	ruts(s)
	tide(s)
	dispatch()
	shore()
	horizon()
	await preload("res://tests/fixtures/scene_cleanup.gd").drain(self)
	expect(root.get_child_count() == children, "all game scenes left the tree")
	print("Island: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)
