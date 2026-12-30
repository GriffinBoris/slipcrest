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
	expect(steps.ScriptLifetime(), "managed scripts outlive transient instances")
	expect(steps.PreparedPages(), "prepare soil buffers once without touching the world")
	var work = steps.PreviewWork()
	expect(work[0] > 0 and work[0] <= 120 and work[2] <= 120, "initial and distant previews bound growth per draw")
	expect(work[1] == 200, "both neighbouring squares finish while the cursor rests")
	expect(work[3] == 1 and work[5] == 0, "reuse the selected square and release old neighbours")
	expect(work[4] > 120, "the loading screen finishes a partial preview at ride entry")
	print("Loading: %d checks, %d failures" % [checks, failures])
	quit(int(failures > 0))
