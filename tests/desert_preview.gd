extends SceneTree
# Render with --fixed-fps 30. Demo mode leaves the player's save alone.
const Game = preload("res://src/main.tscn")
var g
var ticks := 0
var split := false
var closest := INF
var checks := 0
var failures := 0


func _initialize():
	root.unfocusable = true
	start.call_deferred()


func expect(ok: bool, detail: String):
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ",detail)


func start():
	g = Game.instantiate()
	g.demo = true
	root.add_child(g)
	g.selection = [4,0]
	split = "--split" in OS.get_cmdline_user_args()
	g.layout = 1 if split else 0
	if "--sunset" in OS.get_cmdline_user_args():
		g.weather = 1
	g.launch()
	expect(g.life.meshes["oryx"].visible_instance_count>=3,"herd at launch")
	expect(g.life.meshes["perch"].visible_instance_count>=7,"flock at launch")
	process_frame.connect(run)


func run():
	var gas := .73 if ticks>=41 and ticks<177 else 0.
	var steer := .44 if ticks>=62 and ticks<92 else 0.
	for _step in 4:
		g.advance(1./120.,[[gas,0.,steer,0.,0.,false],[gas*.9,0.,-steer,0.,0.,false]])
	ticks += 1
	if ticks == 104:
		expect(g.life.groups[Vector2i(0,-1000000)].alarm>=0.,"rider triggered flight")
	if not split:
		var arch = g.landscape.active[Vector2i(0,-1000000)]
		var pos: Vector3 = g.riders[0].p
		closest = minf(closest,Vector2(pos.x,pos.z).distance_to(arch.center))
	if ticks == 304:
		process_frame.disconnect(run)
		review.call_deferred()


func review():
	if not split:
		expect(closest<6. and g.riders[0].p.z>g.landscape.active[Vector2i(0,-1000000)].center.y+10.,"drive through the arch")
	var key := "bird" # The soaring pair is always in this batch.
	var mesh: MultiMesh = g.life.meshes[key]
	var final: Transform3D = mesh.get_instance_transform(0)
	g.pause_ride()
	g.cursor = g.rows().find("Replay / Photo")
	g.press(-2,"ok")
	g.replay.playing = false
	g.replay.cursor = .4
	g.replay.update(g,0.)
	var early := mesh.get_instance_transform(0)
	g.replay.cursor = 4.
	g.replay.update(g,0.)
	expect(not mesh.get_instance_transform(0).is_equal_approx(early),"flock moves on rewind")
	g.replay.cursor = .4
	g.replay.update(g,0.)
	expect(mesh.get_instance_transform(0).is_equal_approx(early),"flock replays exactly")
	g.press(-2,"back")
	expect(mesh.get_instance_transform(0).is_equal_approx(final),"live pose restored")
	g.garage()
	expect(not g.life.groups and not mesh.visible_instance_count,"clear on exit")
	var deadline := Time.get_ticks_msec()+435
	while Time.get_ticks_msec()<deadline:
		await process_frame
	print("Desert preview: %d checks, %d failures"%[checks,failures])
	quit(1 if failures else 0)
