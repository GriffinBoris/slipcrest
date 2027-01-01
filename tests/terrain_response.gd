extends SceneTree

static var spec = preload("res://tests/RideFixtures.cs").new()
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")

const Machine = preload("res://src/simulation/vehicles/Machine.cs")
const DT := 1. / 120.
var checks := 0
var failures := 0


const Pad = preload("res://tests/fixtures/TerrainResponsePad.cs")


func expect(condition: bool, label: String):
	checks += 1
	if not condition:
		printerr("FAIL ", label)
		failures += 1


func _initialize():
	var s := Pad.new()
	for kind in [spec.MachineRail, spec.MachineUtv, spec.MachineTruck]:
		# Buried to the sidewalls at 61 degrees, the tall truck is pushed well
		# past the 0.8 g that tips it. It has to go over there.
		for yaw in [-42., 42., 55. if kind == spec.MachineTruck else 61.]:
			land(s, kind, yaw)
	s.reseed(0)
	var m = MachineApi.Create(s, spec.MachineRail)
	m.spawn(Vector2.ZERO)
	m.p.y += .38
	m.v.y = -9.
	m.basis = Basis(Vector3.FORWARD, 1.3)
	m.physics.Flying = true
	m.air = .6
	# The cage takes it: the machine drops back onto its wheels by itself.
	for i in 240:
		m.step(DT, .0, .0, .0, .0, .0, false)
	expect(m.crash_count == 0, "a hard flank landing is no scripted crash")
	expect(m.basis.y.y > .95 and m.v.length() < 1., "it settles on its wheels")
	expect(m.wheels.all(func(w): return w.contact), "every wheel is back on the sand")
	churn(s)
	print("Terrain response: %d checks, %d failures" % [checks, failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)


func land(s: Pad, kind: int, yaw: float):
	s.reseed(0)
	var m = MachineApi.Create(s, kind)
	m.spawn(Vector2.ZERO, deg_to_rad(yaw))
	m.p.y += 1.
	m.v = Vector3(0., -6., 31.)
	m.physics.Flying = true
	m.air = .62
	m.grounded = false
	m.parked = false
	for w in m.wheels:
		w.speed = 29. / w.radius
	var catch := 0.
	for i in 180:
		m.step(DT, .22, 0., 0., 0., 0., false)
		s.settle(DT)
		catch = maxf(catch, m.physics.SideLoad)
	var label := "model %d at %d degrees " % [kind, yaw]
	expect(m.crash_count == 0 and m.basis.y.y > .75, label + "lands upright")
	expect(m.total > 15. and m.v.length() < 29., label + "sheds speed in a slide")
	expect(catch > .16 and s.shifted > .01, label + "tires dig and displace sand")


func churn(s: Pad):
	s.reseed(0)
	for i in 4:
		s.imprint(Vector3.ZERO, Vector3(0., 0., -.08), .24, 1., .1, DT)
	var compressed = s.packed(0., 0.)
	for i in 5:
		s.imprint(Vector3.ZERO, Vector3.ZERO, .24, 1., 28., DT, .0, .35, 80.,
			Vector2.DOWN, 28., .0, .83, .0, .0, .10, 1.)
	var churned = s.packed(0., 0.)
	print("Packing %.3f rolling, %.3f after shear" % [compressed, churned])
	expect(compressed > .50 and churned < compressed * .55, "spin loosens packed grains")
	var amount = s.tossed
	for tile in s.tiles.values():
		for h in tile.get_data().to_float32_array():
			amount += h
	expect(absf(amount * spec.SandPitch * spec.SandPitch) < .000001, "churning conserves volume")
