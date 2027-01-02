extends "res://tests/driving.gd"
# The slides of driving.gd after rain: on rock and turf that lost all the grip rain may
# take, and on damp sand. Every machine turns and stops a little later there. None of
# them lets go where it holds in the dry.
const WET := [[0., 0.], [.15, 0.], [0., .5]]
const GROUNDS := ["dry", "wet rock", "damp sand"]
var ground := 0


func expect(ok: bool, label: String):
	super(ok, "%s, %s" % [GROUNDS[ground], label])


func sand(soft: float):
	var bed = super(soft)
	bed.slick = WET[ground][0]
	bed.beach = WET[ground][1]
	return bed


func run():
	for k in MACHINES.size():
		kind = k
		for wet in [1, 2]:
			ground = wet
			slides()
			no_ice()
			if wet == 2: continue
			flicks()
			steady()
		slower()
	finish("Wet slides")


# What is left of a turn and of the brakes, and how far the tail hangs out on the way.
func slower():
	for speed in [15., 22.]:
		var turned := []
		var slid := []
		var stopped := []
		for wet in WET.size():
			ground = wet
			var bed = sand(.4)
			var m = rolling(bed, speed)
			var most := 0.
			for i in 180:
				ride(bed, m, .4, 0., 1.)
				most = maxf(most, absf(slide(m)))
			turned.append(absf(path(m)))
			slid.append(most)
			bed = sand(.1)
			m = rolling(bed, speed)
			m.v = m.v.rotated(Vector3.UP, .06)
			for i in 600:
				ride(bed, m, 0., 1., 0.)
				if m.v.length() < 1.: break
			stopped.append(m.p.length())
			expect(m.crash_count == 0 and absf(rad_to_deg(m.basis.z.signed_angle_to(Vector3.BACK, Vector3.UP))) < 20., "the brakes do not turn it round")
		print("  %-5s at %.0f m/s dry, on wet rock and on damp sand: turns by %.0f, %.0f, %.0f degrees, slides %.0f, %.0f, %.0f, stops in %.1f, %.1f, %.1f m" %
			([MACHINES[kind], speed] + turned + slid + stopped))
		ground = 1
		expect(turned[1] < turned[0] and turned[1] > .78 * turned[0], "a turn by %.0f degrees becomes one by %.0f" % [turned[0], turned[1]])
		expect(slid[1] < slid[0] + 3., "it slides by %.0f degrees, and by %.0f in the dry" % [slid[1], slid[0]])
		expect(stopped[1] > stopped[0] and stopped[1] < 1.2 * stopped[0], "it stops in %.1f instead of %.1f m" % [stopped[1], stopped[0]])
		ground = 2
		expect(turned[2] > .97 * turned[0] and slid[2] < slid[0] + 2., "a turn by %.0f degrees, %.0f in the dry" % [turned[2], turned[0]])
		expect(stopped[2] < 1.03 * stopped[0], "it stops in %.1f instead of %.1f m" % [stopped[2], stopped[0]])
