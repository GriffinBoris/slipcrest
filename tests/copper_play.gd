extends SceneTree
var demo
var checks:=0
var failures:=0
func _initialize():
	root.unfocusable=true
	run.call_deferred()
func expect(condition:bool,reason:String):
	checks+=1
	if not condition:
		failures+=1
		printerr("FAIL ",reason)
func hit(key:int):
	var e:=InputEventKey.new()
	e.pressed=true
	e.keycode=key
	e.physical_keycode=key
	demo._input(e)
func pad(button:int):
	var e:=InputEventJoypadButton.new()
	e.pressed=true
	e.device=0
	e.button_index=button
	demo._input(e)
func photo(file:String):
	for i in 5:await process_frame
	RenderingServer.force_draw(false,1./30.)
	root.get_texture().get_image().save_png("res://build/"+file+".png")

func run():
	demo=load('res://src/dune_light.tscn').instantiate()
	demo.pause_on_focus_loss=false # desktop focus changes are outside the scripted ride
	root.add_child(demo)
	await photo("cover")
	var g=demo.g
	var game=demo.play
	var r=demo.route
	expect(not demo.driving and g.demo,"dispatch intro")
	hit(KEY_ENTER)
	await photo("garage")
	expect(demo.driving and demo.reduced,"free ride settings")
	pad(JOY_BUTTON_START)
	await photo("map")
	expect(demo.paused and game.screen==1,"map")
	var stamp=r.clock
	pad(JOY_BUTTON_RIGHT_SHOULDER)
	await photo("activities")
	expect(game.screen==2,"activity list")
	pad(JOY_BUTTON_RIGHT_SHOULDER)
	await photo("tuner")
	expect(game.screen==3,"live tuning")
	pad(JOY_BUTTON_DPAD_LEFT)
	await photo("expedition")
	expect(game.car==6 and g.riders[0].mass>2000.,"expedition")
	hit(KEY_DOWN)
	var power=g.riders[0].watts
	hit(KEY_RIGHT)
	expect(g.riders[0].watts>power,"change pull")
	hit(KEY_DOWN)
	var limit=game.redline(g.riders[0])
	hit(KEY_RIGHT)
	expect(game.redline(g.riders[0])>limit,"change gear ratio")
	hit(KEY_UP)
	hit(KEY_UP)
	for i in 7:
		hit(KEY_RIGHT)
		await process_frame
		expect(game.car==i and g.riders.size()==1 and g.rigs.size()==1 and g.motors.size()==1,"vehicle "+str(i))
	expect(game.builds[6][1]==4 and game.builds[6][2]==4,"settings per vehicle")
	expect(r.clock==stamp,"workshop freezes job and world")
	hit(KEY_RIGHT)
	hit(KEY_ENTER)
	expect(not demo.paused and game.car==0,"back to bike")
	hit(KEY_M)
	hit(KEY_DOWN)
	hit(KEY_DOWN)
	hit(KEY_ENTER)
	await photo("redwind")
	expect(g.riders[0].p.z>10. and not r.clean,"quick travel")
	g.riders[0].spawn(Vector2(16.,40.))
	for i in 168:await physics_frame
	expect(r.stage==1 and r.mill_time>=0.,"pump repaired")
	for i in 756:await physics_frame
	expect(r.water>.95 and demo.works.jet.visible and demo.works.water.visible,"water flows")
	hit(KEY_SPACE)
	var angle=demo.works.servo.rotation.z
	await photo("pause")
	expect(demo.works.servo.rotation.z==angle,"pause rotor")
	hit(KEY_SPACE)
	hit(KEY_P)
	for i in 5:hit(KEY_DOWN)
	hit(KEY_ENTER)
	await photo("tag")
	expect(game.activity==5 and r.tagging and demo.works.ring.visible,"tag flags")
	expect(demo.works.support.global_basis.y.y>.85,"truck upright")
	expect(game.stats.Remaining<60.,"clock started")
	hit(KEY_M)
	pad(JOY_BUTTON_RIGHT_SHOULDER)
	pad(JOY_BUTTON_A)
	await photo("jumps")
	expect(r.sprint and not r.tagging and not demo.works.ring.visible,"six pack")
	for i in [1,2,3,4,6]:
		game.visit(i)
		g.update_scene(.016)
		await process_frame
		expect(g.riders[0].p.is_finite() and g.riders[0].p.y> -12.,"valid park spawn")
	hit(KEY_ESCAPE)
	expect(demo.driving and game.screen==1,"escape opens the ride menu")
	print("COPPER PLAY ",checks," checks, ",failures," failures")
	demo.ending=true
	demo.other_motor.stop()
	g.garage()
	await create_timer(.38).timeout
	demo.free()
	await create_timer(.3).timeout
	quit(1 if failures else 0)
