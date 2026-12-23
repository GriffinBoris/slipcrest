extends SceneTree

static var spec = preload("res://tests/RideFixtures.cs").new()
var demo
var count := 0
var bad := 0
func _initialize():
	root.unfocusable = true
	run.call_deferred()

func expect(test: bool, note: String):
	count+=1
	if not test:
		bad+=1
		printerr("FAIL ",note)

func key(code,down:=true):
	var e:=InputEventKey.new()
	e.keycode=code
	e.physical_keycode=code
	e.pressed=down
	Input.parse_input_event(e)
	Input.flush_buffered_events()

func button(code):
	var e:=InputEventJoypadButton.new()
	e.button_index=code
	e.device=0
	e.pressed=true
	demo._input(e)

func grab(name: String):
	for f in 5:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://build/"+name+".png")

func run():
	demo=load("res://src/dune_light.tscn").instantiate()
	root.add_child(demo)
	await grab("banner")
	expect(demo.g.demo and not demo.driving,"offline intro")
	expect(demo.g.cameras[0].attributes == null,"wide depot establishing shot")
	demo.film.shot(Vector3(21.,22.,38.),Vector3(24.,20.6,42.),33.,true)
	expect(demo.g.cameras[0].attributes != null,"working pump close-up focus")
	key(KEY_H)
	expect(not demo.hud.visible,"clean view")
	key(KEY_H)
	key(KEY_L)
	expect(demo.late and demo.g.desert.climate==1,"sunset")
	key(KEY_SPACE)
	var stamp=demo.film.ticks
	await grab("paused")
	expect(demo.paused and demo.film.ticks==stamp,"frozen")
	key(KEY_SPACE)
	key(KEY_ENTER)
	expect(demo.driving and demo.pad==-2,"enter from keyboard")
	expect(demo.g.cameras[0].attributes==null,"restore lens")
	expect(demo.reduced and is_equal_approx(demo.g.prefs.scale,.85),"balanced on free ride")
	key(KEY_W)
	for f in 105:
		await physics_frame
	key(KEY_W,false)
	expect(demo.g.riders[0].speed()>1.,"ride forward")
	key(KEY_C)
	expect(demo.g.cameras[0].mode==1,"camera")
	key(KEY_R)
	key(KEY_F)
	expect(demo.g.prefs.scale==1.,"manual ultra option")
	key(KEY_C)
	await grab("mounted")
	key(KEY_ESCAPE)
	expect(demo.paused and demo.play.screen==1,"escape opens ride menu")
	key(KEY_UP)
	key(KEY_UP)
	key(KEY_ENTER)
	expect(not demo.driving and demo.film.ticks==0,"film restart")
	button(JOY_BUTTON_A)
	expect(demo.driving and demo.pad==0,"controller entry")
	expect(not demo.reduced,"remember manual graphics choice")
	button(JOY_BUTTON_X)
	expect(demo.g.cameras[0].mode==1,"controller camera")
	button(JOY_BUTTON_Y)
	var preset=demo.reduced
	button(JOY_BUTTON_DPAD_RIGHT)
	expect(demo.reduced==preset,"steering leaves quality alone")
	button(JOY_BUTTON_RIGHT_STICK)
	button(JOY_BUTTON_DPAD_RIGHT)
	expect(demo.paused and demo.reduced!=preset,"change quality when paused")
	button(JOY_BUTTON_RIGHT_STICK)
	button(JOY_BUTTON_LEFT_STICK)
	expect(not demo.late,"controller daylight")
	button(JOY_BUTTON_BACK)
	expect(not demo.hud.visible,"controller clean view")
	button(JOY_BUTTON_START)
	expect(demo.play.screen==1 and demo.paused,"controller map")
	button(JOY_BUTTON_DPAD_UP)
	button(JOY_BUTTON_DPAD_UP)
	button(JOY_BUTTON_A)
	expect(not demo.driving,"controller tour")
	expect(not demo.reduced,"independent film graphics choice")
	demo.film.ticks=spec.DispatchTourLength-1
	await physics_frame
	for i in 10:
		await process_frame
	expect(demo.loops>=1 and demo.late,"loop changes light")
	print("COPPER CONTROLS ",count," checks, ",bad," failures")
	demo.ending=true
	demo.other_motor.stop()
	demo.g.garage()
	await create_timer(.45).timeout
	demo.free()
	await create_timer(.3).timeout
	quit(1 if bad else 0)
