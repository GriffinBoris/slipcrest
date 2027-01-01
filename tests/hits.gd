extends "res://tests/shared_ground.gd"
# Tires and bodies against stones, logs and boulders: what a machine rolls over, what stops it and
# what gives way, and that everybody online finds the same stones in the same place afterwards.
const NAMES := ["MX 450", "ATV 700", "Sand Rail", "Dune Twin", "Turbo UTV", "Trophy Truck"]
# How far beside the middle of each machine its wheels run.
const TRACK := [0., .455, .78, .49, .813, 1.01]
const MPH := .44704
const INCH := .0254
# Kilograms in a cubic metre of stone and of dry wood. Without a weight a piece is fixed.
const STONE := 2600.
const WOOD := 650.
var lab = load("res://tests/HitsFixture.cs").new()


func run():
	for kind in 6:
		rolls_over(kind)
		stops(kind)
		shoves(kind)
		stays(kind)
		gets_stuck_in_nothing(kind)
	throws()
	stands()
	island()
	room()
	for ride in [[0, 8.], [2, 12.], [5, 18.]]:
		pair(ride[0], ride[1])
	print("Hits: %d checks, %d failures" % [checks, failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)


# A stone under the left wheels, or a log across.
func hit(kind: int, part: String, inches: float, mph: float, weight := 0., aside := -1., seconds := 0.) -> Dictionary:
	var log := part == "log0"
	var at: float = 0. if log else TRACK[kind] if aside < 0. else aside
	var time := seconds if seconds > 0. else 9. / (mph * MPH) + 2.
	var r: Dictionary = lab.Hit(kind, part, inches * INCH, mph * MPH, at, 0. if log else .3, time, false, weight)
	r.left = r.low / MPH
	return r


func rolls_over(kind: int):
	var who: String = NAMES[kind]
	var r := hit(kind, "cobble0", 4., 45.)
	expect(r.left > 42. and r.high < .12 and not r.fell, "%s rolls over 4 in at 45 mph, %.1f left" % [who, r.left])
	r = hit(kind, "cobble0", 8., 25.)
	expect(r.left > 21.5 and not r.fell, "%s rolls over 8 in at 25 mph, %.1f left" % [who, r.left])
	expect(r.high > .02, "%s feels 8 in at 25 mph, %.2f m up" % [who, r.high])
	r = hit(kind, "log0", 12., 25.)
	expect(r.left > 14. and r.high > .1 and not r.fell, "%s bucks over a log of 12 in at 25 mph, %.1f left" % [who, r.left])
	if kind > 0:
		r = hit(kind, "cobble0", 8., 45., 0., 0.)
		expect(r.left > 44., "8 in between the wheels of the %s touch nothing, %.1f left" % [who, r.left])


func stops(kind: int):
	var who: String = NAMES[kind]
	var r := hit(kind, "cobble0", 30., 45.)
	expect(r.left < 12. and r.fell, "a boulder of 30 in stops the %s from 45 mph, %.1f left" % [who, r.left])
	r = hit(kind, "cobble0", 18., 45.)
	if kind in [0, 1, 3]:
		expect(r.fell, "18 in throw whoever sits on the %s" % who)
	else:
		expect(r.left > 15. and not r.fell, "%s goes on over 18 in, %.1f left" % [who, r.left])


# A loose one flies and lies still again, a heavy one hardly stirs, and what gives way costs less speed.
func shoves(kind: int):
	var who: String = NAMES[kind]
	var r := hit(kind, "cobble0", 8., 25., STONE, -1., 6.)
	expect(r.away > .1 and r.away < 12. and r.rests, "%s knocks 8 in away, %.1f m" % [who, r.away])
	r = hit(kind, "cobble0", 30., 10., STONE)
	expect(r.away < 2., "two tons hardly move for the %s at 10 mph, %.2f m" % [who, r.away])
	var fixed := hit(kind, "cobble0", 18., 45.)
	r = hit(kind, "cobble0", 18., 45., STONE)
	expect(r.away > 2. and r.left > fixed.left, "18 in give way to the %s, %.1f mph left against %.1f" % [who, r.left, fixed.left])


# The ground bears a boulder and never pushes it out. What a blow tips falls back.
func stays(kind: int):
	for blow in [[60., 25.], [46., 45.]] if kind in [0, 1, 3] else [[60., 25.]]:
		var r := hit(kind, "cobble0", blow[0], blow[1], STONE, 0., 5.)
		expect(r.away < .25 and absf(r.flown.y) < INCH and r.rests, "a boulder of %d in stays in the ground when the %s hits it at %d mph, %.3f m up" % [blow[0], NAMES[kind], blow[1], r.flown.y])


# At 120 mph a machine covers 45 cm in a tick.
func gets_stuck_in_nothing(kind: int):
	for what in [["cobble0", 30., 60.], ["log0", 12., 110.]]:
		var r := hit(kind, what[0], what[1], 120.)
		expect(r.finite and r.left < what[2], "%s does not pass through a %s at 120 mph, %.1f left" % [NAMES[kind], what[0], r.left])


func throws():
	var r := hit(0, "cobble0", 30., 45., 0., -1., 7.)
	expect(r.fell and r.late < .5, "a bike that lies beside a boulder lies still, %.2f m/s in a tick" % r.late)


func stands():
	for kind in 6:
		var pace: float = lab.Stand(kind, .2, .5, .2)
		expect(pace < .2, "%s on a slope of stones does not swing by itself, %.2f m/s" % [NAMES[kind], pace])


func island():
	var r: Dictionary = lab.Laid()
	print("  island ", r)
	expect(r.bodies > 50000 and r.twins == 0, "every loose piece of the island has a name of its own")
	expect(r.strip < 10 and r.behind > 150, "Long Beach is clear along the water and not at the foot of its dunes")


func room():
	var r: Dictionary = lab.Room(.03, 1)
	print("  room ", r)
	expect(r.moved > 25 and r.differ == 0 and r.sums == 1, "everybody in a room finds the same stones in the same place")
	expect(r.quiet < 480, "the last of them is known four seconds after the last push")
	expect(r.most < 160 and r.rate < 3000., "stones take little of a frame")
	r = lab.Stranger()
	expect(r.told == 2 and r.read and r.moved == 1 and r.kept == 1, "a stone that this island does not have is not kept, %s" % r)


# A guest rides through loose stones ahead of its host, over wires that deliver late and by turns.
func pair(kind: int, inches: float):
	var a = make_player(kind)
	var b = make_player(kind)
	a.session.link.hosting = true
	a.session.link.theirs = b.session.link.mine
	b.session.link.theirs = a.session.link.mine
	a.session.begin(a)
	b.session.begin(b)
	for g in [a, b]: lab.Strew(g.sand, "stone0", 9, 3., inches * INCH)
	var lawn: Vector2 = lab.Lawn
	var guest = b.riders[0]
	for m in [a.session.remote, guest]:
		m.spawn(lawn + Vector2(TRACK[kind], -18.), 0.)
		m.v = Vector3(0., 0., 12.)
		m.gear = 3
	a.riders[0].spawn(lawn + Vector2(-30., -22.), 0.)
	var stream = b.session.link.soil
	var poses := []
	var inputs := []
	var ground := []
	var sent := 0
	var worst := 0.
	var valid := true
	for t in 1200:
		# Out of the field before it stops. What a parked wheel stands on does not rest.
		var rides: bool = guest.p.z < lawn.y + 16.
		var input := [clampf(.3 + (12. - guest.v.length()) * .35, 0., 1.) if rides else 0., 0., 0., 0., 0., not rides]
		b.advance(DT, [input])
		if t % 4 == 0 and t % 68 != 0:
			inputs.append([t + [5, 3, 8, 4][(t / 4) % 4], b.session.prediction.append_history(RideStateApi.request(input, 0, 0, stream))])
		while inputs and inputs[0][0] <= t:
			a.session._request(a, inputs.pop_front()[1], Time.get_ticks_msec())
		a.advance(DT, [[0., 1., 0., 0., 0., false]])
		if t % 2 == 0:
			while ground and ground[0][0] <= t:
				var n: int = ground.pop_front()[1]
				valid = valid and stream.receive(n, a.sand.history[n])
			valid = valid and stream.pump(b.sand, 2. * DT)
		if a.sand.batches > sent:
			sent += 1
			a.session.link.soil.sent = sent
			ground.append([t + [6, 13, 3, 5][sent % 4], sent])
		if t % 5 == 0 and t % 85 != 55:
			poses.append([t + [5, 10, 4, 7, 4][(t / 5) % 5], RideStateApi.snapshot(a.session.pair(a), a.tow, b.session.link.mine, 0, 0, 0, a.session.prediction.ack, a.sand.ticks)])
		while poses and poses[0][0] <= t:
			var old: Vector3 = guest.p
			b.session._snapshot(b, poses.pop_front()[1], roundi((t + 1) * DT * 1000.))
			if t > 40: worst = maxf(worst, old.distance_to(guest.p))
	var r: Dictionary = lab.Compare(a.sand, b.sand)
	print("  pair, %s: worst correction %.2f m, %s" % [NAMES[kind], worst, r])
	expect(valid and r.moved > 1, "the %s of a guest moves stones" % NAMES[kind])
	expect(r.flying == 0 and r.apart == 0. and r.turned < .001, "host and guest find them in the same place")
	expect(worst < .8, "the guest is set right by less than a machine's width, %.2f m" % worst)
	a.free()
	b.free()
