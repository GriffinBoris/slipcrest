extends SceneTree

static var spec = preload("res://tests/RideFixtures.cs").new()
static var RideAtlasApi = load("res://src/ui/RideAtlas.cs")
static var RoomRiderApi = load("res://src/network/RoomRider.cs")

const Game = preload("res://src/main.tscn")
const Sand = preload("res://src/simulation/terrain/Sand.cs")
const Group = preload("res://src/network/RoomRide.cs")
const Atlas = preload("res://src/ui/RideAtlas.cs")
const Prefs = preload("res://src/storage/RidePreferences.cs")
const DT := 1./120.
var checks := 0
var failures := 0


func _initialize():
	run.call_deferred()


func expect(ok: bool, title: String):
	checks += 1
	if not ok:
		printerr("FAIL ",title)
		failures += 1


func choose(g,label: String):
	g.cursor = g.rows().find(label)
	expect(g.cursor>=0,"menu "+label)
	g.press(-2,"ok")


func game():
	var g = Game.instantiate()
	g.demo = true
	root.add_child(g)
	g.menu_pad = -2
	g.selection[0] = 4
	g.controls.slots[0] = -2
	return g


func mode_picker():
	var g = game()
	g.site=spec.RideGameMarked
	g.press(-2,"ok")
	expect(g.site==spec.PlaceIds[0],"a marked start that is gone gives way to the beach")
	for mode in [spec.ModePickerSolo,spec.ModePickerSplit]:
		g.press(-2,"up")
		expect(g.rows()[g.cursor]=="Drop zone","up to drop from Free ride")
		g.press(-2,"right")
		expect(g.site==spec.PlaceIds[1] and g.value("Drop zone")=="The Blow","direct selection in solo and split")
		g.press(-2,"ok")
		expect(g.atlas.choosing and g.rows()[g.cursor]=="Drop zone","drop zone opens the start map")
		g.press(-2,"ok")
		expect(not g.atlas.choosing and g.site==spec.PlaceIds[1] and g.rows()[g.cursor]=="Ride" and g.mode==spec.RideGameModeGarage,"return to one-press Free ride")
		g.press(-2,"right")
		g.press(-2,"up")
		g.press(-2,"left")
		expect(g.site==spec.PlaceIds[0] and g.activity==spec.RideEventsFree,"drop zone leaves the fixed course first")
		g.press(-2,"down")
		var reached := {"Ride":true}
		for _pass in 8:
			g.press(-2,"down")
			if g.rows()[g.cursor]=="Drop zone": continue
			for _step in 6:
				g.press(-2,"right")
				reached[g.rows()[g.cursor]] = true
		for id in mode:
			expect(reached.has(id),"D-pad reaches "+id)
		if g.layout:
			break
		expect(not reached.has("Follow the leader"),"solo hides two-rider modes")
		choose(g,"Custom race")
		expect(g.mode == spec.RideGameModeGarage and g.status_time>0.,"no accidental launch of an empty race")
		g.cursor = g.rows().find("Ride")
		g.press(-2,"right")
		g.press(-2,"next_tab")
		expect(g.home.page=="Ride setup" and g.activity==spec.RideEventsSprint,"set up selected sprint")
		g.press(-2,"back")
		expect(g.rows()[g.cursor]=="Dune sprint","return focus to the selected mode")
		g.press(-2,"ok")
		expect(g.mode==spec.RideGameModeRide and g.event.kind==spec.RideEventsSprint,"grid launches the selected event")
		g.garage()
		choose(g,"Multiplayer")
		choose(g,"Split screen")
	choose(g,"Ride setup")
	choose(g,"Screen")
	expect(g.layout==2 and "Rider 2" in g.home.items(g),"split setup keeps the second rider")
	choose(g,"Screen")
	expect(g.layout==1,"split layout wraps without switching to solo")
	g.press(-2,"back")
	choose(g,"Follow the leader")
	expect(g.mode==spec.RideGameModeJoin,"leader mode waits for a second input")
	g.press(3,"ok")
	expect(g.active==2 and g.event.kind==spec.RideEventsFollow,"second pad starts leader mode")
	g.free()


func start_map():
	var g = game()
	g.press(-2,"ok")
	choose(g,"Drop zone")
	var places: Array = Array(spec.PlaceIds)
	# Follow every arrow from every start that has been found.
	var found := [g.site]
	for here in found:
		for way in ["up","down","left","right"]:
			for _step in places.size():
				if g.site==here: break
				g.press(-2,"next_tab")
			expect(g.site==here,"cycle to "+spec.PlaceName(here))
			g.press(-2,way)
			if g.site not in found: found.append(g.site)
	expect(found.size()==places.size(),"arrows reach every start, found %d" % found.size())
	var last: int = g.site
	g.press(-2,"back")
	expect(not g.atlas.choosing and g.site==spec.PlaceIds[0] and g.rows()[g.cursor]=="Drop zone","back keeps the old start")
	g.press(-2,"ok")
	while g.site!=last: g.press(-2,"prev_tab")
	g.press(-2,"ok")
	g.press(-2,"ok")
	expect(g.mode==spec.RideGameModeRide and RideAtlasApi.flat(g.riders[0]).distance_to(spec.PlaceAt(last))<4.,"ride from the chosen start")
	g.free()


func course_map():
	var g = game()
	var key := InputEventKey.new()
	key.keycode = KEY_M
	key.physical_keycode = KEY_M
	key.pressed = true
	for mode in [spec.RideEventsFree,spec.RideEventsSprint,spec.RideEventsDrag,spec.RideEventsBuild,spec.RideEventsStyle]:
		g.activity=mode
		g.launch()
		var m=g.riders[0]
		var pos:Vector3=m.p
		var clock:float=g.event.clock
		g.dispatch_input(key)
		expect(g.mode==spec.RideGameModePause and g.atlas.open and g.cursor==1, "direct M map %d"%mode)
		if mode==spec.RideEventsFree:
			g.dispatch_input(key)
			expect(g.mode==spec.RideGameModeRide and not g.atlas.open,"M toggles back to riding")
		else:
			var names:Array=g.atlas.rows.map(func(row):return row[0])
			expect(names.slice(0,2)==["Current position","Start"],"course opens at rider %d"%mode)
			g.press(-2,"next_tab")
			g.press(-2,"down")
			g.press(-2,"cam")
			g.press(-2,"ok")
			expect(g.atlas.open and not g.atlas.trails and g.atlas.zoom==1 and not g.atlas.has_pin,"read-only course detail")
			expect(m.p==pos and g.event.clock==clock,"viewing a race never advances or moves a rider")
			g.press(-2,"back")
			expect(not g.atlas.open and g.cursor==1 and g.rows()[1]=="Island map","back returns to Map")
			g.press(-2,"back")
		g.garage()
	g.layout=1
	g.launch()
	g.dispatch_input(key)
	expect(g.mode==spec.RideGameModeRide,"M stays available to the second keyboard in split screen")
	g.pause_ride()
	g.press(-2,"down")
	g.press(-2,"ok")
	expect(g.atlas.open,"same controller position in split")
	g.free()


func menu_and_map():
	var g = game()
	g.press(-2,"ok")
	choose(g,"Ride setup")
	g.press(-2,"down")
	expect(g.rows()[g.cursor]=="Activity","solo ride setup")
	g.cursor = g.rows().find("Drop zone")
	g.press(-2,"left")
	expect(g.site==spec.PlaceIds[-1] and g.value("Drop zone")=="Stone Quarry","controller reaches the last start from the first")
	g.press(-2,"right")
	expect(g.site==spec.PlaceIds[0],"drop zones wrap back to the beach")
	for place in ["The Blow","Glass Lake","Lantern Key","Heron Flats"]:
		g.press(-2,"right")
		expect(g.value("Drop zone")==place,"controller reaches "+place)
	for i in 4:
		g.press(-2,"left")
	expect(g.site==spec.PlaceIds[0],"return to the first start")
	g.press(-2,"back")
	g.press(-2,"back")
	g.press(-2,"next_tab")
	expect(g.home.page=="Settings","controller settings shortcut")
	choose(g,"Preferences")
	g.press(-2,"right")
	g.press(-2,"next_tab")
	expect(g.rows()[g.cursor]=="Frame target","display tab")
	var cfg := ConfigFile.new()
	g.prefs.store(cfg)
	var prefs := Prefs.new()
	prefs.read(cfg)
	expect(prefs.values[0]==2,"device preferences survive restart")
	g.press(-2,"back")
	g.launch()
	var m = g.riders[0]
	var controls := [1.,0.,.25,0.,0.,false,Vector2.ONE,false,true]
	var shaped: Array = g.prefs.control(controls,m)
	expect(shaped[2]>.25 and shaped[8] and controls[2]==.25,"steering curve preserves raw input and clutch")
	var atlas = g.atlas
	g.pause_ride()
	g.press(-2,"up")
	expect(g.rows()[g.cursor]=="Garage","up from resume stays on ride and returns to garage")
	g.press(-2,"next_tab")
	expect(g.rows()[g.cursor]=="Weather","desert conditions have their own tab")
	g.press(-2,"next_tab")
	g.press(-2,"up")
	expect(g.rows()[g.cursor]=="Quit","settings stays separate from ride")
	g.press(-2,"next_tab")
	g.press(-2,"down")
	expect(g.rows()[g.cursor]=="Island map","map directly below resume")
	var west := Vector2(-3900.,0.)
	expect(g.inside_area(west) and not g.inside_area(Vector2(INF,0.)), "a free ride has no edge")
	choose(g,"Island map")
	var destinations := {}
	for row in atlas.rows:
		if row[2]: destinations[row[0]] = row[1]
	expect(destinations.size() == spec.PlaceIds.size(), "all starts share the map")
	for id in spec.PlaceIds:
		expect(destinations.get(spec.PlaceName(id)) == spec.PlaceAt(id), "map destination %d" % id)
	for i in 4: g.press(-2,"down")
	g.press(-2,"ok")
	expect(atlas.has_pin and atlas.pin==spec.PlaceAt(spec.PlaceIds[3]) and g.mode==spec.RideGameModeRide,"pin a destination")
	g.pause_ride()
	choose(g,"Island map")
	for i in 4: g.press(-2,"down")
	g.press(-2,"cam")
	expect(g.area_center==spec.PlaceAt(spec.PlaceIds[3]) and not atlas.has_pin and (m.p-m.basis.y*m.com).distance_to(Vector3(g.area_center.x,g.sand.height(g.area_center.x,g.area_center.y),g.area_center.y))<.002,"fast travel moves area and rider")
	expect(g.atlas.location(g,0)=="Lantern Key","HUD reads current location after fast travel")
	m.spawn(Vector2.ZERO)
	g.recover(0,true)
	expect(RideAtlasApi.flat(m).distance_to(g.area_center)<.3,"restart uses new drop")
	m.spawn(spec.PlaceAt(spec.PlaceIds[11]))
	m.wear = true
	m.damage = .42
	m.wheels[0].bend = .66
	m.wheels[-1].tread_loss = .31
	m.temperature = 147.
	m.step(DT,1.,0.,0.,0.,0.,false)
	expect(m.physics.Cutout>0. and m.wheels[0].bend>.5,"thermal cutout and damaged wheel survive driving")
	atlas.sample = 0.
	atlas.step(g,DT)
	expect(m.physics.Cutout==0. and m.wheels[0].bend==0. and m.wheels[-1].tread_loss==0. and m.damage==0.,"automatic service")
	expect(atlas.caches.size()==6,"six salvage sites")
	var old: int = g.event.credits
	m.spawn(atlas.caches[0])
	m.grounded = true
	m.last_air = 1.6
	m.landing_time = 2.
	atlas.daily = -1
	for i in 2:
		atlas.sample = 0.
		atlas.step(g,DT)
	expect(atlas.parts==1 and g.event.credits==old+135,"daily and salvage rewards once")
	atlas.save(cfg)
	var restored := Atlas.new()
	restored.load_data(cfg)
	expect(restored.parts==1 and restored.daily==atlas.day,"save discoveries")
	g.garage()
	g.free()


func rescue():
	var g = game()
	g.launch()
	g.pause_ride()
	choose(g,"Recovery call")
	var atlas = g.atlas
	expect(atlas.stranded!=null and g.mode==spec.RideGameModeRide,"generate stranded quad")
	if atlas.stranded:
		var m=g.riders[0]
		m.spawn(atlas.origin+Vector2(0.,6.))
		for t in 30:
			g.advance(DT,[[0.,0.,0.,0.,0.,false]])
		g.press(-2,"tow")
		expect(g.tow.attached,"attach at the recovery site")
		var old: int = g.event.credits
		if g.tow.attached:
			g.pause_ride()
			choose(g,"Winch")
			expect(g.tow.winding,"engage winch")
			for i in 1500:
				g.advance(DT,[[minf(.53,i/370.),0.,0.,0.,0.,false]])
				if not atlas.stranded or not g.tow.attached:
					break
			if atlas.stranded:
				print("Recovery diagnostic ",g.status," bogged ",atlas.stranded.bogged," distance ",RideAtlasApi.flat(atlas.stranded).distance_to(atlas.origin))
			expect(not atlas.stranded and not g.tow.attached and atlas.calls==1 and g.event.credits==old+125,"tow 60 ft under own power")
	g.garage()
	g.free()


func participant(id: int, leader = null):
	var g=game()
	g.session=Group.new()
	var link=g.session.room
	link.hosting=true
	link._notice('{"you":%d,"world":"000000000005","code":"0050","name":"Quiet Valley","public":false}'%id)
	link._notice('{"roster":[[1,0],[2,1]]}')
	# Whoever joins waits for the leader's start before the ride begins.
	if leader: link.incoming.append(PackedByteArray([1,0])+leader.session.rally.packet(leader))
	g.session.tick(g)
	return g


func multi():
	var a=participant(1)
	var b=participant(2,a)
	var r=a.session.rally
	var other=b.session.rally
	a.prefs.values[8]=2
	a.atlas.has_pin=true
	a.atlas.pin=Vector2(77.,0.)
	r.kind=spec.RallyCourse
	r.place(a)
	for i in 3:
		a.riders[0].spawn(Vector2(0.,25.*(i+1)))
		a.press(-2,"gate")
	expect(r.extra.flags.size() == 3, "gate placement updates the live course")
	a.press(-2, "undo")
	expect(r.extra.flags.size() == 2, "undo removes the last live gate")
	a.press(-2, "gate")
	expect(r.extra.flags.size() == 3, "replacing a removed gate")
	a.riders[0].spawn(Vector2(0.,100.))
	r.place(a)
	var data: PackedByteArray=r.packet(a)
	other.receive(b,1,data)
	expect(other.extra.flags.size()==3 and other.phase==spec.RallyOpen and other.extra.flags==r.extra.flags,"course beacon")
	expect(other.extra.pins.get(1)==a.atlas.pin and other.extra.names.get(1)=="Raven","callsign and waypoint")
	data.encode_float(61,NAN)
	expect(other.extra.course(b,data).is_empty(),"reject invalid checkpoint")
	a.riders[0].spawn(Vector2(0.,100.))
	r._score(a,DT)
	expect(r.score==0. and r.extra.next==0,"cannot skip checkpoints")
	for i in 3:
		a.riders[0].spawn(Vector2(0.,25.*(i+1)))
		r._score(a,DT)
	expect(r.extra.next==3,"pass ordered checkpoints")
	var peer = RoomRiderApi.new()
	peer.model=b.riders[0]
	peer.seen=Time.get_ticks_msec()
	a.session.peers[2]=peer
	for kind in [spec.RallyTag,spec.RallyInfection,spec.RallyConvoy,spec.RallyStunt]:
		r.clear()
		r.kind=kind
		r.place(a)
		r.roster[2]=0.
		r.phase=spec.RallyLive
		peer.model.p=a.riders[0].p+Vector3.RIGHT*2.
		if kind in [spec.RallyTag,spec.RallyInfection]:
			r.extra.contacts(a,DT)
			expect(r.extra.carrier==1 and not r.extra.sick.has(2),"tag grace period")
			r.extra.contacts(a,2.1)
			other.receive(b,1,r.packet(a))
			expect(other.extra.carrier==2 if kind==spec.RallyTag else other.extra.sick.has(2),"share tag state")
		elif kind==spec.RallyConvoy:
			r._score(a,.2)
			expect(r.score==0.,"no convoy score while parked")
			peer.model.v=Vector3.BACK*8.
			a.riders[0].v=peer.model.v
			r._score(a,.2)
			expect(r.score>.19,"convoy in motion")
		else:
			a.riders[0].grounded=false
			r._score(a,.7)
			expect(r.score==0.,"unlanded stunt")
			a.riders[0].grounded=true
			r._score(a,DT)
			expect(r.score>=31.,"clean landing")
	r.clear()
	r.kind=spec.RallyCourse
	var right := InputEventJoypadButton.new()
	right.button_index=JOY_BUTTON_DPAD_RIGHT
	right.pressed=true
	Input.parse_input_event(right)
	Input.flush_buffered_events()
	a.controls.slots[0]=0
	expect(a.PollRider(0)[2]==1.,"the D-pad steers in a room")
	r.marking=true
	expect(a.PollRider(0)[2]==0.,"but not while it places gates")
	r.marking=false
	a.controls.slots[0]=-2
	var up: InputEventJoypadButton = right.duplicate()
	up.pressed=false
	Input.parse_input_event(up)
	Input.flush_buffered_events()
	r.clear()
	a.session.target=2
	a.session.pick(a,"cam")
	expect(a.session.focus(a)==peer.model,"spectate")
	a.session.room._notice('{"roster":[[1,0]]}')
	a.session.tick(a)
	expect(not a.session.watching and not a.session.peers and a.session.playing,"spectated rider leaves")
	for g in [a,b]:
		g.garage()
		g.free()


func patches():
	var s:=Sand.new()
	s.add(Vector2i(3,4),-.1)
	expect(s.dirty[Vector2i.ZERO]==0,"interior only needs one upload")
	s.add(Vector2i(0,3),-.1)
	expect(s.dirty[Vector2i.ZERO]==spec.SandEdgeX,"borrowed column")
	s.add(Vector2i(2,0),-.1)
	expect(s.dirty[Vector2i.ZERO]==3,"combine row and column")
	s.add(Vector2i.ZERO,-.1)
	expect(s.dirty[Vector2i.ZERO]==spec.SandAllEdges,"borrowed corner")
	s.add(Vector2i(-128,-125),-.1)
	expect(s.dirty[Vector2i(-1,-1)]==spec.SandEdgeX,"negative edge")


func budget():
	var g = game()
	g.launch()
	var view := SubViewport.new()
	g.views.append(view)
	g.prefs.scale=.8
	g.prefs.apply_scale(g)
	expect(is_equal_approx(view.scaling_3d_scale,.85),"split scale cannot leak into solo")
	g.prefs.scale=.97
	g.prefs.apply_scale(g)
	expect(view.msaa_3d==Viewport.MSAA_2X and g.desert.env.ssao_enabled and not g.prefs.light_spray,"fewer pixels alone take nothing else away")
	g.demo = false
	g.prefs.scale=1.
	g.prefs.apply_scale(g)
	# Too slow all the time: pixels first, then one part after the other, and none at once.
	var order := []
	var reach := 94.
	var smooth := true
	for frame in 260:
		g.prefs.tick(g,.05)
		var shown := [is_equal_approx(view.scaling_3d_scale,.85),g.prefs.cuts>0,g.prefs.cuts>1,g.prefs.cuts>2,g.prefs.cuts>3]
		if order.is_empty() or order[-1]!=shown: order.append(shown)
		smooth = smooth and reach-g.desert.key.directional_shadow_max_distance<1.5
		reach = g.desert.key.directional_shadow_max_distance
	g.demo = true
	expect(order.map(func(shown): return shown.count(true))==[0,1,2,3,4,5] and order[1][0],"resolution gives way first and then one part at a time")
	expect(smooth and reach==42.,"the shadows draw in without a jump")
	expect(is_equal_approx(g.prefs.scale,.85) and view.msaa_3d==Viewport.MSAA_DISABLED and view.scaling_3d_mode==Viewport.SCALING_3D_MODE_FSR and view.screen_space_aa==Viewport.SCREEN_SPACE_AA_FXAA,"slow GPU budget stops at the floor")
	expect(not g.desert.env.ssao_enabled and g.desert.key.directional_shadow_mode==DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS and g.desert.key.directional_shadow_max_distance==42.,"far shadows and AO scale with the budget")
	g.cursor = 4
	g.prefs.press(g,"left")
	expect(g.prefs.scale==1. and view.msaa_3d==Viewport.MSAA_2X and g.desert.env.ssao_enabled,"native restores all effects")
	g.demo = false
	for i in 12:
		g.prefs.tick(g,.20)
	expect(g.prefs.scale==1. and not g.prefs.fallback,"Native remains an explicit choice")
	g.prefs.press(g,"right")
	g.mode=spec.RideGameModeGarage
	g.prefs.tick(g,.30)
	g.prefs.tick(g,.016)
	expect(not g.prefs.fallback,"one loading spike cannot degrade the garage")
	for i in 6:
		g.prefs.tick(g,.20)
	expect(g.prefs.fallback and view.scaling_3d_scale<=.71,"sustained 5 FPS in the garage lightens the scene")
	expect(not g.desert.env.glow_enabled and g.desert.key.directional_shadow_max_distance==42.,"bound expensive lighting")
	g.mode=spec.RideGameModeRide
	g.prefs.apply_scale(g)
	expect(view.scaling_3d_scale<=.71,"the first ride inherits the garage fallback")
	for i in 600:
		g.prefs.tick(g,.016)
	expect(not g.prefs.fallback and g.prefs.scale==spec.RidePreferencesBalanced,"stable recovery through Balanced")
	for i in 6:
		g.prefs.tick(g,.20)
	expect(g.prefs.fallback,"a slow ride can also recover from 5 FPS")
	g.prefs.press(g,"left")
	expect(not g.prefs.fallback and view.scaling_3d_scale==1.,"manual Native clears fallback")
	g.prefs.press(g,"left")
	expect(g.prefs.values[4]==spec.RidePreferencesPerformance and view.scaling_3d_scale<=.71,"Performance is available from the controller")
	g.demo = true
	g.views.erase(view)
	view.free()
	var spray := preload("res://src/rendering/effects/WheelSpray.cs").new()
	g.add_child(spray)
	var near_mesh: Mesh = spray.Sheets.multimesh.mesh
	spray.Sheets.multimesh.visible_instance_count = 9
	spray.Detail(true)
	expect(spray.Sheets.multimesh.mesh.get_surface_count()<near_mesh.get_surface_count() and spray.Sheets.multimesh.visible_instance_count==9,"distant sheet has fewer slices, not fewer strips")
	spray.Detail(false)
	expect(spray.Sheets.multimesh.mesh==near_mesh,"near slices return without rebuilding")
	g.free()


func garage_camera():
	var g = game()
	for world in [0,74105,1,91812,275251,427415]:
		g.sand.reseed(world)
		var at := Vector3(1263,g.sand.height(1263,973)+.8,973)
		for radius in [4.98,6.7,7.53,9.6,9.6*1.29]:
			var minimum := INF
			for sample in 36:
				g.menu_time = float(sample)
				var ray := Basis(Vector3.UP,1.31+.21*sin(g.menu_time*.18)).z
				var eye: Vector3 = g.garage_eye(at,ray,radius)
				for i in range(4,17):
					var point := at.lerp(eye,i/16.)
					minimum = minf(minimum,point.y-g.sand.height(point.x,point.z))
			expect(minimum>.12,"unobstructed garage lens and sightline %s / %s" % [world,radius])
	g.free()


func run():
	var children := root.get_child_count()
	garage_camera()
	budget()
	mode_picker()
	start_map()
	course_map()
	patches()
	menu_and_map()
	rescue()
	multi()
	await preload("res://tests/fixtures/scene_cleanup.gd").drain(self)
	expect(root.get_child_count() == children, "all game scenes left the tree")
	print("Open Desert: %d checks, %d failures"%[checks,failures])
	quit(1 if failures else 0)
