extends SceneTree

const Route = preload("res://tests/WhalebackFixture.cs")
const Sand = preload("res://src/simulation/terrain/Sand.cs")
var failures := 0
var checks := 0


func _initialize():
	run.call_deferred()


func expect(ok:bool, label:String):
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", label)


func run():
	var args := OS.get_cmdline_user_args()
	var stress := "--stress" in args
	var route := Route.new()
	survey()
	for model in (range(6) if stress else [0, 5]):
		var problem:String = route.Descent(model, false)
		expect(problem.is_empty(), problem)
		problem = route.Descent(model, true)
		expect(problem.is_empty(), problem)
	if stress:
		for seed_id in [0, 412, 999999]:
			for north in [true, false]:
				for model in 6:
					var problem:String = route.Crossing(model, seed_id, north)
					expect(problem.is_empty(), problem)
	print("Whaleback: %d checks, %d failures" % [checks, failures])
	quit(int(failures > 0))


func survey():
	var s = Sand.Create(412)
	var coast := preload("res://tests/CoastalFixture.cs").new()
	var faces := 0
	var samples := 0
	var breaks := 0
	var maximum := 0.
	# Unblended mobile dunes only. Measure the two components of the
	# surface gradient at a two-metre pitch, ignoring exposed bedrock.
	for x in range(-8176, 8184, 16):
		for z in range(-2280, -1964, 4):
			var level:float = s.base(x, z)
			if level < 16.: continue
			var bed:Vector2 = coast.MaterialAt(Vector2(x, z))
			if absf(bed.x) > .02 or bed.y < 308.: continue
			var px:float = (s.base(x + 2, z) - s.base(x - 2, z)) * .25
			var north:float = s.base(x, z - 2)
			var south:float = s.base(x, z + 2)
			var slope := rad_to_deg(atan(Vector2(px, (south - north) * .25).length()))
			samples += 1
			if slope > 28.: faces += 1
			maximum = maxf(maximum, slope)
			if level > north and level > south:
				var a:float = level - s.base(x, z - 4)
				var b:float = level - s.base(x, z + 4)
				if rad_to_deg(atan(a * .25) + atan(b * .25)) > 20.: breaks += 1
	print("  %d samples, %d lee slopes, %d sharp breaks, maximum %.2f degrees" % [samples,faces,breaks,maximum])
	expect(samples > 20000, "open sand survey")
	expect(faces > .05 * samples and faces < .31 * samples, "slip faces and gentle approaches")
	expect(maximum < 35., "settled dry slopes")
	expect(breaks > 100, "distinct brinks")
