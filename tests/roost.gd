extends SceneTree

static var spec = preload("res://tests/RideFixtures.cs").new()
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")

const Machine = preload("res://src/simulation/vehicles/Machine.cs")
const Sand = preload("res://src/simulation/terrain/Sand.cs")
const Dunes = preload("res://tests/fixtures/DuneLane.cs")
const Spray = preload("res://src/rendering/effects/WheelSpray.cs")
const Slough = preload("res://src/rendering/effects/SandPlumes.cs")
const Replay = preload("res://src/camera/RideReplay.cs")
const DT := 1. / 120.
static var CELL: float = spec.SandPitch * spec.SandPitch
var checks := 0
var failures := 0


func expect(ok: bool, label: String):
	checks += 1
	if not ok:
		printerr("FAIL ", label)
		failures += 1


func _initialize():
	run.call_deferred()


func run():
	var ground := Dunes.new()
	contact(ground)
	burnout(ground)
	stream(ground)
	var gentle := launch(ground, .44)
	var hard := launch(ground, 1.)
	print("  One-second launch, gentle / full (litres, thickness of the sheet) ", gentle, " / ", hard)
	expect(hard.x > 3. and hard.x > 3. * gentle.x, "breaking traction lifts more sand")
	expect(hard.y > 2. * gentle.y, "the visible burst follows wheelspin")
	print("Roost: %d checks, %d failures" % [checks, failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)


# Hold tyre dimensions, load, distance and slip constant. Changing the
# rotation sign relative to shear distinguishes a powered lug from braking.
func contact(s: Sand):
	var lifted := []
	for speed: float in [2., 18., -18.]:
		s.reseed(0)
		var at := Vector3(0., s.height(0., 0.), 0.)
		var travel := signf(speed) * 10.
		var last := at - Vector3.BACK * travel * DT
		var shear := speed - travel
		var kick = s.imprint(
			at, last, .21, 1., absf(shear), DT, 0., .34, speed / .34, Vector2.DOWN, shear, 0., .92
		)
		lifted.append(s.tossed / s.shifted * CELL)
		expect(kick.y > 0. and kick.z * shear < 0., "shear sets the throw direction")
	expect(lifted[1] > lifted[0] * 1.55, "driven tread lifts a larger share of the cut")
	expect(is_equal_approx(lifted[1], lifted[2]), "reverse throws the same volume forward")


func burnout(s: Sand):
	s.reseed(0)
	var bike = MachineApi.Create(s)
	bike.spawn(Vector2.ZERO)
	var plume := Spray.new()
	root.add_child(plume)
	var end: float = bike.wheels.back().anchor.z
	var reach := 0.
	var grit := 0.
	var height := 0.
	var front := false
	var bounded := true
	var falling := false
	for i in 240:
		bike.step(DT, 1., 1., 0., 0., 0., false)
		s.settle(DT)
		for parcel in s.in_flight.Snapshot():
			reach = maxf(reach, end - parcel.pos.z)
			height = maxf(height, parcel.pos.y - s.base(parcel.pos.x, parcel.pos.z))
		if i % 4 == 3:
			plume.Sync(bike.physics, bike.sand.soil, bike.sand.revision, 4. * DT, true)
			bounded = bounded and plume.LiveClods <= plume.ClodLimit and plume.LiveDust <= plume.DustLimit
			var rear: int = bike.wheels.size() - 1
			var peak := -INF
			for j in plume.Strips(rear):
				for high: float in [0., .3, .6]:
					var at: Vector3 = plume.Flown(rear, j, high)
					if at.y < s.height(at.x, at.z):
						continue
					grit = maxf(grit, end - at.z)
					front = front or at.z > .25
					peak = maxf(peak, at.y)
					falling = falling or (end - at.z > 2. and at.y < peak - .3)
	print("  Burnout physical reach %.2f m, height %.2f m, visible %.2f m" % [reach, height, grit])
	expect(reach > 5. and height > 1.35, "a fast fraction clears the near bank")
	expect(not front and bounded and grit > 2.5, "visible fan stays behind the loaded rear wheel")
	expect(falling, "the sheet stays visible past its top")
	expect(plume.Sheets.Count >= 20, "the sheet reaches back without a gap")
	expect(absf(volume(s)) < .000001 and s.tossed > 0., "the flying cut is counted once")
	for tick in 480:
		s.settle(DT)
	expect(s.in_flight.is_empty() and absf(volume(s)) < .000001, "conserved after deposition")
	# Check that the long tail left a real deposit beyond the five-metre tile seam.
	var distant := 0.
	for tile in s.tiles:
		if tile.y < -1:
			for h in s.tiles[tile].get_data().to_float32_array():
				distant += h * CELL
	print("  Deposited beyond seam %.3f L" % (distant * 1000.))
	expect(distant > .0002, "distant spray lands in the terrain seen by both riders")
	s.reseed(0)
	bike.spawn(Vector2.ZERO)
	bike.manual = true
	bike.clutch_pressed = true
	for tick in 60:
		bike.step(DT, 1., 0., 0., 0., 0., false)
		s.settle(DT)
		if tick % 4 == 3:
			plume.Sync(bike.physics, bike.sand.soil, bike.sand.revision, 4. * DT, true)
	expect(plume.Amount(bike.wheels.size() - 1) == 0., "free revs alone throw nothing")
	plume.free()


func volume(s: Sand) -> float:
	var total = s.tossed
	for tile in s.tiles.values():
		for h in tile.get_data().to_float32_array():
			total += h
	return total * CELL


func launch(s: Sand, gas: float) -> Vector2:
	s.reseed(0)
	var bike = MachineApi.Create(s)
	bike.spawn(Vector2.ZERO)
	var plume := Spray.new()
	root.add_child(plume)
	for i in 120:
		bike.step(DT, gas, 0., 0., 0., 0., false)
		s.settle(DT)
		if i % 4 == 3:
			plume.Sync(bike.physics, bike.sand.soil, bike.sand.revision, 4. * DT, true)
	var result := Vector2(s.tossed * CELL * 1000., plume.Amount(bike.wheels.size() - 1))
	expect(bike.v.z > .5 and not bike.digging, "powered launch gains speed")
	plume.free()
	return result


# A backward seek only swaps the rows that are drawn, and a lighter picture keeps
# what is in the air.
func stream(s: Sand):
	s.reseed(0)
	var bike = MachineApi.Create(s)
	bike.spawn(Vector2.ZERO)
	var spray := Spray.new()
	var bank := Slough.new()
	root.add_child(spray)
	root.add_child(bank)
	var plumes := [spray]
	var replay := Replay.new()
	for i in 164:
		bike.step(DT, 1., 1., 0., 0., 0., false)
		s.settle(DT)
		if i % 4 == 3:
			spray.Sync(bike.physics, bike.sand.soil, bike.sand.revision, 4. * DT, true)
			bank.sync(s, [bike, bike], 4. * DT)
	var live: int = spray.Sheets.Count
	var sand_before = s.tossed
	expect(live > 20, "full slip keeps a long sheet in the air")
	var frame := replay.spray_snapshot(bank, plumes, null)
	var age: float = spray.StripAge(1, 8)
	spray.Sync(bike.physics, bike.sand.soil, bike.sand.revision, 0., true)
	bank.sync(s, [bike], 0.)
	expect(spray.StripAge(1, 8) == age and spray.Sheets.Count == live, "paused spray holds")
	expect(s.tossed == sand_before, "capturing a frame never duplicates sand")
	# A remote rider can go from close-up to the smallest budget in one update.
	spray.DistanceBudget(250., 9, true)
	expect(spray.Sheets.Count == live, "the lighter picture keeps what is in the air")
	spray.DistanceBudget(0., 0, false)
	for tick in 200:
		spray.Sync(bike.physics, s.soil, s.revision, DT * 4., false)
	expect(spray.Sheets.Count == 0 and spray.LiveClods == 0, "a sheet falls and clears")
	var settled := replay.spray_snapshot(bank, plumes, null)
	replay.display_spray(bank, plumes, frame)
	expect(spray.Sheets.multimesh.visible_instance_count == live, "rewind restores the sheet")
	expect(spray.LiveClods == 0 and s.tossed == sand_before, "rewind leaves live state untouched")
	replay.display_spray(bank, plumes, settled)
	expect(spray.Sheets.multimesh.visible_instance_count == 0, "restoring live samples clears replay")
	bank.free()
	spray.free()
