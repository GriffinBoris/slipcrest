extends SceneTree
# A test track for the six machines with the classic driving and, as numbers 6 to 11, with
# the new one. Prints what they do on it, for comparing before and after a change of the
# physics. All of it takes some minutes, so name the parts, machines and grounds you want.
#   tools/godot --headless --audio-driver Dummy -s tools/test_track.gd -- turn drift kind=4,10 ground=sand,mud
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")
const Lane = preload("res://tests/fixtures/RidePark.cs")
const Pool = preload("res://tests/fixtures/FordPatch.cs")
const DT := 1. / 120.
const MPH := .44704
const NAMES := ["MX", "ATV", "rail", "Twin", "UTV", "truck", "new MX", "new ATV", "new rail", "new Twin", "new UTV", "new truck"]
# Parts that every ground gets, then parts with a course of their own.
const GROUNDS := {
	"start": "Full gas from a standstill: seconds to 30 and 60 mph, mph after 6 s",
	"stop": "Full brake from 45 mph, a little crooked: metres, and degrees off the line",
	"turn": "Full stick for 1.5 s from 6, 12 and 18 m/s: degrees the way turns / largest slide / m/s left",
	"drift": "Lever, gas and full stick for 4 s from 10, 16 and 24 m/s: slide in the end (the largest), m/s, seconds until it runs straight",
	"swing": "The stick from side to side twice from 12, 18 and 25 m/s: largest slide, slide 2 s later",
}
const COURSES := {
	"circle": "Full stick at 2, 5 and 8 m/s on dirt: radius of the way in metres",
	"roll": "Three quarters and all of the stick at 15 m/s on dirt: degrees the body rolls out of the turn",
	"donut": "Gas, brake and full stick from a standstill for 8 s, on dirt, between and on sand: turns, room",
	"whoops": "Hands off over whoops of 45, 60 and 80 cm: shake in g, nose, share of the time in the air",
	"jump": "Off a dune of 6 m: how far it turns hands off, leaning back, forward and steering",
	"land": "Falls from 2, 5 and 10 m: hardest load in g, share of the travel used",
	"climb": "Full gas for 4 s up 19, 27 and 33 degrees: metres, how much the nose rises",
	"cross": "Along slopes of 19, 27 and 33 degrees for 3 s: metres it slips, degrees it turns down, how much it leans",
	"wall": "Six rides against walls of a pit, 1 in 1.3 and 1 in 2 steep, at 8, 13 and 18 m/s: how many fall, how many get up",
	"air": "In the air, full stick for .5, 1, 1.5 and 2 s: degrees",
	"tip": "Full stick on the flat at 12 to 30 m/s, held or thrown over, with and without the lever: how many of 48 fall over, largest lean",
}
var grounds := ["sand", "dirt", "damp", "mud"]
var paddles := 0
var kind := 0
var bed
var m


func _initialize():
	run.call_deferred()


func run():
	var kinds := range(NAMES.size())
	var parts := []
	for a in OS.get_cmdline_user_args():
		var list := a.get_slice("=", 1).split(",")
		if a.begins_with("kind="): kinds = Array(list).map(func(s): return int(s))
		elif a.begins_with("ground="): grounds = Array(list)
		elif a == "paddles": paddles = 1
		else: parts.append(a)
	for part in parts if parts else GROUNDS.keys() + COURSES.keys():
		print(GROUNDS.get(part, COURSES.get(part)))
		for k in kinds:
			kind = k
			if part in COURSES: print("  %-9s        %s" % [NAMES[k], call(part)])
			else: for ground in grounds: print("  %-9s %-6s %s" % [NAMES[k], ground, call(part, ground)])
			await process_frame
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 0)


# Damp sand and mud lie in a long pool, the dry ground in a lane with one obstacle.
func lay(ground: String):
	if ground in ["damp", "mud"]:
		bed = Pool.new()
		bed.Depth = -.05
		bed.Clay = float(ground == "mud")
	else:
		bed = Lane.new()
		bed.Loose = {"sand": .7, "dirt": .12}.get(ground, .4)
	bed.reseed(0)


func launch(speed: float, at := Vector2.ZERO):
	m = MachineApi.Create(bed, kind % 6, [paddles])
	m.classic = kind < 6
	m.spawn(Vector2(-380., 0.) if bed is Pool else at, PI / 2. if bed is Pool else 0.)
	m.v = m.basis.z * speed
	m.gear = 2
	while m.gear < 6 and speed / m.wheels[-1].radius * m.ratios[m.gear] * m.gearing * 9.55 > 8800.: m.gear += 2
	for w in m.wheels: w.speed = speed / w.radius
	m.engine_omega = maxf(147., speed / m.wheels[-1].radius * m.ratios[m.gear] * m.gearing)


func step(gas := 0., brake := 0., stick := 0., lean := 0., lever := false, tilt := 0.):
	m.step(DT, gas, brake, stick, lean, tilt, lever)
	bed.settle(DT)


func pace() -> float: return Vector2(m.v.x, m.v.z).length()
func path() -> float: return atan2(m.v.x, m.v.z)
func heading() -> float: return atan2(m.basis.z.x, m.basis.z.z)
func slide() -> float: return rad_to_deg(atan2(m.v.dot(m.basis.x), maxf(.5, m.v.dot(m.basis.z))))
func nose() -> float: return rad_to_deg(asin(clampf(m.basis.z.y, -1., 1.)))
func bank() -> float: return absf(rad_to_deg(atan2(m.basis.x.y, m.basis.y.y)))
func hold(speed: float) -> float: return clampf(.3 + (speed - pace()) * .35, 0., 1.)
func fell() -> String: return " fell" if m.crash_count else ""


func start(ground: String) -> String:
	lay(ground)
	launch(0.)
	var times := ["  -", "  -"]
	for i in 720:
		step(1.)
		for n in 2: if times[n] == "  -" and pace() > [30., 60.][n] * MPH: times[n] = "%.1f" % (i * DT)
	return "%s, %s s, %3.0f mph%s" % [times[0], times[1], pace() / MPH, fell()]


func stop(ground: String) -> String:
	lay(ground)
	launch(45. * MPH)
	for i in 12: step(.2)
	var from: Vector3 = m.p
	var before := heading()
	m.v = m.v.rotated(Vector3.UP, .05)
	var i := 0
	while pace() > .4 and i < 900:
		step(0., 1.)
		i += 1
	return "%.0f m, %.0f degrees%s" % [m.p.distance_to(from), absf(rad_to_deg(angle_difference(before, heading()))), fell()]


func turn(ground: String) -> String:
	var line := []
	for gas in [.4, 1.]:
		var rides := []
		for speed in [6., 12., 18.]:
			lay(ground)
			launch(speed)
			var way := 0.
			var last := path()
			var most := 0.
			for i in 180:
				step(gas, 0., 1.)
				if pace() > .5:
					way += angle_difference(last, path())
					last = path()
				if absf(slide()) > absf(most): most = slide()
			rides.append("%3.0f/%3.0f/%2.0f%s" % [absf(rad_to_deg(way)), most, pace(), fell()])
		line.append("%3.0f%% gas %s" % [gas * 100., ", ".join(rides)])
	return " | ".join(line)


func drift(ground: String) -> String:
	var line := []
	for speed in [10., 16., 24.]:
		lay(ground)
		launch(speed)
		var held := 0.
		var most := 0.
		for i in 480:
			step(.9, 0., 1., 0., true)
			most = maxf(most, absf(slide()))
			if i >= 240: held += absf(slide()) / 240.
		var left := pace()
		var time := 0
		while time < 480 and (absf(slide()) > 6. or absf(m.spin.y) > .3):
			step(.3)
			time += 1
		line.append("%2.0f (%2.0f), %2.0f m/s, %.1f s%s" % [held, most, left, time * DT, fell()])
	return " | ".join(line)


func swing(ground: String) -> String:
	var line := []
	for speed in [12., 18., 25.]:
		lay(ground)
		launch(speed)
		var most := 0.
		for i in 420:
			step(.5, 0., [1., -1., 1., -1.][i / 48] if i < 192 else 0.)
			most = maxf(most, absf(slide()))
		line.append("%2.0f, %2.0f%s" % [most, absf(slide()), fell()])
	return " | ".join(line)


func circle() -> String:
	var line := []
	for speed in [2., 5., 8.]:
		lay("dirt")
		launch(speed)
		var way := 0.
		var turned := 0.
		for i in 840:
			var last := path()
			step(clampf((speed - pace()) * .4 + .15, 0., 1.), clampf((pace() - speed) * .3, 0., .6), 1.)
			if i < 240: continue
			way += pace() * DT
			turned += absf(angle_difference(last, path()))
		line.append("%4.1f" % (way / maxf(.01, turned)))
	return " | ".join(line)


func roll() -> String:
	var line := []
	for stick in [.75, 1.]:
		lay("dirt")
		launch(15.)
		var rolled := 0.
		for i in 180:
			step(hold(15.), 0., stick)
			if i >= 60: rolled -= rad_to_deg(atan2(m.basis.x.y, m.basis.y.y)) / 120.
		line.append("%4.1f%s" % [rolled, fell()])
	return " | ".join(line)


func donut() -> String:
	var line := []
	for ground in ["dirt", "between", "sand"]:
		lay(ground)
		launch(0.)
		var turned := 0.
		var room := Rect2()
		for i in 960:
			step(1., 1., 1.)
			turned += absf(m.spin.y) * DT
			room = room.expand(Vector2(m.p.x, m.p.z))
		line.append("%.1f in %2.0f m%s" % [turned / TAU, maxf(room.size.x, room.size.y), fell()])
	return " | ".join(line)


func whoops() -> String:
	var line := []
	for wave in [[.45, 7., 13.4], [.6, 9., 20.], [.8, 12., 27.]]:
		lay("between")
		bed.Tall = wave[0]
		bed.Spacing = wave[1]
		launch(wave[2], Vector2(0., -20.))
		var shake := 0.
		var high := 0.
		var flying := 0
		var ticks := 0
		while m.p.z < 120. and ticks < 1200 and m.crash_count == 0:
			var before: float = m.v.y
			step(hold(wave[2]))
			if m.p.z < 20.: continue
			shake += pow((m.v.y - before) / DT / 9.81, 2.)
			high = maxf(high, absf(nose()))
			flying += int(not m.grounded)
			ticks += 1
		line.append("%.1f g, nose %2.0f, air %2.0f%%%s" % [sqrt(shake / maxi(1, ticks)), high, 100. * flying / maxi(1, ticks), fell()])
	return " | ".join(line)


func jump() -> String:
	var line := []
	for way in [[0., 0., "hands off"], [-1., 0., "back"], [1., 0., "forward"], [0., 1., "steering"]]:
		lay("between")
		bed.Tall = 6.
		bed.Spacing = 50.
		launch(23., Vector2(0., -24.))
		var turned := Vector3.ZERO
		var air := 0.
		for i in 900:
			if m.grounded and air > .3: break
			if m.grounded:
				turned = Vector3.ZERO
				air = 0.
			else:
				turned += m.spin * m.basis * DT
				air += DT
			step(hold(23.) if m.grounded else 0., 0., 0. if m.grounded else way[1], 0. if m.grounded else way[0])
		for i in 120: step(hold(23.))
		line.append("%s %4.0f%s" % [way[2], rad_to_deg(turned.y if way[1] else turned.x), fell()])
	return " | ".join(line)


func land() -> String:
	var line := []
	for height in [2., 5., 10.]:
		lay("between")
		launch(14.)
		for i in 30: step(.3)
		m.p.y += height
		m.grounded = false
		for w in m.wheels: w.compression = -w.sag
		var hardest := 0.
		var used := 0.
		for i in 360:
			step(.2)
			var load := 0.
			for w in m.wheels:
				load += w.force / m.mass / 9.81
				used = maxf(used, w.compression / w.travel)
			hardest = maxf(hardest, load)
		line.append("%4.1f g, %3.0f%%%s" % [hardest, 100. * used, fell()])
	return " | ".join(line)


func climb() -> String:
	var line := []
	for grade in [.35, .5, .65]:
		lay("between")
		bed.Up = grade
		launch(12.)
		var risen := 0.
		for i in 480:
			step(1.)
			risen = maxf(risen, nose() - rad_to_deg(atan(grade)))
			if m.crash_count: break
		line.append("%3.0f m, nose %2.0f%s" % [m.p.z, risen, fell()])
	return " | ".join(line)


func cross() -> String:
	var line := []
	for grade in [.35, .5, .65]:
		lay("between")
		bed.Aside = grade
		launch(10.)
		var lean := 0.
		for i in 360:
			step(hold(10.))
			lean = maxf(lean, bank() - rad_to_deg(atan(grade)))
		line.append("%2.0f m, %3.0f, %2.0f%s" % [-m.p.x, absf(rad_to_deg(heading())), lean, fell()])
	return " | ".join(line)


func wall() -> String:
	var line := []
	for shape in [[1.3, 2.5], [2., 3.]]:
		lay("between")
		bed.Bank = shape[0]
		bed.High = shape[1]
		for n in 3:
			var speed: float = [8., 13., 18.][n]
			var falls := 0
			var ups := 0
			for i in 6:
				launch(speed, Vector2(4. * (6 * n + i), -9. - .3 * i))
				for t in 420:
					step(hold(speed) if m.p.z < 0. else .6)
					if m.crash_count or m.p.z > 9. and m.grounded: break
				falls += m.crash_count
				ups += int(m.p.z > 6. and m.crash_count == 0)
			line.append("%d, %d" % [falls, ups])
	return " | ".join(line)


func air() -> String:
	var line := []
	for way in ["back", "steering", "tilting"]:
		lay("between")
		launch(15.)
		m.p.y += 200.
		var turned := 0.
		var marks := []
		for i in 240:
			step(0., 0., float(way == "steering"), -float(way == "back"), false, float(way == "tilting"))
			turned += rad_to_deg(m.spin.length()) * DT
			if i % 60 == 59: marks.append("%.0f" % turned)
		line.append("%s %s" % [way, "/".join(marks)])
	return " | ".join(line)


func tip() -> String:
	var falls := 0
	var most := 0.
	for speed in [12., 18., 24., 30.]:
		for soft in [.1, .5, .8]:
			for lever in [false, true]:
				for over in [false, true]:
					lay("between")
					bed.Loose = soft
					launch(speed)
					var lean := 0.
					for i in 420:
						step(1., 0., -1. if over and i > 180 else 1., 0., lever)
						lean = maxf(lean, bank())
						if lean > 50.: break
					falls += int(lean > 50. or m.crash_count > 0)
					most = maxf(most, lean)
	return "%d, %.0f degrees" % [falls, most]
