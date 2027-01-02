extends "res://tests/shared_ground.gd"
# Trees and bushes that machines ride down: what that costs, how they fall and lie, that they grow
# again, and that everybody online finds, sees and hears the same.
const Group = preload("res://src/network/RoomRide.cs")
const Peer = preload("res://src/network/RoomRider.cs")
const NAMES := ["MX 450", "ATV 700", "Sand Rail", "Dune Twin", "Turbo UTV", "Trophy Truck"]
const MPH := .44704
var lab = load("res://tests/TreesFixture.cs").new()


func run():
	for kind in 6: rides(kind)
	falls()
	room()
	# Woods with the thickness in metres, and the place beside and along the way of the guest.
	pair("trees", [1, 1], [["alder", .2, .2, -12.], ["pine", .25, -.3, -6.], ["dead", .25, .3, -1.], ["tree", .2, -.2, 4.], ["palm", .6, .78, 10.], ["alder", .3, 1.5, 13.]], true)
	pair("bushes", [0, 0], [["bush", 1., .2, -12.], ["bush", .8, -.3, -8.], ["alder", .1, .1, -3.], ["bush", 1.2, .75, 3.], ["bush", 1., 0., 8.]], false)
	pair("thick trees", [5, 5], [["pine", .5, .5, -10.], ["alder", .45, -.6, -2.], ["tree", .6, 1.3, 7.]], true)
	newcomer()
	restless()
	unseen()
	print("Trees: %d checks, %d failures" % [checks, failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)


# What a tree costs each machine: a usual pine, a bush, one of the thickest, and a trunk that lies across.
func rides(kind: int):
	var who: String = NAMES[kind]
	var hit := func(wood: String, thick: float, mph: float, seconds := 2.) -> Dictionary:
		var r: Dictionary = lab.Ram(kind, wood, thick, mph * MPH, .1, seconds, false)
		r.lost = (r.before - r.after) / MPH
		return r
	# In mph for a trunk of 17 inches, which is half of them.
	var most: float = [5., 3.2, 1.8, 4., 1.6, .8][kind]
	for mph in [25., 45.]:
		var r: Dictionary = hit.call("pine", .42, mph)
		expect(r.broke >= 0. and r.bursts and r.lost < most and not r.fell, "the %s goes through a pine of 17 in at %d mph for %.1f" % [who, mph, r.lost])
		r = lab.Follow(kind, .42, mph * MPH, .25, false)
		expect(r.low / MPH > mph * .75 and not r.fell, "the %s rides over the trunk at %d mph, %.1f left" % [who, mph, r.low / MPH])
	var bush: Dictionary = hit.call("bush", .72, 25.)
	expect(bush.broke >= 0. and absf(bush.lost) < .3 and bush.tilt > 60., "a bush lies flat for the %s and takes %.1f mph" % [who, bush.lost])
	var thick: Dictionary = hit.call("pine", .75, 25.)
	if kind == 0: expect(thick.broke < 0. and thick.fell, "30 in stop the %s from 25 mph" % who)
	elif kind != 3 and kind != 1: expect(thick.broke >= 0. and thick.lost < 8. and not thick.fell, "the %s goes through 30 in at 25 mph for %.1f" % [who, thick.lost])
	var slow: Dictionary = hit.call("pine", .42, 3., 6.)
	if kind == 5: expect(slow.broke >= 0. and not slow.bursts, "at walking pace the %s pushes a pine over whole" % who)
	else: expect(slow.broke < 0. and not slow.fell, "at walking pace a pine holds against the %s" % who)


# Trees all over the island, on slopes, at cliffs and in water.
func falls():
	for pace in [1., 8.]:
		var r: Dictionary = lab.Fall(40, pace, 7)
		print("  felled with %d m/s left: " % pace, r)
		expect(r.most < 15. and r.half < 5., "%d felled trees come to rest, the last after %.1f s" % [r.trees, r.most])
		expect(r.far < 25., "none of them goes farther than %.0f m" % r.far)
	var r: Dictionary = lab.Recall()
	expect(r.lies and r.down == 0 and r.off < 1e-3, "a replay shows a tree whole until it breaks, and then as it fell, %.4f m off" % r.off)


func room():
	for loss in [.03, .1]:
		var r: Dictionary = lab.Room(root, loss, 1)
		print("  room, %d%% lost: " % roundi(loss * 100), r)
		expect(r.moved == r.trees and r.differ == 0 and r.sums == 1, "every tree lies in the same place for everybody in a room")
		expect(r.shared > 5, "some of them are hit by two riders at once")
		expect(r.split < (.5 if loss < .05 else 1.), "a tree that is down for one is in nobody's way for long, %.2f s" % r.split)
		expect(r.twice == 0 and r.unheard == 0 and r.off < 1., "everybody who is there hears it break once, where it stood")
		expect(r.ghosts == 0, "nobody hears what broke before they came")
		expect(r.standing == r.trees and r.left == 0 and r.noise == 0, "all of them stand again for everybody, without a sound")


# Host and guest side by side between the same trees, one of which both of them hit at once.
func pair(what: String, kinds: Array, trees: Array, hears: bool):
	var players = make_pair(kinds[0], kinds[1])
	var a = players[0]
	var b = players[1]
	for g in players:
		lab.Grove(g.sand, trees)
		if hears: lab.Watch(g.sand, root)
	var lawn: Vector2 = lab.Lawn
	var lane: float = {0: 1.1, 1: 1.56, 5: 2.6}[kinds[0]]
	for m in [[a.riders[0], lane], [a.session.remote, 0.], [b.riders[0], 0.]]:
		m[0].spawn(lawn + Vector2(m[1], -24.), 0.)
		m[0].v = Vector3(0., 0., 11.)
		m[0].gear = 3
	var down := {}
	var ride = ride_ahead(a, b, 1500, func(t):
		if hears and t % 2 == 0: lab.Look(t)
		if t == 1100:
			down.merge(lab.Compare(a.sand, b.sand))
			lab.Wait(a.sand, 60.)
		if t >= 1100: lab.Regrow(a.sand)
		return cruise(a.riders[0], 11.) if a.riders[0].p.z < lawn.y + 45. else [0., 0., 0., 0., 0., true],
		func(t): return cruise(b.riders[0], 11.) if b.riders[0].p.z < lawn.y + 45. else [0., 0., 0., 0., 0., true])
	print("  pair, %s: worst correction %.2f m, %s, standing %d and %d" % [what, ride.worst, down, lab.Standing(a.sand), lab.Standing(b.sand)])
	expect(ride.valid and down.moved == trees.size(), "the riders of a pair bring down all %s" % what)
	expect(down.differ == 0, "host and guest find the %s in the same place" % what)
	expect(ride.worst < .8, "the guest is set right by less than a machine's width, %.2f m" % ride.worst)
	expect(lab.Standing(a.sand) == trees.size() and lab.Standing(b.sand) == trees.size() and lab.Compare(a.sand, b.sand).differ == 0, "the %s stand again for both" % what)
	if hears:
		var heard: Array = lab.Heard()
		print("    heard ", heard)
		expect(heard.all(func(one): return one.all(func(count): return count == 1)), "both hear each of the %s break once" % what)
	a.free()
	b.free()


func newcomer():
	var r: Dictionary = lab.Newcomer(300, 3000, .03)
	print("  newcomer ", r)
	expect(r.differ == 0 and r.all < 120., "a newcomer learns of 3,300 trees and stones, %.0f s" % r.all)
	expect(r.near <= r.cover and r.cover <= 1.5, "what lies nearby is known before the cover lifts, %.1f s" % r.near)
	r = lab.Newcomer(30, 10, .03)
	expect(r.differ == 0 and r.all < 1.5 and r.near <= r.cover, "a short list is known at once, %.1f s" % r.all)


# Every broken tree comes to rest, and stands again a minute after it broke whatever happened to it since.
func restless():
	for how in ["leans", "stirs", "is pushed"]:
		var r: Dictionary = lab.Restless(root, how)
		print("  a tree that %s: " % how, r)
		expect(absf(r.stands - 60.) < .1, "a tree that %s stands again a minute after it broke, %.1f s" % [how, r.stands])
		if how == "is pushed": expect(r.pushes > 10 and r.rests > 55., "it was pushed until just before, %d times" % r.pushes)
		else: expect(r.rests < 12., "a tree that %s comes to rest, %.1f s" % [how, r.rests])
		if how == "leans": expect(r.steep > .3 and r.crowns == 0 and r.thuds == 0, "nobody waits for its crown to come down")


# A tree that broke a minute ago, a rider who is far away, and a friend. Each place is how far away
# the tree is and how many degrees from the nose.
func unseen():
	var g = make_player(1)
	g.session = Group.new()
	var link = g.session.room
	link.hosting = true
	link.you = 1
	link.seats = {1: 0, 2: 1}
	link.prepare_world(g.session.profile(g), 0, 5)
	g.session.begin(g)
	lab.Grove(g.sand, [["pine", .3, 0., 0.]])
	lab.Bring(g.sand, 0)
	var rider = g.riders[0]
	var friend = Peer.new()
	friend.model = MachineApi.Create(g.sand, 1)
	var look := func(m, away: float, aside: float): m.spawn(lab.Lawn + Vector2(0., -away), deg_to_rad(aside))
	look.call(rider, 700., 0.)
	var still := func() -> bool:
		friend.seen = Time.get_ticks_msec()
		for i in 4: g.advance(DT, [[0., 1., 0., 0., 0., false]])
		return lab.Standing(g.sand) == 0
	lab.Wait(g.sand, 50.)
	g.session.peers[2] = friend
	look.call(friend.model, 700., 0.)
	expect(still.call(), "no tree grows before a minute is over")
	lab.Wait(g.sand, 10.)
	g.session.peers.erase(2)
	expect(still.call(), "no tree grows while nobody knows where a friend is")
	g.session.peers[2] = friend
	for one in [["a friend", friend.model, rider], ["its rider", rider, friend.model]]:
		look.call(one[2], 700., 0.)
		for place in [[5., 180.], [50., 180.], [100., 60.], [550., 0.]]:
			look.call(one[1], place[0], place[1])
			expect(still.call(), "no tree grows %d m from %s, %d degrees from the nose" % [place[0], one[0], place[1]])
	look.call(rider, 75., 180.)
	look.call(friend.model, 120., 80.)
	expect(not still.call(), "it grows once nobody could see it")
	g.free()
