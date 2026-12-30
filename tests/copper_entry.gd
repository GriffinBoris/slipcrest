extends SceneTree

static var spec = preload("res://tests/RideFixtures.cs").new()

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
	expect(garage.mode==spec.RideGameModeGarage and garage.rows()[0]=="Single Player","single player default")
	var site_before=garage.site
	await draw("garage")
	pad(JOY_BUTTON_DPAD_DOWN)
	pad(JOY_BUTTON_A)
	expect(garage.home.page=="Multiplayer","multiplayer menu")
	await draw("multi")
	pad(JOY_BUTTON_DPAD_DOWN)
	pad(JOY_BUTTON_DPAD_DOWN)
	pad(JOY_BUTTON_A)
	expect(garage.home.page=="Split screen","local co-op")
	await draw("split")
	pad(JOY_BUTTON_DPAD_UP)
	expect(garage.rows()[garage.cursor]=="Drop zone","one press to choose a drop")
	pad(JOY_BUTTON_DPAD_UP)
	pad(JOY_BUTTON_DPAD_RIGHT)
	pad(JOY_BUTTON_A)
	expect(garage.mode==spec.RideGameModeShop,"split workshop")
	pad(JOY_BUTTON_B)
	pad(JOY_BUTTON_B)
	pad(JOY_BUTTON_B)
	pad(JOY_BUTTON_DPAD_DOWN)
	pad(JOY_BUTTON_A)
	expect(garage.mode==spec.RideGameModeShop,"main workshop")
	await draw("workshop")
	pad(JOY_BUTTON_B)
	pad(JOY_BUTTON_DPAD_UP)
	pad(JOY_BUTTON_DPAD_UP)
	pad(JOY_BUTTON_A)
	expect(garage.home.page=="Single Player" and garage.layout==0,"solo resets split")
	await draw("solo")
	pad(JOY_BUTTON_DPAD_UP)
	expect(garage.rows()[garage.cursor]=="Drop zone","one press to choose a drop")
	pad(JOY_BUTTON_DPAD_UP)
	pad(JOY_BUTTON_DPAD_RIGHT)
	pad(JOY_BUTTON_A)
	expect(garage.mode==spec.RideGameModeShop,"single player workshop")
	pad(JOY_BUTTON_B)
	for i in 4:
		pad(JOY_BUTTON_DPAD_DOWN)
	expect(garage.rows()[garage.cursor]=="Delivery route","select delivery")
	pad(JOY_BUTTON_A)
	await scene_changed
	var ride=current_scene
	ride.pause_on_focus_loss=false
	expect(ride.driving and ride.pad==0,"controller handed to delivery")
	expect(ride.play.storage=="user://copper-garage.json","separate workshop loaded")
	ride.play.storage="res://build/entry-test.json"
	await draw("ride")
	pad(JOY_BUTTON_START)
	pad(JOY_BUTTON_DPAD_UP)
	expect(ride.play.screen==1 and ride.play.row==ride.menu_rows().size()-1,"return item reachable")
	await draw("menu")
	pad(JOY_BUTTON_A)
	await scene_changed
	await draw("return")
	expect(current_scene.mode==spec.RideGameModeGarage and not current_scene.demo,"regular garage restored")
	var saved:=ConfigFile.new()
	expect(saved.load("res://build/entry-test.cfg")==OK and saved.get_value("game","site")==site_before and not saved.has_section_key("game","seed"),"free ride start retained")
	expect(not has_meta("copper_input") and not has_meta("copper_start"),"launch handoff consumed")
	# Every alternative start must enter its own activity on the same pad.
	for name in ["Red Basin MX", "Parks & games", "Online events"]:
		garage=current_scene
		garage.store_path="res://build/entry-test.cfg"
		var online: bool = name=="Online events"
		if online:
			pad(JOY_BUTTON_DPAD_DOWN)
		pad(JOY_BUTTON_A)
		var pos: int = garage.home.items(garage).find(name)
		expect(pos>=0,"destination visible " + name)
		if pos<0:break
		for i in (pos if online else pos/2):
			pad(JOY_BUTTON_DPAD_DOWN)
		if not online and pos%2:
			pad(JOY_BUTTON_DPAD_RIGHT)
		expect(garage.rows()[garage.cursor]==name,"focus " + name)
		pad(JOY_BUTTON_A)
		await scene_changed
		ride=current_scene
		ride.play.storage="res://build/entry-test.json"
		ride.pause_on_focus_loss=false
		await draw("destination-"+str(pos))
		if name=="Red Basin MX":
			expect(ride.play.activity==spec.FieldGamesMx and not ride.paused,"direct MX start")
		else:
			expect(ride.paused and ride.play.screen==(4 if online else 2),"direct menu " + name)
		ride.return_to_garage()
		await scene_changed
	print("Copper entry: ",checks," checks, ",failures," failures")
	current_scene.shutdown(int(failures>0))
