extends SceneTree

static var spec = preload("res://tests/RideFixtures.cs").new()
static var RaceSessionApi = load("res://src/gameplay/RaceSession.cs")
static var RideEventsApi = load("res://src/gameplay/RideEvents.cs")
const Game = preload("res://src/main.tscn")
const DT := 1. / 120.
const IDLE := [0., 0., 0., 0., 0., false]
const GO := [1., 0., 0., 0., 0., false]
var profile := "res://build/check-events-%d.cfg" % OS.get_process_id()
var checks := 0
var failures := 0


func _initialize():
	run.call_deferred()


func expect(condition: bool, label: String):
	checks += 1
	if not condition:
		failures += 1
		printerr("FAIL ", label)


func select_item(g, label: String, cmd := "ok"):
	g.cursor = g.rows().find(label)
	assert(g.cursor >= 0)
	g.press(-2, cmd)


func game():
	var g = Game.instantiate()
	g.demo = true
	g.store_path = profile
	g.event_profile = profile
	root.add_child(g)
	return g


func drive(g, seconds: float, first := GO, second := GO):
	for tick in roundi(seconds / DT):
		g.advance(DT, [first, second])


# Head for a point at a pace that suits the ground, as any rider would.
func toward(rider, goal: Vector2, pace: float) -> Array:
	var nose := Vector2(rider.basis.z.x, rider.basis.z.z)
	var turn := nose.angle_to(goal - Vector2(rider.p.x, rider.p.z))
	var speed: float = rider.v.dot(rider.basis.z)
	return [clampf(.3 * (pace - speed) + .22, 0., 1.), clampf(.2 * (speed - pace), 0., .8), clampf(2.2 * turn, -1., 1.), 0., 0., false]


func run():
	# Decimal ConfigFile output can round the last bit of a 120 Hz clock.
	# A tie on disk is still a tie. A one-tick improvement must count.
	var time := 0.
	for tick in 1694:
		time += DT
	var cfg := ConfigFile.new()
	cfg.set_value("playground", "record", time)
	var parsed := ConfigFile.new()
	expect(parsed.parse(cfg.encode_to_text()) == OK, "read a legacy sprint time")
	var restored: float = parsed.get_value("playground", "record")
	expect(RaceSessionApi.Seconds(restored) == RaceSessionApi.Seconds(time), "an equal time keeps its ghost")
	expect(RaceSessionApi.Seconds(time - DT) < RaceSessionApi.Seconds(restored), "a faster tick wins")
	var g = game()
	var ev = g.event
	select_item(g, "Activity", "right")
	expect(g.activity == spec.RideEventsSprint, "choose the sprint")
	select_item(g, "Ride")
	expect(ev.is_race() and ev.course.size() == 5, "sprint gates")
	drive(g, 1.)
	expect(g.riders[0].v.is_zero_approx() and ev.clock == 0., "hold until green")
	g.pause_ride()
	var t: float = ev.countdown
	g._physics_process(1.)
	expect(ev.countdown == t, "countdown freezes")
	g.resume()
	for tick in 60 * 120:
		if ev.ended: break
		g.advance(DT, [toward(g.riders[0], ev.course[ev.run[0].next], 14.)])
	expect(ev.ended and ev.run[0].next == 5 and ev.credits == 125, "solo sprint pays on finish")
	print("Sprint  ", ev.message)
	var best: float = ev.records.get(RideEventsApi.record_key(spec.RideEventsSprint), 0.)
	g.press(-2, "reset")
	expect(ev.countdown > 2.9 and ev.ghost_samples.size() > 40, "retry loads recorded best")
	# Getting up after a fall costs time. Only a recovery costs the ranking.
	drive(g, 5.)
	var fell: Vector3 = g.riders[0].p
	var reached: int = ev.run[0].next
	g.riders[0].physics.Crash(Vector3.ZERO, Vector3.ZERO)
	g.press(-2, "reset")
	drive(g, spec.MachineThrowTime + DT, IDLE)
	expect(g.riders[0].disabled == 0. and not ev.run[0].invalid and ev.run[0].next == reached
		and g.riders[0].p.distance_to(fell) < 30., "getting up keeps the run and the place")
	g.recover(0)
	expect(ev.run[0].invalid and ev.run[0].next == reached, "a recovery keeps the gate and costs the ranking")
	g.garage()
	g.layout = 2
	g.activity = spec.RideEventsDrag
	g.selection = [4, 5]
	select_item(g, "Ride")
	g.press(-3, "ok")
	drive(g, 27.)
	expect(g.active == 2 and g.layout == 2 and ev.credits == 325, "split drag pays both finishers")
	expect(ev.records.get(RideEventsApi.record_key(spec.RideEventsSprint), 0.) == best, "each route keeps its record")
	print(
		"Airstrip  ",
		ev.message,
		" 0-60 ",
		ev.run[0].sixty,
		" ",
		ev.run[1].sixty,
		" trap ",
		ev.run[0].trap,
		" ",
		ev.run[1].trap
	)
	for i in 2:
		var r = ev.run[i]
		expect(ev.ended and r.finished > 0. and r.next == 4, "standing half mile %d" % i)
		expect(r.sixty > 0. and r.sixty < 5. and r.trap > 105., "0-60 and trap %d" % i)
	g.pause_ride()
	select_item(g, "Retry event")
	expect(ev.countdown == 3. and ev.run[0].next == 0, "fresh countdown")
	g.garage()
	g.selection = [0, 1]
	g.activity = spec.RideEventsStyle
	g.layout = 0
	g.launch()
	# The beach is flat. Run with the wind over a high crest.
	drive(g, 3.1)
	g.riders[0].spawn(Vector2(1702., -278.), -.29)
	for i in 13: drive(g, 1., toward(g.riders[0], Vector2(1619., 0.), 40.))
	expect(ev.run[0].score > 250, "landings score points")
	drive(g, 48., IDLE)
	expect(ev.ended and ev.records.get("3", 0.) > 0., "freestyle final")
	g.garage()
	g.activity = spec.RideEventsFollow
	g.layout = 1
	select_item(g, "Ride")
	g.press(-3, "ok")
	drive(g, 4., GO, IDLE)
	# Follow the lead bike through actual, previously disturbed ruts.
	# Correct steering from lateral error and velocity at the next flag. Nobody
	# steers the lead, which wanders off on loose sand, so follow it firmly.
	for n in 17 * 120:
		var follower = g.riders[1]
		var next: int = ev.run[1].next
		var aim: float = ev.course[next].x if next < ev.course.size() else g.riders[0].p.x
		var steer := clampf(.03 * (follower.p.x - aim) + .083 * follower.v.x, -.23, .23)
		g.advance(DT, [GO, [1., 0., steer, 0., 0., false]])
		if ev.ended:
			break
	expect(ev.ended and ev.run[1].next == 10 and ev.last_score > 0, "follow both through 10 flags")
	print("Follow  ", ev.message, "  ", ev.run[0].next, "  ", ev.run[1].next)
	g.garage()
	g.layout = 0
	g.activity = spec.RideEventsBuild
	select_item(g, "Ride")
	g.press(-2, "gate")
	expect(ev.course.is_empty(), "reject accidental start tap")
	drive(g, 2.75)
	g.press(-2, "gate")
	expect(ev.course.size() == 1 and not ev.save_course(), "require two gates")
	g.press(-2, "undo")
	expect(ev.course.is_empty(), "undo gate")
	g.press(-2, "gate")
	drive(g, .85)
	g.press(-2, "gate")
	if ev.course.size() < 2:
		drive(g, 2.7)
		g.press(-2, "gate")
	expect(ev.course.size() == 2, "two real placements")
	if ev.course.size() == 2:
		var gate: Vector2 = ev.course[0]
		expect(
			not ev.crossed(0, gate + Vector2(0, 1), gate - Vector2(0, 1)), "reject reverse crossing"
		)
		expect(
			not ev.crossed(0, gate + Vector2(35, -1), gate + Vector2(35, 1)), "reject outside flags"
		)
		g.pause_ride()
		select_item(g, "Save and race")
		expect(ev.kind == spec.RideEventsCustom and ev.course.size() == 2, "saved course becomes active")
		drive(g, 13.)
		expect(ev.ended and ev.run[0].finished > 0., "complete saved race")
		var route: String = ev.record_for(spec.RideEventsCustom)
		expect(ev.records.has(route), "the garage finds the time of the saved race")
		ev.origin += Vector2(0., -20.)
		ev.save_course()
		expect(ev.record_for(spec.RideEventsCustom) != route and not ev.records.has(route), "another route starts without it")
	g.garage()
	g.activity = spec.RideEventsFree
	select_item(g, "Weather", "left")
	expect(g.weather == 5 and g.value("Weather") == "Day cycle", "wrap to the solar cycle")
	select_item(g, "Weather", "left")
	select_item(g, "Weather", "left")
	select_item(g, "Workshop")
	select_item(g, "Gearbox", "right")
	select_item(g, "Paint", "left")
	select_item(g, "Wheels", "right")
	select_item(g, "Exhaust", "right")
	expect(g.trims[0][0] == [1, 4, 1, 1], "vehicle finish")
	select_item(g, "Walk around")
	expect(g.mode == spec.RideGameModeWalk, "inspect vehicle")
	g.press(-2, "back")
	expect(g.mode == spec.RideGameModeShop, "leave showroom")
	var earned: int = ev.credits
	select_item(g, "Badges")
	expect(ev.credits == earned - 300 and g.trophies == 1, "spend earned credits")
	select_item(g, "Done")
	select_item(g, "Ride")
	expect(g.riders[0].manual, "manual equipped")
	drive(g, .51)
	g.press(-2, "shift_up")
	expect(g.riders[0].gear == 2, "manual shift")
	g.advance(DT, [[1., 0., 0., 0., 0., false, Vector2.ZERO, false, true]])
	expect(g.riders[0].physics.Clutch == 0., "disconnect clutch")
	g.garage()
	var survey = preload("res://tests/IslandFixture.cs").new()
	for distance in 3:
		expect(g.value("Tow rescue") == ["Kite Field • 30 ft", "Heron Flats • 90 ft", "Painted Slots • 180 ft"][distance], "the pull names its place")
		var blocked: PackedVector2Array = survey.Blocked(distance)
		expect(blocked.is_empty(), "nothing solid on tow route %d: %s" % [distance, blocked])
		select_item(g, "Tow rescue", "right")
	for distance in [1, 2]:
		select_item(g, "Tow rescue", "right")
		select_item(g, "Tow rescue")
		g.press(-3, "ok")
		g.press(-2, "tow")
		drive(g, 1., GO, IDLE)
		drive(g, 8., GO, GO)
		print(
			"Rescue ",
			distance,
			" ",
			g.rescue.elapsed,
			" ",
			g.tow.attached,
			" ",
			g.rescue.invalid,
			" ",
			g.riders[1].p
		)
		expect(g.rescue.finished, "rescue route %d" % distance)
		g.garage()
	var bank: int = g.event.credits
	g.demo = false
	g.save_stats()
	g.demo = true
	g.free()
	g = Game.instantiate()
	g.store_path = profile
	root.add_child(g)
	g.demo = true
	expect(
		g.weather == 3 and g.trims[0][0] == [1, 4, 1, 1] and g.trophies == 1,
		"persistent trim and climate"
	)
	expect(
		(
			g.event.credits == bank
			and g.event.records.get(RideEventsApi.record_key(spec.RideEventsSprint), 0.) == best
			and g.event.saved_course.size() == 3
		),
		"persistent rewards and route"
	)
	g.free()
	for key in [RideEventsApi.record_key(spec.RideEventsSprint), RideEventsApi.record_key(spec.RideEventsCustom), RideEventsApi.record_key(spec.RideEventsDrag)]:
		DirAccess.remove_absolute(
			ProjectSettings.globalize_path(profile.get_basename() + "-ghost-" + str(key) + ".dat")
		)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(profile))
	print("Playground: %d checks, %d failures" % [checks, failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)
