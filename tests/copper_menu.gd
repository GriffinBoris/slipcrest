extends "res://tests/copper_play.gd"
static var spec = preload("res://tests/RideFixtures.cs").new()

# Graphical loop through both local and network menus on the real scene.
const PATH="res://build/aeolian/menu-profile.json"
func run():
	demo=load("res://src/dune_light.tscn").instantiate()
	demo.pause_on_focus_loss=false
	root.add_child(demo)
	var g=demo.g
	var play=demo.play
	g.room_endpoint="ws://127.0.0.1:18765/game-relay/v1"
	play.storage=PATH
	var online=demo.online
	await photo("aeolian/intro")
	pad(JOY_BUTTON_A)
	pad(JOY_BUTTON_START)
	pad(JOY_BUTTON_LEFT_SHOULDER)
	expect(play.screen==4,"shoulder to Online")
	pad(JOY_BUTTON_DPAD_DOWN)
	pad(JOY_BUTTON_A)
	pad(JOY_BUTTON_DPAD_UP)
	pad(JOY_BUTTON_DPAD_RIGHT)
	pad(JOY_BUTTON_DPAD_DOWN)
	hit(KEY_2)
	hit(KEY_3)
	expect(online.entering and online.digits=="1230","controller and keyboard code edit")
	await photo("aeolian/code")
	pad(JOY_BUTTON_B)
	hit(KEY_P)
	pad(JOY_BUTTON_DPAD_UP)
	pad(JOY_BUTTON_A)
	await photo("aeolian/start")
	expect(play.activity==spec.FieldGamesMx,"park from menu")
	demo.pause(true)
	demo.hud.visible=false
	var cam:Camera3D=g.cameras[0]
	cam.global_position=Vector3(248,152,-303)
	cam.look_at(Vector3(145,15,-132))
	cam.fov=56.
	await photo("aeolian/track")
	cam.global_position=Vector3(183,18.4,-192)
	cam.look_at(Vector3(191,18.35,-165))
	cam.fov=53.
	await photo("aeolian/line")
	cam.initialized=false
	demo.pause(false)
	hit(KEY_T)
	hit(KEY_DOWN)
	hit(KEY_RIGHT)
	await photo("aeolian/shop")
	expect(play.dirty and play.circuit.passed==0,"restart after workshop")
	hit(KEY_O)
	expect(not play.dirty and FileAccess.file_exists(PATH),"save on menu exit")
	hit(KEY_ENTER)
	var end:=Time.get_ticks_msec()+12000
	while not online.live and Time.get_ticks_msec()<end:
		await process_frame
	expect(online.live and play.screen==4 and demo.paused,"live with controller")
	if online.live:
		var pid:=OS.create_process(OS.get_executable_path(),PackedStringArray(["--headless","--max-fps","120","--path",ProjectSettings.globalize_path("res://"),"-s","tests/copper_guest.gd","--",g.session.room.invite]))
		expect(pid>0,"separate guest started")
		end=Time.get_ticks_msec()+12000
		while Time.get_ticks_msec()<end:
			if g.session.peers and g.session.peers.values()[0].rig:break
			await process_frame
		expect(not g.session.peers.is_empty() and g.session.peers.values()[0].expedition and g.session.peers.values()[0].rig!=null,"remote Expedition rendered")
		await photo("aeolian/room")
		hit(KEY_ESCAPE)
		hit(KEY_ESCAPE)
		expect(play.screen==1 and demo.menu_rows()[1]=="Map" and demo.menu_rows()[-1]=="Leave ride","Escape uses common online ride menu")
		await photo("aeolian/live-pause")
		pad(JOY_BUTTON_DPAD_DOWN)
		pad(JOY_BUTTON_A)
		pad(JOY_BUTTON_DPAD_DOWN)
		pad(JOY_BUTTON_X)
		expect(online.live and play.screen==5 and demo.waypoint==0,"district map cannot move an online competitor")
		await photo("aeolian/live-map")
		pad(JOY_BUTTON_B)
		expect(play.screen==1 and play.row==1,"map returns to ride menu")
		hit(KEY_O)
		var stamp=demo.route.clock
		pad(JOY_BUTTON_DPAD_RIGHT)
		expect(online.event==1,"select MX")
		pad(JOY_BUTTON_A)
		end=Time.get_ticks_msec()+7000
		while Time.get_ticks_msec()<end and g.session.rally.roster.size()<2:await process_frame
		expect(g.session.rally.roster.size()==2,"two real processes share a grid")
		await photo("aeolian/ready")
		expect(online.locked() and g.session.rally.playing,"challenge grid")
		var pos=g.riders[0].p
		hit(KEY_R)
		expect(pos.distance_to(g.riders[0].p)<.02,"reset guard while on grid")
		hit(KEY_T)
		var old=play.car
		hit(KEY_RIGHT)
		expect(play.car==old and play.screen==4,"tuning blocked during race")
		expect(demo.route.clock>stamp,"world advances behind panels")
		pad(JOY_BUTTON_DPAD_DOWN)
		pad(JOY_BUTTON_DPAD_DOWN)
		pad(JOY_BUTTON_A)
		expect(online.live and not online.locked() and g.session.rally.owner==0,"end challenge without disbanding")
		end=Time.get_ticks_msec()+6500
		while Time.get_ticks_msec()<end and OS.is_process_running(pid):await process_frame
		expect(not OS.is_process_running(pid) and OS.get_process_exit_code(pid)==0,"guest observed close and exited")
		expect(g.session.peers.is_empty(),"departing guest rig removed")
		pad(JOY_BUTTON_DPAD_UP)
		pad(JOY_BUTTON_A)
		await photo("aeolian/solo")
		expect(not online.active and not g.session.playing and g.riders.size()==1,"clean leave")
		hit(KEY_O)
		await photo("aeolian/resume")
		expect(not demo.paused and g.riders[0].p.is_finite(),"resume solo")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))
	print("COPPER MENU ",checks," checks, ",failures," failures")
	demo.ending=true
	if online.active:online.stop()
	demo.other_motor.stop()
	g.garage()
	await create_timer(.35).timeout
	demo.free()
	await create_timer(.23).timeout
	quit(int(failures>0))
