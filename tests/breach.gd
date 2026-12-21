extends SceneTree
# Run with --fixed-fps 30. No user profile or live session is opened.
const Game = preload("res://src/main.tscn")
const DT := 1. / 120.
var g
var ticks := 0
var escape := false
var split := false
var checks := 0
var failures := 0


func _initialize():
	root.unfocusable = true
	escape = "--escape" in OS.get_cmdline_user_args()
	split = "--split" in OS.get_cmdline_user_args()
	start.call_deferred()


func expect(ok: bool, detail: String):
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", detail)


func start():
	g = Game.instantiate()
	g.demo = true
	root.add_child(g)
	g.selection = [4,0]
	g.cursor = g.rows().find("Sandworms")
	g.press(-2,"right")
	g.layout = 1 if split else 0
	g.launch()
	g.hunt.hunters[0].rng.seed = 11
	g.hunt.hunters[0].age = -5.15
	if split:
		g.hunt.hunters[1].rng.seed = 22
		g.hunt.hunters[1].age = -6.
	process_frame.connect(run)


func run():
	var age: float = g.hunt.hunters[0].age
	var gas := 1. if escape and age > -.85 and age < 3. else 0.
	for _step in 4:
		g.advance(DT,[[gas,0.,.66*gas,0.,0.,false],[0.,0.,0.,0.,0.,false]])
	ticks += 1
	if ticks == 309:
		process_frame.disconnect(run)
		review.call_deferred()


func review():
	expect(g.riders[0].crash_count == (0 if escape else 1),"dodge or a single hit")
	expect(g.motors[0].skips() == 0,"no audio gaps")
	g.pause_ride()
	var before = g.hunt.snapshot()
	g.cursor = g.rows().find("Replay / Photo")
	g.press(-2,"ok")
	g.replay.playing = false
	g.replay.cursor = 6.15
	g.replay.update(g,0.)
	var mesh = g.hunt.visuals[0]
	var original = mesh.head.transform
	expect(mesh.head.visible and mesh.plates.visible_instance_count > 4,"head and shell on rewind")
	g.replay.cursor = .5
	g.replay.update(g,0.)
	expect(not mesh.head.visible,"rewind underground")
	g.replay.cursor = 6.15
	g.replay.update(g,0.)
	expect(mesh.head.transform.is_equal_approx(original),"repeatable attack pose")
	g.press(-2,"back")
	expect(g.hunt.snapshot() == before,"unchanged hunter after replay")
	g.cursor = g.rows().find("Sandworms")
	g.press(-2,"ok")
	expect(not g.hunt.hunters and not g.hunt.visuals and not g.hunt.voices,"live removal")
	g.garage()
	var deadline := Time.get_ticks_msec() + 420
	while Time.get_ticks_msec() < deadline:
		await process_frame
	print("Breach: %d checks, %d failures" % [checks,failures])
	quit(1 if failures else 0)
