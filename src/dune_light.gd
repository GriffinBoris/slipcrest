extends Node
# Copper Run uses the same vehicle physics as free ride. It owns a
# separate workshop profile and returns to the garage on the same process.
const Game = preload("res://src/main.tscn")
const Sequence = preload("res://src/dispatch_tour.gd")
const Job=preload("res://src/copper_run.gd")
const Play=preload("res://src/field_games.gd")
var online:=preload("res://src/copper_room.gd").new()
var route:Job
var play:Play
var works
var other_motor
var axis_deadline:=0
var menu_hold:=false
var g
var film
var driving := false
var paused := false
var pause_on_focus_loss := true
var late := false
var pad := -2
var reduced := false
var film_reduced := false
var ride_reduced := true
var hud
var ending := false
var hold := 4
var loops := 0

func _ready():
	get_tree().auto_accept_quit = false
	g = Game.instantiate()
	g.demo = true
	add_child(g)
	if DisplayServer.get_name()=="headless" or "--verify" in OS.get_cmdline_user_args():
		if "--verify" not in OS.get_cmdline_user_args():
			preload("res://src/probe.gd").verify.call_deferred(g)
		return
	# Retain native 1080p when it fits. Never hide the bottom controls
	# underneath the desktop dock on smaller displays.
	var win:=get_window()
	if win.mode==Window.MODE_WINDOWED and not win.unfocusable:
		var area:=DisplayServer.screen_get_usable_rect(win.current_screen)
		var fit:=mini((area.size.x-24)/16,(area.size.y-64)/9)
		if fit>0 and (win.size.y>area.size.y-48 or win.size.x>area.size.x):
			win.size=Vector2i(16,9)*fit
			win.position=area.position+(area.size-win.size)/2
	g.compact=false
	route=Job.new()
	route.bind(g)
	works=preload('res://src/works.gd').new()
	g.desert.add_child(works)
	works.start(g,route)
	other_motor=preload("res://src/sound.gd").new()
	add_child(other_motor)
	play=Play.new()
	play.init(g,route,works)
	online.setup(g,play,route,works)
	if get_tree().current_scene==self and not "--test-ride" in OS.get_cmdline_user_args():
		play.restore("user://copper-garage.json")
		g.controls.binds.read(g.controls.Keys.FILE)
		# Use the garage controls and audio mix without importing world,
		# event or workshop state from the other game mode.
		var settings:=ConfigFile.new()
		if settings.load(g.store_path)==OK:
			g.prefs.read(settings)
			ride_reduced = g.prefs.values[4] != 0
			g.audio_on=settings.get_value("game","audio",true)
			g.air_assist=settings.get_value("game","air_assist",true)
			g.vibration=clampi(int(settings.get_value("game","vibration",2)),0,3)
	hud=preload("res://src/dune_overlay.gd").new()
	hud.showcase=self
	add_child(hud)
	late="--sunset" in OS.get_cmdline_user_args()
	var devices:=Input.get_connected_joypads()
	if devices:
		pad=devices[0]
	# A device change in this single-rider preview must never put the
	# hidden multiplayer menu into its own paused state.
	if Input.joy_connection_changed.is_connected(g.device_changed):
		Input.joy_connection_changed.disconnect(g.device_changed)
	Input.joy_connection_changed.connect(connection)
	var from_garage:=get_tree().has_meta("copper_input") and get_tree().current_scene==self
	if from_garage:
		pad=int(get_tree().get_meta("copper_input"))
		get_tree().remove_meta("copper_input")
		if pad<0:pad=-2
	start(from_garage)
	if from_garage and get_tree().has_meta("copper_start"):
		var destination: String = get_tree().get_meta("copper_start")
		get_tree().remove_meta("copper_start")
		match destination:
			"Red Basin MX":
				play.visit(Play.MX)
				g.update_scene(0.)
				works.render_live(g,0.)
			"Parks & games":
				panel(2)
			"Online events":
				panel(4)
	if "--test-ride" in OS.get_cmdline_user_args():
		test_ride.call_deferred()

func test_ride():
	pause_on_focus_loss=false
	var initial_light:=late
	var frames:=0
	var mark:=Time.get_ticks_msec()
	while loops==0 and Time.get_ticks_msec()-mark<55000:
		await get_tree().process_frame
		frames+=1
	var span:=(Time.get_ticks_msec()-mark)*.001
	print("COPPER RUN film ",get_window().size," frames ",frames," in ",span,"s")
	var ok: bool=loops>0 and late!=initial_light
	var event:=InputEventKey.new()
	event.pressed=true
	event.keycode=KEY_ENTER
	_input(event)
	event=InputEventKey.new()
	event.physical_keycode=KEY_W
	event.keycode=KEY_W
	event.pressed=true
	Input.parse_input_event(event)
	for i in 10:
		await get_tree().process_frame
	frames=0
	mark=Time.get_ticks_msec()
	while Time.get_ticks_msec()-mark<6000:
		await get_tree().process_frame
		frames+=1
	span=(Time.get_ticks_msec()-mark)*.001
	print("COPPER RUN manual ",get_window().size," scale ",g.prefs.scale," ",frames," frames in ",span,"s")
	event.pressed=false
	Input.parse_input_event(event)
	ok=ok and driving and g.riders[0].total>1.
	print("COPPER RUN ", "PASS" if ok else "FAIL", " ride ",g.riders[0].total)
	close(0 if ok else 1)

func start(manual: bool):
	driving=manual
	reduced=ride_reduced if manual else film_reduced
	film=Sequence.new()
	g.cameras[0].portrait(0.)
	g.cameras[0].mode=0
	play.screen=0
	if other_motor:other_motor.set_frozen(not driving)
	play.activity=-1
	works.ring.visible=false
	film.setup(g,route,works)
	if driving:
		play.install()
	g.controls.slots[0]=pad
	g.cameras[0].initialized=false
	apply_light()
	quality()
	hold=4
	hud.visible=true
	hud.hints=5.
	if not driving:
		film.present(0.)
	else:
		g.update_scene(0.)
		works.render_live(g,0.)

func quality():
	g.prefs.scale=g.prefs.BALANCED if reduced else 1.
	g.prefs.apply_scale(g)
	# The baked horizon already shades distant crests. Spend the live
	# shadow passes on the bike and immediate surroundings.
	var sun: DirectionalLight3D=g.desert.key
	if reduced:
		sun.directional_shadow_mode=DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
		sun.directional_shadow_split_1=.195
		sun.directional_shadow_max_distance=51.
	else:
		sun.directional_shadow_mode=DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
		sun.directional_shadow_split_1=.066
		sun.directional_shadow_max_distance=94.

func apply_light():
	g.weather=1 if late else 0
	g.desert.conditions(g.weather,0.,g.riders)
	g.rigs[0].headlights(late)

func connection(id: int, connected: bool):
	if connected and pad<0:
		pad=id
	elif not connected and id==pad:
		pad=-2
		if driving:
			pause(true)
	g.controls.slots[0]=pad

func pause(on: bool):
	paused=on
	if other_motor:other_motor.set_frozen(on or not driving)
	if paused:
		hud.visible=true
	for engine in g.motors:
		engine.set_frozen(on)
	if g.life:
		g.life.wings.stream_paused=on

func _notification(what):
	if not hud or ending:
		return
	if what in [NOTIFICATION_WM_CLOSE_REQUEST,NOTIFICATION_WM_GO_BACK_REQUEST]:
		close()
	elif what==NOTIFICATION_APPLICATION_FOCUS_OUT and driving and pause_on_focus_loss:
		pause(true)

func return_to_garage():
	if ending or online.active:return
	if not play.save():
		panel(3)
		return
	ending=true
	g.stop_rumble()
	if other_motor:other_motor.stop()
	for motor in g.motors:motor.stop()
	if g.life:
		g.life.wings.stream_paused=false
		g.life.wings.stop()
	var tree:=get_tree()
	await tree.create_timer(.25).timeout
	if tree.change_scene_to_packed(Game)!=OK:
		ending=false
		start(true)

func close(code:=0):
	if ending:
		return
	ending=true
	play.save()
	if online.active:
		g.session.close(g)
	g.stop_rumble()
	if other_motor:other_motor.stop()
	if g.life:
		g.life.wings.stream_paused=false
		g.life.wings.stop()
	g.shutdown(code)

func _input(e: InputEvent):
	if hud and play.screen>0 and e is InputEventJoypadMotion and e.axis==JOY_AXIS_LEFT_Y:
		if absf(e.axis_value)<.35:
			menu_hold=false
		elif absf(e.axis_value)>.68 and (not menu_hold or Time.get_ticks_msec()>=axis_deadline):
			pad=e.device
			navigate(KEY_DOWN if e.axis_value>0. else KEY_UP,-1)
			axis_deadline=Time.get_ticks_msec()+(132 if menu_hold else 380)
			menu_hold=true
		return
	if not hud or ending or not e.is_pressed() or e.is_echo():
		return
	var key:=0
	var button:=-1
	if e is InputEventKey:
		key=e.keycode
		pad=-2
	elif e is InputEventJoypadButton:
		button=e.button_index
		pad=e.device
	else:
		return
	g.controls.slots[0]=pad
	if key==KEY_F11:
		g.press(pad,"fullscreen")
		return
	if driving and play.screen>0:
		navigate(key,button)
		return
	if driving and not paused and key==KEY_O:
		panel(4)
		return
	if driving and not paused and (key in [KEY_TAB,KEY_M,KEY_T,KEY_P] or button==JOY_BUTTON_START):
		panel(3 if key==KEY_T else (2 if key==KEY_P else 1))
		return
	if key==KEY_ESCAPE or button==JOY_BUTTON_START:
		if paused:
			pause(false)
		elif driving:
			panel(4 if online.active else 1)
		else:
			return_to_garage()
		return
	if key==KEY_SPACE or button==JOY_BUTTON_RIGHT_STICK:
		pause(not paused)
		return
	if key==KEY_H or button==JOY_BUTTON_BACK:
		hud.visible=not hud.visible
		return
	if key==KEY_L or button==JOY_BUTTON_LEFT_STICK:
		if online.active:return
		late=not late
		apply_light()
		hud.hints=3.
		return
	# D-pad left and right double as steering in free ride.
	if key==KEY_F or (button==JOY_BUTTON_DPAD_RIGHT and (not driving or paused)):
		reduced=not reduced
		if driving:
			ride_reduced=reduced
		else:
			film_reduced=reduced
		quality()
		hud.hints=3.
		return
	if key==KEY_ENTER or key==KEY_KP_ENTER or button==JOY_BUTTON_A:
		if paused:
			pause(false)
		elif not driving:
			start(true)
		return
	if driving and not paused:
		if key==KEY_C or button==JOY_BUTTON_X:
			g.press(pad,"cam")
		if key==KEY_R or button==JOY_BUTTON_Y:
			if online.locked():
				var r=g.session.rally
				if r.kind==online.Round.MOTO and r.phase==online.Round.LIVE:
					var gate:int=r.circuit.passed
					var p:=Play.Circuit.gate(gate)
					var axis:=Play.Circuit.tangent(gate)
					g.session.epoch+=1
					g.session.arrival=.6
					g.clear_fall(0)
					g.riders[0].spawn(p,atan2(axis.x,axis.y))
					r.circuit.previous=p
					g.cameras[0].initialized=false
				return
			g.press(pad,"reset")
			if play.activity==Play.MX:
				play.visit(Play.MX)
			play.style=Play.Events.Run.new()

func _physics_process(dt):
	if not hud or ending or (paused and not online.live) or hold>0:
		return
	if driving:
		var drive:Array=g.session.parked_input(g.riders[0]) if paused else g.controls.poll(0)
		g.advance(dt,[drive])
		route.tick(g,dt)
		play.step(dt)
	elif film.ticks<Sequence.LENGTH:
		film.drive()

func _process(dt):
	if not hud or ending:
		return
	if online.active:
		var was_online:=online.live
		online.tick(dt)
		if online.live!=was_online or not online.active:
			late=g.weather==1
			apply_light()
			quality()
			g.controls.slots[0]=pad
			play.row=0
			panel(4)
		if online.live and play.screen==4:
			play.row=mini(play.row,online.labels().size()-1)
	if paused:
		if online.live:
			# Menus stop local throttle. The other riders and the clock continue.
			g.update_scene(minf(dt,.08))
			works.render_live(g,dt)
		if play.screen==3:
			workshop_camera(dt)
		hud.queue_redraw()
		return
	if hold>0:
		hold-=1
	if driving:
		g.update_scene(minf(dt,.08))
		works.render_live(g,dt)
		traffic_audio(minf(dt,.08))
	else:
		film.present(minf(dt,.08))
		if film.ticks>=Sequence.LENGTH:
			loops+=1
			late=not late
			start(false)
	hud.hints=maxf(0.,hud.hints-dt)
	hud.queue_redraw()

func panel(page:int):
	var old:=play.screen
	if page!=4:online.entering=false
	if page==4:g.menu_pad=pad
	play.screen=page
	play.row=0
	# The workshop previews the assembled vehicle at its real location.
	if page==1:
		route.terrain_chart(g.sand)
	if old==3 and page!=3:
		play.save()
		g.cameras[0].initialized=false
		g.cameras[0].portrait(0.)
		g.update_scene(0.)
	if page==3:
		play.orbit=.76
	pause(page!=0)
	hud.visible=true
	hud.hints=2.8
	menu_hold=false

func navigate(key:int,button:int):
	var page:=play.screen
	if page==4 and online.entering:
		invite_input(key,button)
		return
	if key==KEY_O:
		panel(4 if page!=4 else 0)
		return
	if key in [KEY_ESCAPE,KEY_M] or button in [JOY_BUTTON_B,JOY_BUTTON_START]:
		panel(0)
		return
	if key==KEY_T:
		panel(3 if page!=3 else 0)
		return
	if key==KEY_P:
		panel(2 if page!=2 else 0)
		return
	if key in [KEY_TAB,KEY_E] or button==JOY_BUTTON_RIGHT_SHOULDER:
		panel(1+page%4)
		return
	if key==KEY_Q or button==JOY_BUTTON_LEFT_SHOULDER:
		panel(1+posmod(page-2,4))
		return
	var size:int=[0,hud.ROWS.size(),Play.MENU.size(),Play.TRIM.size(),online.labels().size() if page==4 else 0][page]
	if key in [KEY_DOWN,KEY_S] or button==JOY_BUTTON_DPAD_DOWN:
		play.row=(play.row+1)%size
		return
	if key in [KEY_UP,KEY_W] or button==JOY_BUTTON_DPAD_UP:
		play.row=posmod(play.row-1,size)
		return
	var yes:=key in [KEY_ENTER,KEY_KP_ENTER] or button==JOY_BUTTON_A
	var left:=key in [KEY_LEFT,KEY_A] or button==JOY_BUTTON_DPAD_LEFT
	var right:=key in [KEY_RIGHT,KEY_D] or button==JOY_BUTTON_DPAD_RIGHT
	if page==4:
		if left or right or yes:
			online_choice(play.row,-1 if left else (1 if right else 0))
		return
	if online.active and ((page==1 and play.row!=0) or page==2 or (page==3 and online.locked())):
		if yes or left or right:
			online.status="Finish or withdraw before tuning" if page==3 else "Use room challenges while online"
			panel(4)
		return
	if page==3:
		if left or right or (yes and play.row==size-1):
			play.edit(-1 if left else 1)
			play.orbit=.76
		elif yes:panel(0)
		return
	if not yes:return
	var sel:=play.row
	if page==1 and sel==hud.ROWS.size()-1:
		return_to_garage()
		return
	panel(0)
	if page==2:
		play.visit(sel)
	elif sel==0:return
	elif sel<=4:
		play.visit(0 if sel==4 else 6)
		if sel in [2,3]:
			route.drop(g,sel-1)
	elif sel==5:
		start(true)
	else:
		start(false)
	if driving:
		g.update_scene(0.)
		works.render_live(g,0.)

func workshop_camera(dt:float):
	play.orbit+=dt*.24
	var m=g.riders[0]
	var camera:Camera3D=g.cameras[0]
	var scale_m:float=[4.,4.3,6.2,4.2,6.53,8.25,9.12][play.car]
	var out:=Vector3(sin(play.orbit),0.,cos(play.orbit)).rotated(Vector3.UP,atan2(m.basis.z.x,m.basis.z.z))
	var side:=out.cross(Vector3.UP)
	var p:Vector3=m.p+Vector3.UP*(.24 if play.car!=6 else .47)
	var eye:Vector3=p+out*scale_m+Vector3.UP*scale_m*.166
	eye.y=maxf(g.sand.height(eye.x,eye.z)+.8,eye.y)
	camera.global_position=eye
	camera.look_at(p+side*scale_m*.224,Vector3.UP)
	camera.fov=34.
	camera.portrait(scale_m)

func traffic_audio(dt:float):
	var m=g.riders[0]
	var radius:=route.truck_pos.distance_to(Vector2(m.p.x,m.p.z))
	if other_motor.players.is_empty():
		if radius>77.:return
		other_motor.setup(g.Machine.TRUCK,-1)
	var car=works.chassis
	car.throttle=0. if route.waiting else minf(1.,route.truck_speed*.054)
	car.rpm=lerpf(car.rpm,1280.+route.truck_speed*205.,1.-exp(-dt*4.3))
	if radius<82.:
		other_motor.spatial(m,car,g.cameras[0].basis.x,dt)
	other_motor.mix_engine(car,dt,g.audio_on,.69*(1.-smoothstep(1.,77.,radius))/(1.+radius*.072))

func invite_input(key:int,button:int):
	if key in [KEY_ESCAPE,KEY_O] or button in [JOY_BUTTON_B,JOY_BUTTON_START]:
		online.entering=false
		return
	if key in [KEY_ENTER,KEY_KP_ENTER] or button==JOY_BUTTON_A:
		online.start(online.digits)
		play.row=0
		return
	var k:=online.digit
	if key in [KEY_LEFT,KEY_A] or button==JOY_BUTTON_DPAD_LEFT:
		online.digit=posmod(k-1,4)
	elif key in [KEY_RIGHT,KEY_D] or button==JOY_BUTTON_DPAD_RIGHT:
		online.digit=(k+1)%4
	elif (key>=KEY_0 and key<=KEY_9) or (key>=KEY_KP_0 and key<=KEY_KP_9):
		online.digits[k]=str(key-KEY_0 if key<=KEY_9 else key-KEY_KP_0)
		online.digit=(k+1)%4
	elif key in [KEY_UP,KEY_DOWN,KEY_W,KEY_S] or button in [JOY_BUTTON_DPAD_UP,JOY_BUTTON_DPAD_DOWN]:
		var up:=key in [KEY_UP,KEY_W] or button==JOY_BUTTON_DPAD_UP
		online.digits[k]=str(posmod(int(online.digits[k])+(1 if up else -1),10))

func online_choice(row:int,delta:int):
	if not online.active:
		if delta!=0:return
		if row==0:
			online.start()
		else:
			online.entering=true
			online.digit=0
			online.digits="0000"
			online.status=""
		return
	if online.live and row==2 and g.session.rally.owner==g.session.room.you:
		if delta==0:
			g.session.rally.clear()
			play.row=0
			online.status="Challenge closed. Free ride continues."
		return
	if not online.live or row==online.labels().size()-1:
		if delta==0:
			online.stop("Back in solo free ride")
			apply_light()
			quality()
			play.row=0
			g.controls.slots[0]=pad
		return
	if row==1 and delta!=0:
		online.vehicle_key=posmod(online.vehicle_key+delta,maxi(1,g.session.peers.size()))
		return
	if row==1 and online.locked():
		online.status="Withdraw before fast travel"
	elif online.change(row,delta):
		panel(0)
