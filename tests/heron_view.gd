extends SceneTree
# Run at 30 rendered frames per second and four real 120 Hz ticks per draw.
# Pass --fixed-fps 30, optionally with --write-movie for motion inspection.
const Drive = preload("res://src/RideProbe.cs")
const Spec = preload("res://tests/RideFixtures.cs")
var g
var out := OS.get_environment("SLIPCREST_CAPTURE")
var failures:=0

func _initialize():
	root.unfocusable=true
	run.call_deferred()

func capture(label: String):
	if out.is_empty(): return
	if root.get_texture().get_image().save_png(out.path_join(label+".png"))!=OK:
		failures+=1

func expect(value: bool, label: String):
	if not value:
		printerr("FAIL ",label)
		failures+=1

func replay_flags(flags):
	var replay=g.replay
	var live:Vector4=flags.Wind
	var before:=g.rigs[0].global_transform as Transform3D
	expect(replay.history.Count>=330,"rolling history recorded")
	g.pause_ride()
	g.cursor=g.rows().find("Replay / Photo")
	expect(g.cursor>=0,"pause offers replay")
	if g.cursor<0: return
	g.press(-2,"ok")
	replay.playing=false
	replay.cursor=replay.history.First+3.
	replay.update(g,0.)
	var sample:Vector4=flags.Wind
	var air:Vector4=g.sand.airflow(replay.cursor)
	expect(sample!=live and sample==Vector4(air.x,air.y,air.z,1.),"cloth follows recorded wind")
	replay.update(g,.12)
	expect(flags.Wind==sample,"paused cloth")
	replay.cursor+=1.
	replay.update(g,0.)
	expect(flags.Wind!=sample,"flutter advances with replay")
	replay.cursor-=1.
	replay.update(g,0.)
	expect(flags.Wind==sample,"reverse seek restores flutter")
	g.shake=false
	replay.update(g,0.)
	expect(is_equal_approx(flags.Wind.w,.28),"reduced motion")
	g.shake=true
	replay.close(g)
	expect(flags.Wind==live and g.rigs[0].global_transform==before,"restore exact live rig and cloth")

func run():
	if DisplayServer.get_name()=="headless":
		quit(1)
		return
	var args:=OS.get_cmdline_user_args()
	var split:bool="--split" in args or "--horizontal" in args
	var bank:bool="--bank" in args
	var spec:=Spec.new()
	g=preload("res://src/main.tscn").instantiate()
	g.demo=true
	g.store_path="res://build/heron-capture-%d.cfg"%OS.get_process_id()
	g.event_profile=g.store_path
	g.shake=true
	root.add_child(g)
	g.set_process(false)
	g.menu_pad=-2
	g.selection[0]=2
	g.selection[1]=4
	g.prefs.scale=.85
	g.showcase()
	g.resize()
	if "--menu" in args:
		g.press(-2,"ok")
		g.cursor=g.rows().find("Heron Fork")
		g.activity=spec.RideEventsHeron
		g.ui.queue_redraw()
		for i in 18: await process_frame
		capture("solo_menu")
		g.press(-2,"back")
		g.cursor=g.rows().find("Multiplayer")
		g.press(-2,"ok")
		g.cursor=g.rows().find("Split screen")
		g.press(-2,"ok")
		g.cursor=g.rows().find("Heron Fork")
		g.activity=spec.RideEventsHeron
		g.ui.queue_redraw()
		for i in 18: await process_frame
		capture("pair_menu")
		g.press(-2,"back")
	g.layout=2 if "--horizontal" in args else 1 if split else 0
	g.activity=spec.RideEventsHeron
	g.launch()
	var flags=g.event.ForkFlags
	expect(is_instance_valid(flags) and flags.Posts==14 and flags.mesh.get_surface_count()==1,
		"fourteen course flags on one surface")
	var frames:=0
	var targets:=[-102,-74,-45,-25,0,28,59,103,121]
	var finished:=0
	var active:int=g.active
	for frame in 700:
		for i in 4:
			var controls:=[Drive.control(g.riders[0],bank,.9)]
			if active==2:
				controls.append(Drive.control(g.riders[1],not bank,.9))
			g.advance(1./120.,controls)
		g.update_scene(1./30.)
		g.ui.queue_redraw()
		await process_frame
		frames+=1
		if targets and frame>4 and g.riders[0].p.z-spec.WashCenter.y>=targets[0]:
			capture("gate_%s"%targets.pop_front())
		if g.event.ended:
			finished+=1
			if finished==15:
				capture("result")
				break
	for i in active:
		var run=g.event.run[i]
		print("Heron view ", i," ",run.Fork.Label," ",run.next," gates  ",run.finished," s  ",g.riders[i].p)
		if run.finished<=0. or run.next!=4 or run.invalid: failures+=1
	if not g.event.ended: failures+=1
	if "--inspect" in args and is_instance_valid(flags):
		expect(flags.material_override.get_shader_parameter("advection")==flags.Wind,"live shader wind")
		replay_flags(flags)
	g.garage()
	expect(not is_instance_valid(flags) and not g.event.ForkFlags,"course released on exit")
	g.free()
	await create_timer(.35).timeout
	print("Heron view: ",frames," frames, ",failures," failures")
	quit(1 if failures else 0)
