extends SceneTree

# Exercise the same scene switch in both directions without touching a rider's
# saved workshop. Run in the editor build with a graphical display.
var failures:=0
var checks:=0

func _initialize():
	root.unfocusable=true
	run.call_deferred()

func expect(ok:bool,label:String):
	checks+=1
	if not ok:
		printerr("FAIL ",label)
		failures+=1

func draw(label:String):
	for i in 4:
		await process_frame
		RenderingServer.force_draw(false,1./30.)
	if OS.get_environment("SLIPCREST_ENTRY_STILLS")=="1":
		root.get_texture().get_image().save_png("res://build/entry-"+label+".png")

func pad(button:int):
	var event:=InputEventJoypadButton.new()
	event.button_index=button
	event.device=0
	event.pressed=true
	Input.parse_input_event(event)
	Input.flush_buffered_events()
	event=event.duplicate()
	event.pressed=false
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func run():
	change_scene_to_file("res://src/main.tscn")
	await scene_changed
	var garage=current_scene
	garage.store_path="res://build/entry-test.cfg"
	expect(garage.mode==garage.Mode.GARAGE and garage.rows()[0]=="Ride","original garage default")
	var seed_before=garage.world_seed
	pad(JOY_BUTTON_DPAD_DOWN)
	expect(garage.rows()[garage.cursor]=="Copper Run","one down from Start Ride")
	await draw("garage")
	pad(JOY_BUTTON_A)
	await scene_changed
	var ride=current_scene
	ride.pause_on_focus_loss=false
	expect(ride.driving and ride.pad==0,"controller handed to Copper Run")
	expect(ride.play.storage=="user://copper-garage.json","separate workshop loaded")
	ride.play.storage="res://build/entry-test.json"
	await draw("ride")
	pad(JOY_BUTTON_START)
	pad(JOY_BUTTON_DPAD_UP)
	expect(ride.play.screen==1 and ride.play.row==ride.hud.ROWS.size()-1,"return item reachable")
	await draw("menu")
	pad(JOY_BUTTON_A)
	await scene_changed
	await draw("return")
	expect(current_scene.mode==current_scene.Mode.GARAGE and not current_scene.demo,"regular garage restored")
	var saved:=ConfigFile.new()
	expect(saved.load("res://build/entry-test.cfg")==OK and saved.get_value("game","seed")==seed_before,"free ride seed retained")
	expect(not has_meta("copper_input"),"launch handoff consumed")
	print("Copper entry: ",checks," checks, ",failures," failures")
	current_scene.shutdown(int(failures>0))
