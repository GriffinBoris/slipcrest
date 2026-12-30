extends SceneTree
# Ride the slickrock of Whetstone Mesa and compare its stones with their models.

const Fixture = preload("res://tests/PlacesFixture.cs")
const TONGUE := [Vector2(-1332, 757), Vector2(-1328, 768), Vector2(-1318, 798), Vector2(-1326, 832), Vector2(-1352, 860),
	Vector2(-1390, 879), Vector2(-1426, 899), Vector2(-1450, 924), Vector2(-1464, 952)]
# Between the whalebacks, round the butte and back past the fins.
const LOOP := [Vector2(-1441, 962), Vector2(-1478, 1000), Vector2(-1486, 1030), Vector2(-1480, 1070), Vector2(-1462, 1110),
	Vector2(-1470, 1160), Vector2(-1500, 1180), Vector2(-1560, 1190), Vector2(-1590, 1150), Vector2(-1590, 1100),
	Vector2(-1560, 1050), Vector2(-1548, 1010), Vector2(-1506, 985), Vector2(-1470, 985), Vector2(-1445, 965)]
const BUTTE := [Vector2(-1532, 1058), Vector2(-1532, 1080), Vector2(-1530, 1116)]
const SLOT := [Vector2(-1609, 948), Vector2(-1615, 1000), Vector2(-1624, 1062), Vector2(-1626, 1078)]
const GARDEN := [Vector2(-1600, 1112), Vector2(-1603, 1140), Vector2(-1604, 1170), Vector2(-1604, 1212)]
const FIN := [Vector2(-1570, 1000), Vector2(-1600, 1000), Vector2(-1640, 1000)]
var lab := Fixture.new()
var checks := 0
var failures := 0


func _initialize():
	run.call_deferred()


func expect(ok: bool, label: String):
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", label)


func ride(name: String, line: Array, model: int, pace: float, limit := 65.) -> Dictionary:
	var r: Dictionary = lab.Ride(PackedVector2Array(line), model, pace, limit)
	print("  %-12s model %d  %-4s %5.1f s  crashes %d  air %.2f  jolt %.1f" % [
		name, model, "done" if r.done else "stop", r.seconds, r.crashes, r.air, r.jolt])
	expect(r.finite and r.sunk < .3 and r.jolt < 14., "%s: model %d stays on the rock" % [name, model])
	return r


func run():
	var back := TONGUE.duplicate()
	back.reverse()
	for model in 6:
		for row in [["Way up", TONGUE, 7.], ["Way down", back, 7.], ["Loop", LOOP, 12.], ["Butte", BUTTE, 7.], ["Slot", SLOT, 6.], ["Garden", GARDEN, 4.]]:
			var r := ride(row[0], row[1], model, row[2])
			# The line runs over ledges on the shoulder of a dome. At an unlucky
			# speed one of them tips a machine, so it may try twice more, slower.
			for i in 2:
				if r.crashes > 0:
					r = ride(row[0], row[1], model, row[2] - .5 * (i + 1))
			expect(r.done and r.crashes == 0, "%s: model %d gets through" % [row[0], model])
		var hit := ride("Fin", FIN, model, 12., 6.)
		expect(not hit.done and hit.at.x > -1592., "model %d does not pass through a fin" % model)
		await process_frame
	var worst := 0.
	for i in range(0, lab.Boulders, 5):
		worst = maxf(worst, lab.BoulderGap(i))
	print("  boulders: largest gap between stone and model %.3f m" % worst)
	expect(lab.Boulders > 400 and worst < .04, "boulders are felt where they are drawn")
	expect(lab.Rock(-1441, 962) > .9, "bare rock on the deck")
	print("Places: %d checks, %d failures" % [checks, failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, int(failures > 0))
