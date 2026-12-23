extends SceneTree

static var CopperRunApi = load("res://src/delivery/CopperRun.cs")

# Fixed input, per-frame time and weather. Run with --disable-render-loop
# so each sample includes one real GPU draw, even in a hidden desktop window.
const DT := 1./120.
const FRAMES := 120
var demo
var g

func _initialize():
	root.unfocusable=true
	run.call_deferred()

func draw():
	for tick in 4:
		g.advance(DT,[[.57,0.,0.,0.,0.,false]])
		CopperRunApi.tick(demo.route, g, DT)
	g.update_scene(4.*DT)
	demo.works.render_live(g,4.*DT)
	RenderingServer.force_draw(false,4.*DT)

func section(site:String, position:Vector2):
	demo.film.spawn(position,0.)
	for i in 24:
		await process_frame
		draw()
	RenderingServer.force_sync()
	var mark:=Time.get_ticks_usec()
	for i in FRAMES:
		await process_frame
		draw()
	RenderingServer.force_sync()
	var ms:=(Time.get_ticks_usec()-mark)/1000.
	print("GROUND COST ",site," ",root.size," @ ",g.prefs.scale,"   ",FRAMES," frames  ",
		snappedf(ms/FRAMES,.01)," ms   ",snappedf(FRAMES*1000./ms,.1)," fps   position ",g.riders[0].p)

func run():
	demo=load("res://src/dune_light.tscn").instantiate()
	root.add_child(demo)
	demo.set_physics_process(false)
	demo.set_process(false)
	demo.start(true)
	demo.driving=false
	demo.hud.visible=false
	demo.reduced=not "--ultra" in OS.get_cmdline_user_args()
	demo.quality()
	g=demo.g
	await section("yard",Vector2(-214,-265))
	await section("clay",Vector2(191,-186))
	await section("dunes",Vector2(0,-35))
	demo.ending=true
	demo.other_motor.stop()
	g.garage()
	await create_timer(.32).timeout
	demo.free()
	await create_timer(.33).timeout
	print("GROUND COST PASS")
	quit()
