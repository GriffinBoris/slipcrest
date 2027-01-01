extends SceneTree

# Machines with a cage go over by the same forces that hold them up. They roll,
# slide and dent the sand until they stand on their wheels or lie still.
const Bed = preload("res://tests/fixtures/HillDriveHill.cs")
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")
const DT := 1. / 120.
const NAMES := ["MX 450", "ATV 700", "Sand Rail", "Dune Twin", "Turbo UTV", "Trophy Truck"]
const CAGED := [2, 4, 5]
const BOTTOM := [.33, .25, .29, .22, .33, .44]
const TOP := [1.18, 1.10, 1.51, 1.02, 1.835, 2.01]

var checks := 0
var failures := 0


func expect(ok: bool, kind: int, message: String):
	checks += 1
	if not ok:
		printerr("FAIL %s %s" % [NAMES[kind], message])
		failures += 1


func _initialize():
	var afoot := 0
	for kind in CAGED:
		for speed in [14., 20., 28.]:
			skid(kind, speed)
			afoot += tumble(kind, speed)
			for thrown in [[.6, 4.], [.8, 4.], [.8, 5.], [1., 5.]]:
				away(kind, speed, thrown[0], thrown[1])
		plunge(kind, 1.)
		plunge(kind, -1.)
		capsized(kind)
		downhill(kind)
		wrecked(kind)
	expect(afoot > 2, 4, "often lands on its wheels and drives on, %d of 9" % afoot)
	for kind in [0, 1, 3]:
		tumble(kind, 20.)
	print("Rolling: %d checks, %d failures" % [checks, failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)


func machine(kind: int, loose := .82):
	var bed := Bed.new()
	bed.grade = 0.
	bed.loose = loose
	bed.reseed(0)
	var m = MachineApi.Create(bed, kind)
	m.spawn(Vector2.ZERO)
	m.parked = false
	return m


# Joules for every kilogram.
func energy(m) -> float:
	var local: Vector3 = m.basis.transposed() * m.spin
	return .5 * (m.v.length_squared() + local.dot(m.physics.Inertia * local) / m.mass) + 9.81 * m.p.y


# How far the skid plate or the roof is under the sand.
func buried(m) -> float:
	var deep := 0.
	for x in [-.6, .6]:
		for z in [-.7, .7]:
			for y in [BOTTOM[m.kind] - m.com, TOP[m.kind] - m.com]:
				var p: Vector3 = m.p + m.basis * Vector3(x * m.body_radius, y, z * m.body_reach)
				deep = maxf(deep, m.sand.height(p.x, p.z) - p.y)
	return deep


# Broadside on flat sand its tires slide before they trip it.
func skid(kind: int, speed: float):
	var m = machine(kind)
	m.v = Vector3(speed, 0., 0.)
	var lean := 0.
	for i in 360:
		m.step(DT, 0., 0., 0., 0., 0., false)
		m.sand.settle(DT)
		lean = maxf(lean, m.basis.y.angle_to(Vector3.UP))
	expect(lean < .6 and m.crash_count == 0 and m.v.length() < .5 * speed, kind, "broadside at %d m/s it leans by %.0f degrees and slows to %.0f m/s" % [speed, rad_to_deg(lean), m.v.length()])


# Thrown over, broadside into loose sand. Returns whether it drove on.
func tumble(kind: int, speed: float) -> int:
	var m = machine(kind)
	var twin = machine(kind)
	for each in [m, twin]:
		each.p.y += .8
		each.v = Vector3(speed, 0., 0.)
		each.spin = Vector3(0., 0., -5.)
	var caged: bool = kind in CAGED
	var before := energy(m)
	var lowest := before
	var regained := 0.
	var turned := 0.
	var deep := 0.
	var high := 0.
	var marks := 0
	var early := false
	var lay := 0
	for i in 1440:
		var touched: int = m.sand.touched
		m.step(DT, 0., 0., 0., 0., 0., false)
		twin.step(DT, 0., 0., 0., 0., 0., false)
		marks = maxi(marks, m.sand.touched - touched)
		m.sand.settle(DT)
		twin.sand.settle(DT)
		if caged and m.disabled > 0. and lay == 0:
			early = m.v.length() > .8
			lay = i
			m.get_up()
			twin.get_up()
		if m.disabled <= 0. and m.crash_count > 0:
			break
		if m.basis.y.y > .9 and m.v.length() < .3 and i > 240:
			break
		var now := energy(m)
		lowest = minf(lowest, now)
		regained = maxf(regained, now - lowest)
		turned += absf((m.basis.transposed() * m.spin).z) * DT
		deep = maxf(deep, buried(m))
		high = maxf(high, m.p.y - m.sand.height(m.p.x, m.p.z))
	print("  %s at %d m/s turns %.1f times, rises %.1f m, digs %.2f m, regains %.1f of %.0f J/kg%s" % [
		NAMES[kind], speed, turned / TAU, high, deep, regained, before, ", lies still" if m.crash_count else ", drives on"])
	expect(m.p == twin.p and m.basis == twin.basis and m.v == twin.v, kind, "repeats a roll exactly")
	expect(turned > 1.5, kind, "goes over at %d m/s" % speed)
	# Springs, tires and sand give back what they took and no more. That is what a
	# fall of a metre brings, or at speed a small part of what it came with.
	expect(regained < maxf(9.81, .04 * before), kind, "gains no energy at %d m/s, %.1f of %.0f J/kg" % [speed, regained, before])
	expect(deep < .35 and high < 3., kind, "stays on the sand at %d m/s" % speed)
	expect(marks <= 4, kind, "fits its marks into one tick, %d" % marks)
	if not caged:
		return 0
	expect(not early, kind, "keeps rolling until it lies still")
	expect(m.basis.y.y > .9, kind, "stands on its wheels again")
	if m.crash_count:
		return 0
	for i in 240:
		m.step(DT, 1., 0., 0., 0., 0., false)
		m.sand.settle(DT)
	expect(m.v.length() > 6., kind, "drives on after a roll")
	return 1


# Full gas on the spot where a roll ended. The sand its tires throw under its own belly
# never lifts it as high as it fell from.
func away(kind: int, speed: float, up: float, turn: float):
	var m = machine(kind)
	m.p.y += up
	m.v = Vector3(speed, 0., 0.)
	m.spin = Vector3(0., 0., -turn)
	var from: float = m.p.y
	var high := 0.
	var left := 240
	for i in 1680:
		if m.can_rise:
			m.get_up()
		var still: bool = m.basis.y.y > .9 and m.v.length() < .3 and i > 240
		var on: bool = left < 240 or still or i >= 1440
		m.step(DT, 1. if on else 0., 0., 0., 0., 0., false)
		m.sand.settle(DT)
		if on:
			high = maxf(high, m.p.y)
			left -= 1
			if not left:
				break
	expect(high < from, kind, "falls from %.1f m and drives on at %.1f m" % [from, high])


# Straight down on its nose or its tail. Its wheels push from the first centimetre they
# are in the sand, so the blow is no harder than the fall.
func plunge(kind: int, way: float):
	var m = machine(kind)
	m.basis = Basis(Vector3.RIGHT, way * PI / 2.)
	m.p.y = 3.5
	m.v = Vector3(0., -3., 0.)
	var hardest := 0.
	for i in 120:
		var falling: float = m.v.y
		m.step(DT, 0., 0., 0., 0., 0., false)
		m.sand.settle(DT)
		hardest = maxf(hardest, (m.v.y - falling) / DT / 9.81)
	expect(hardest > 5. and hardest < 20., kind, "lands on its %s with %.0f g" % ["nose" if way > 0. else "tail", hardest])


# Upside down with some way on it slides, digs its cage in and stops. Only
# then is there a reset.
func capsized(kind: int):
	var m = machine(kind)
	m.basis = Basis(Vector3.BACK, PI)
	m.p.y = TOP[kind] - m.com + .3
	m.v = Vector3(0., 0., 9.)
	var cut: float = m.sand.shifted
	var offered := -1
	for i in 1200:
		m.step(DT, 1., 0., 0., 0., 0., false)
		m.sand.settle(DT)
		if m.disabled > 0. and offered < 0:
			offered = i
			expect(m.v.length() < .8 and m.basis.y.y < .5, kind, "offers the reset at rest")
			expect(m.p.z > 2. and m.p.z < 40. and m.sand.shifted > cut, kind, "plows to a stop, %.0f m" % m.p.z)
			expect(m.impact < .5, kind, "comes to rest without a blow")
			expect(m.can_rise, kind, "need not wait once it lies still")
		if offered >= 0 and i == offered + 240:
			expect(m.disabled > 0., kind, "lies there until the driver wants up")
			m.get_up()
		if offered >= 0 and m.disabled <= 0.:
			break
	expect(offered > 0 and offered < 700, kind, "lies still in %.1f s" % (offered * DT))
	expect(m.disabled <= 0. and m.basis.y.y > .9 and m.parked, kind, "gets back on its wheels")


# On its roof down an endless face at the angle of repose. The furrow it cuts
# holds it to the pace of a slide.
func downhill(kind: int):
	var m = machine(kind)
	m.sand.grade = .6
	m.spawn(Vector2.ZERO, PI / 2.)
	m.parked = false
	m.p.y += 1.2
	m.basis *= Basis(Vector3.BACK, PI)
	var fastest := 0.
	for i in 900:
		m.step(DT, 0., 0., 0., 0., 0., false)
		m.sand.settle(DT)
		if m.basis.y.y < .3:
			fastest = maxf(fastest, m.v.length())
	expect(fastest > 1. and fastest < 14., kind, "slides down on its roof at %.0f m/s" % fastest)


func wrecked(kind: int):
	var m = machine(kind)
	m.basis = Basis(Vector3.BACK, PI)
	m.p.y = TOP[kind] - m.com + .2
	m.v = Vector3(0., -14., 5.)
	for i in 24:
		m.step(DT, 0., 0., 0., 0., 0., false)
	expect(m.crash_count == 1 and m.disabled > 3., kind, "a truly hard blow ends the ride")
