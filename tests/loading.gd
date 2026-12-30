extends SceneTree

var checks := 0
var failures := 0


func expect(ok: bool, label: String):
	checks += 1
	if not ok:
		printerr("FAIL ", label)
		failures += 1


func _initialize():
	var steps = preload("res://tests/LoadingFixture.cs").new()
	expect(steps.Advance() and steps.Progress == 1., "no work skips the screen")
	steps.Begin()
	expect(steps.Step == "prepare" and steps.Progress == 0., "queued, no work yet")
	expect(not steps.Advance() and steps.Trace == "a" and steps.Progress == .25, "one step per frame")
	for i in 3:
		expect(not steps.Advance() and steps.Step == "draw" and steps.Progress == .5, "wait without double counting completed draws")
	steps.ReadyToDraw = true
	expect(not steps.Advance() and steps.Step == "finish" and steps.Progress == .875, "weights")
	expect(steps.Advance() and steps.Progress == 1., "last action completes the queue")
	expect(steps.Advance() and steps.Trace == "ab", "completion is idempotent")
	print("Loading: %d checks, %d failures" % [checks, failures])
	quit(int(failures > 0))
