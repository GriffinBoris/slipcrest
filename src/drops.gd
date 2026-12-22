extends RefCounted
# Keep the practice line familiar. The seventh drop follows the seed anywhere
# in the open desert, on a high shoulder with a clear runout downwind (+Z).
const Machine = preload("res://src/machine.gd")
const WILD := 6


static func scout(sand) -> Vector2:
	var rng := RandomNumberGenerator.new()
	rng.seed = sand.world_seed ^ 0x43F35
	var best := -INF
	var start := Machine.SITES[4]
	for sample in 672:
		var x := rng.randf_range(-7720., 7720.)
		var z := rng.randf_range(-7720., 7720.)
		if absf(x) < 1250. and absf(z) < 1500.:
			continue
		var h: float = sand.base(x, z)
		if h < 48.:
			continue
		var grade: float = (sand.base(x, z - 4.) - sand.base(x, z + 4.)) * .125
		var camber: float = absf(sand.base(x - 4., z) - sand.base(x + 4., z)) * .125
		if absf(grade) > .41 or grade < -.06 or camber > .29:
			continue
		var drop: float = h - sand.base(x, z + 180.)
		var roll: float = h - sand.base(x, z + 42.)
		if roll < 1. or drop < 13.:
			continue
		# Seek a smooth acceleration lane before the steeper roll-over.
		var score: float = h*.24+minf(drop,38.)-absf(roll-4.)*1.32-camber*99.-absf(grade-.09)*42.
		# A high start can hide a cliff or side drop just after the crest.
		# Score the landing corridor against the newly transported terrain.
		if score<=best:continue
		var previous:=h
		var prior_grade:=grade
		for along in range(12,124,12):
			var forward:float=sand.base(x,z+along)
			var side:float=absf(sand.base(x-11.,z+along)-sand.base(x+11.,z+along))
			var next_grade:=(previous-forward)/12.
			score-=maxf(0.,side-4.)*.34+maxf(0.,absf(next_grade)-.49)*9.
			score-=maxf(0.,absf(prior_grade-next_grade)-.25)*8.
			prior_grade=next_grade
			previous=forward
		if score > best:
			start = Vector2(x, z)
			best = score
	return start
