extends SceneTree

const Machine = preload("res://src/machine.gd")
const Sand = preload("res://src/sand.gd")
const Spray = preload("res://src/spray.gd")
const DT := 1. / 120.
const CELL := Sand.PITCH * Sand.PITCH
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
	var ground := Sand.new()
	contact(ground)
	burnout(ground)
	var gentle := launch(ground, .44)
	var hard := launch(ground, 1.)
	print("  One-second launch, gentle / full (litres, particles) ", gentle, " / ", hard)
	expect(hard.x > 3. and hard.x > 3. * gentle.x, "breaking traction lifts more sand")
	expect(hard.y > 2. * gentle.y, "the visible burst follows wheelspin")
	print("Roost: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)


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
		var kick := s.imprint(
			at, last, .21, 1., absf(shear), DT, 0., .34, speed / .34, Vector2.DOWN, shear, 0., .92
		)
		lifted.append(s.tossed / s.shifted * CELL)
		expect(kick.y > 0. and kick.z * shear < 0., "shear sets the throw direction")
	expect(lifted[1] > lifted[0] * 1.55, "driven tread lifts a larger share of the cut")
	expect(is_equal_approx(lifted[1], lifted[2]), "reverse throws the same volume forward")


func burnout(s: Sand):
	s.reseed(0)
	var bike := Machine.new(s)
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
		for parcel in s.in_flight:
			reach = maxf(reach, end - parcel.pos.z)
			height = maxf(height, parcel.pos.y - s.base(parcel.pos.x, parcel.pos.z))
		if i % 4 == 3:
			plume.sync(bike, 4. * DT)
			bounded = bounded and plume.active <= Spray.MAX_GRIT
			for j in plume.active:
				grit = maxf(grit, end - plume.grit_points[j].z)
				front = front or plume.grit_points[j].z > .25
				if end - plume.grit_points[j].z > 3. and plume.grit_velocity[j].y < -1.:
					falling = true
	print("  Burnout physical reach %.2f m, height %.2f m, visible %.2f m" % [reach, height, grit])
	expect(reach > 5. and height > 1.35, "a fast fraction clears the near bank")
	expect(not front and bounded and grit > 4., "visible fan stays behind the loaded rear wheel")
	expect(falling, "coarse grains stay visible past the apex")
	var jets := plume.seeds.filter(func(p): return p != null and p[8])
	expect(jets.size() >= 10 and jets.size() < Spray.COUNT / 2, "dense arc and fine dust coexist")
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
			plume.sync(bike, 4. * DT)
	expect(plume.active == 0, "free revs alone do not throw grit")
	plume.free()


func volume(s: Sand) -> float:
	var total := s.tossed
	for tile in s.tiles.values():
		for h in tile.get_data().to_float32_array():
			total += h
	return total * CELL


func launch(s: Sand, gas: float) -> Vector2:
	s.reseed(0)
	var bike := Machine.new(s)
	bike.spawn(Vector2.ZERO)
	var plume := Spray.new()
	root.add_child(plume)
	for i in 120:
		bike.step(DT, gas, 0., 0., 0., 0., false)
		s.settle(DT)
		if i % 4 == 3:
			plume.sync(bike, 4. * DT)
	var result := Vector2(s.tossed * CELL * 1000., plume.active)
	expect(bike.v.z > .5 and not bike.digging, "powered launch gains speed")
	plume.free()
	return result
