extends SceneTree

static var spec = preload("res://tests/RideFixtures.cs").new()
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")

const Game=preload("res://src/main.tscn")
const Machine=preload("res://src/simulation/vehicles/Machine.cs")
const Soil=preload("res://src/simulation/multiplayer/RoomSand.cs")
const Group=preload("res://src/network/RoomRide.cs")
const Rig=preload("res://src/rendering/vehicles/VehicleRig.cs")
const Prefs=preload("res://src/storage/RidePreferences.cs")
const DT:=1./120.
var failures:=0
var checks:=0


func expect(value: bool, title: String):
	checks+=1
	if not value:
		printerr("FAIL ",title)
		failures+=1


func _initialize():
	run.call_deferred()


func garage(g):
	g.mode=spec.RideGameModeShop
	g.customize("Performance lab",1)
	for model in 6:
		g.selection[0]=model
		g.showcase()
		var base=g.riders[0]
		var front: float=base.wheels[0].psi
		var rear: float=base.wheels[-1].psi
		g.customize("Front PSI",1)
		g.customize("Rear PSI",-1)
		var m=g.riders[0]
		expect(m.wheels[0].psi==front+1. and m.wheels[-1].psi==rear-1.,"independent axle pressure")
		expect(g.value("Rear PSI")=="%.1f PSI" % m.wheels[-1].psi,"lab reads rear pressure")
		expect(m.wheels[0].area<1. and m.wheels[-1].area>1.,"area follows inflation")
		g.pit.sweep(m)
		expect(g.pit.peak.x>0. and g.pit.peak_at.x>4000. and g.pit.curves[2]==g.pit.curves[0],"factory dyno")
		var stock: float=g.pit.peak.x
		g.customize("Induction",1)
		g.pit.sweep(g.riders[0])
		expect(g.pit.peak.x>stock and g.pit.curves[2]!=g.pit.curves[0],"comparison uses same vertical scale")
		g.cursor=g.rows().find("Compression")
		g.pit.preview(g,.1)
		var rig: Rig=g.rigs[0]
		var hub: Node3D=rig.tires[0][0]
		var floor_height: float=hub.global_position.y
		var travel: float=rig.test_travel
		g.pit.preview(g,.1)
		expect(rig.test_travel>0. and rig.test_travel!=travel,"bay suspension moves")
		expect(absf(hub.global_position.y-floor_height)<.001,"hub stays on slab")
		var initial=g.pit.stroke.duplicate()
		g.customize("Compression",1)
		g.pit.preview(g,.1)
		expect(initial!=g.pit.stroke,"damper changes trace")
		g.shake=false
		g.pit.preview(g,.02)
		expect(g.rigs[0].test_travel==0.,"reduced motion")
		g.shake=true
		g.customize("Wear & heat",1)
		m=g.riders[0]
		m.damage=.85
		m.wheels[-1].bend=.86
		m.step(DT,0.,0.,0.,0.,0.,false)
		expect(m.physics.Limp and m.wheels[-1].failure and m.fault().contains("SERVICE"),"wear reports component failure")
		m.recover()
		expect(m.physics.Limp and m.wheels[-1].failure,"recovery keeps mechanical wear")
		m.service()
		expect(not m.physics.Limp and not m.wheels[-1].failure and not m.fault(),"service repairs failure")
		g.customize("Build slot",1)
		expect(g.riders[0].wheels[-1].psi==rear and not g.riders[0].wear,"pressure is per preset")
		g.customize("Build slot",-1)
		expect(g.riders[0].wheels[-1].psi==rear-1.,"return to build")
	g.close_shop()
	g.close_shop()


func hot_clutch():
	# Full gas in a high gear against both brakes gives a repeatable slip load.
	var soil := Soil.new()
	var m = MachineApi.Create(soil,spec.MachineUtility)
	m.equip([0,0,0,0,0,0,1,0])
	m.spawn(Vector2.ZERO)
	m.manual=true
	m.gear=4
	for tick in 3600:
		m.step(DT,1.,1.,0.,0.,0.,true)
		soil.settle(DT,88)
	expect(m.physics.Heat>.72 and m.fault().contains("CLUTCH HOT"),"sustained slip heats the clutch, %.2f"%m.physics.Heat)
	for tick in 2700:
		m.step(DT,0.,0.,0.,0.,0.,false)
	expect(m.physics.Heat==0. and not m.fault(),"lifting cools the plates")


func settings(g):
	var prefs=g.prefs
	var view:=SubViewport.new()
	g.views.append(view)
	prefs.scale=1.
	prefs.apply_scale(g)
	expect(is_equal_approx(view.scaling_3d_scale,.85),"garage is cheaper")
	g.mode=spec.RideGameModeRide
	prefs.apply_scale(g)
	expect(view.scaling_3d_scale==1.,"full quality can return on launch")
	for i in range(spec.RidePreferencesShadows,spec.RidePreferencesAa+1):
		g.cursor=i
		prefs.press(g,"right")
	expect(g.desert.key.directional_shadow_max_distance==42. and prefs.light_spray,"effects are independently adjustable")
	expect(view.msaa_3d==Viewport.MSAA_DISABLED and view.screen_space_aa==Viewport.SCREEN_SPACE_AA_FXAA,"FXAA at native size")
	var cfg:=ConfigFile.new()
	prefs.store(cfg)
	var other:=Prefs.new()
	other.read(cfg)
	expect(other.values==prefs.values,"device settings persist")
	g.mode=spec.RideGameModeGarage
	prefs.measuring=true
	for i in 58:
		prefs.observe(g,.38 if i==12 else .046)
	expect(prefs.fallback and not prefs.measuring and is_equal_approx(prefs.baseline_ms,46.),"live probe resists a single hitch")
	for i in 260:
		prefs.observe(g,.016)
	expect(prefs.slow_ms==16. and prefs.spikes==0 and prefs.FrameCount==72,"bounded frame history")
	var fast:=Prefs.new()
	for i in 360:
		fast.observe(g,.04 if i%60==0 else .005)
	expect(fast.FrameCount==0 and fast.slow_ms==40. and fast.spikes==6,"sample cap and high frame-time tail")
	var slow:=Prefs.new()
	slow.measuring=true
	for i in 6:
		slow.stalled=i
		slow.observe(g,.195)
	expect(slow.fallback and not slow.measuring and is_equal_approx(slow.baseline_ms,195.),"slow GPU saves original cost")
	# The log says at once what the game changed on its own.
	g.mode=spec.RideGameModeRide
	g.demo=false
	var auto:=Prefs.new()
	auto.apply_scale(g)
	expect(auto.LastChange.begins_with("Quality: 3D at 100%, was 0%, with "),"the log has the quality a ride begins with")
	var before: String=auto.LastChange
	auto.apply_scale(g)
	expect(auto.LastChange==before,"no line without a change")
	for i in 200:
		auto.tick(g,.021)
	var line: String=auto.LastChange
	expect(auto.scale<1. and line.contains(", was ") and line.contains("21.0 ms a frame") and line.contains(" at "),"a line says what went, how slow it was and where")
	g.demo=true
	prefs.apply_scale(g)
	g.mode=spec.RideGameModeGarage
	g.views.erase(view)
	view.free()


func packet(id:int, x:float) -> PackedByteArray:
	var frame:=PackedByteArray()
	frame.resize(18+spec.RideSandStride*4)
	frame.encode_u16(0,id)
	for j in 4:
		frame[14+j]=1
		var at = 18+j*spec.RideSandStride
		frame.encode_float(at,x)
		frame.encode_float(at+4,j*.1)
		frame[at+12]=65
		frame[at+13]=140
	return frame


func priority():
	var s:=Soil.new()
	var cuts_seen:=[]
	for i in 14:
		s.receive(packet(2,180.+i),18,Vector3(180.+i,0.,0.))
	s.receive(packet(3,-3.),18,Vector3(-3.,0.,0.))
	s.drain_contacts(Vector3.ZERO)
	cuts_seen.append_array(Array(s.contacts.AppliedX()))
	expect(s.contacts.Prioritized==1 and s.contacts.Thinned>0,"close passes overtake distant backlog")
	expect(cuts_seen.slice(0,4)==[-3.,-3.,-3.,-3.],"full nearby wheel path under load")
	for i in 20:
		s.drain_contacts(Vector3.ZERO)
		cuts_seen.append_array(Array(s.contacts.AppliedX()))
	expect(s.backlog == 0 and cuts_seen.slice(4)==cuts_seen.filter(func(v):return v>=0.),"queue drained")
	var ordered:=cuts_seen.slice(4)
	ordered.sort()
	expect(ordered==cuts_seen.slice(4),"sender order preserved")
	s.clear_remote()
	expect(not s.repair.Pending and s.contacts.Cursor==0,"reconnection discards stale work")


func bank_budget():
	var soil:=Soil.new()
	soil.peer_count=9
	var near:=Soil.new()
	near.peer_count=9
	for i in 9:
		var at:=-13.-i*.65
		var data:=packet(i+2,at)
		for j in 4:
			var start = 18+j*spec.RideSandStride
			data.encode_half(start+10,-.10)
			data.encode_half(start+14,1.2)
			data.encode_half(start+20,14.)
			data.encode_half(start+22,6.)
			data[start+24]=210
		var pose:=Vector3(at,0.,.3)
		soil.receive(data,18,pose)
		near.receive(data,18,pose)
	soil.drain_contacts(Vector3.ZERO)
	near.drain_contacts(Vector3(-15.,0.,0.))
	expect(soil.contacts.BankPasses>0 and not soil.bank_only and soil.shifted>0.,"distant cuts leave real banks")
	expect(not near.contacts.BankPasses and not near.bank_only,"near contacts keep airborne transfer")
	var volume = soil.tossed
	for tile in soil.tiles.values():
		for height in tile.get_data().to_float32_array():
			volume+=height
	expect(absf(volume*spec.SandPitch*spec.SandPitch)<.000001,"remote banks conserve cut volume")


# The corner of a tile in deep dune sand.
const SAND := Vector2(1375.,-740.)

func wire(g):
	return PackedByteArray([g.session.room.you,0])+g.session.frame(g.riders[0])


func correction(g):
	var a=Game.instantiate()
	a.demo=true
	root.add_child(a)
	for host in [a,g]:
		host.session=Group.new()
		host.menu_pad=-2
		var link=host.session.room
		link.hosting=true
		link.you=1 if host==a else 2
		link.seats={1:0,2:1,3:2}
		link.prepare_world(host.session.profile(host),0,0)
		host.session.begin(host)
		host.riders[0].spawn(SAND)
	var cell:=Vector2i((SAND/spec.SandPitch).round())
	a.sand.add(cell,-.24,.7,false)
	a.sand.add(cell+Vector2i(15,15),-.92,.3,false)
	for tick in 36:
		for host in [a,g]:
			host.sand.settle(DT)
			host.sand.collect()
	a.session._frame(a,wire(g))
	var offer:PackedByteArray=wire(a)
	var end:int=318 if a.riders[0].kind==0 else 462
	for index in [0,4,6]:
		var bad:=offer.duplicate()
		bad[end+index]^=1
		g.session._frame(g,bad)
		expect(g.session.warned_version and not g.session.peers and not g.sand.repair.Received,"incompatible room entry rejected")
		g.session.warned_version=false
	g.session._frame(g,offer)
	expect(g.sand.tiles.is_empty(),"revision alone leaves terrain untouched")
	a.session._frame(a,wire(g))
	var data:PackedByteArray=wire(a)
	expect(data.size()<=942 and a.sand.repair.Sent==1,"requested block fits the room frame")
	var corrupt:=data.duplicate()
	corrupt.encode_u16(end+28+2+9,65535)
	g.session._frame(g,corrupt)
	expect(g.sand.tiles.is_empty(),"bad block length rejected atomically")
	var imposter:=data.duplicate()
	imposter[0]=3
	g.session._frame(g,imposter)
	expect(g.sand.tiles.is_empty(),"unrequested sender cannot install terrain")
	g.session._frame(g,data)
	expect(g.sand.repair.Received==1,"matching revision creates missing tile")
	expect(absf(g.sand.pixel(cell.x,cell.y)+.24)<.02 and absf(g.sand._packed(cell.x,cell.y)-.7)<.1,"seam height and packing")
	expect(absf(g.sand.pixel(cell.x+15,cell.y+15)+.92)<.02,"deep opposite corner")
	g.session._frame(g,data)
	expect(g.sand.repair.Received==1,"duplicate ignored")
	g.sand.add(cell,-.1,.1,false)
	var depth:float=g.sand.pixel(cell.x,cell.y)
	g.session._frame(g,offer)
	g.session._frame(g,data)
	expect(g.sand.pixel(cell.x,cell.y)==depth,"later local cut preempts repair")
	a.garage()
	a.free()
	g.garage()


func run():
	var g=Game.instantiate()
	g.demo=true
	root.add_child(g)
	garage(g)
	hot_clutch()
	settings(g)
	priority()
	bank_budget()
	correction(g)
	g.free()
	print("Ride quality: %d checks, %d failures"%[checks,failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, int(failures>0))
