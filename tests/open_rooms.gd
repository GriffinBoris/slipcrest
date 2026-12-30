extends SceneTree
# Exercise the published room envelope without a network dependency. Live
# socket, membership and rejoin checks are in room_ride and room_camp.
static var spec = preload("res://tests/RideFixtures.cs").new()
const Game=preload("res://src/main.tscn")
const Room=preload("res://src/network/RoomRide.cs")
const TreeLab=preload("res://tests/ForestFixture.cs")
const Survey=preload("res://tests/CoastalFixture.cs")
var trees:=TreeLab.new()
var survey:=Survey.new()
var checks:=0
var failures:=0


func _initialize():
	run.call_deferred()


func expect(ok:bool, message:String):
	checks+=1
	if not ok:
		printerr("FAIL ",message)
		failures+=1


func room(you:int,zone:int,seed:=412):
	var g=Game.instantiate()
	g.demo=true
	root.add_child(g)
	g.menu_pad=-2
	g.controls.slots[0]=-2
	g.compact=true
	g.selection[0]=5
	g.session=Room.new()
	var link=g.session.room
	link.hosting=true
	var bytes:=PackedByteArray([0,0,0,0,zone,5])
	bytes.encode_u32(0,seed)
	link._notice('{"you":%d,"world":"%s","code":"0032","name":"Red Gulch","public":false}'%[you,bytes.hex_encode()])
	link._notice('{"roster":[[1,0],[2,1],[3,2]]}')
	g.session.tick(g)
	return g


func leave(g):
	g.garage()
	g.free()


func map(g,check_rows:=true):
	g.pause_ride()
	g.press(-2,"down")
	g.press(-2,"ok")
	if not check_rows: return
	expect(g.atlas.open and not g.atlas.trails,"directly into places")
	var names:Array=g.atlas.rows.map(func(row): return row[0])
	expect(names.slice(0,4)==["Current position","Kestrel Beach","Alder Flats","Whaleback Dunes"],"coast above the fold")
	expect("High Divide" in names and "Mirage Flats" in names and "Heron Wash" not in names,"dry starts share a world")


func weather():
	var a = room(1,0)
	var b = room(2,0)
	a.sand.clock = 154.
	b.sand.clock = 2.
	for tick in 4:
		for g in [a,b]:
			g.sand.collect()
	a.session._frame(a,PackedByteArray([2,0])+b.session.frame(b.riders[0]))
	b.session._frame(b,PackedByteArray([1,0])+a.session.frame(a.riders[0]))
	for g in [a,b]:
		g.desert.conditions(5,0.,g.riders)
	expect(b.sand.clock==2. and b.sand.sky_offset==152., "late clock keeps local sediment age")
	var cell: Vector2 = a.sand.storm_point(a.sand.clock,0.,200.)
	var inside := Vector3(cell.x,0.,cell.y)
	expect(a.sand.air_at(inside)==b.sand.air_at(inside) and a.sand.veil(inside)>.4 and a.sand.veil(inside)==b.sand.veil(inside),
		"the same wind and passing wall reach late arrivals")
	expect(a.sand.flow_at(153.,inside)==b.sand.flow_at(1.,inside),
		"wind history uses the beacon too")
	expect(a.desert.cloud_state==b.desert.cloud_state, "cloud shadows share the wind clock")
	leave(a)
	leave(b)


func away():
	for zone in [0,3,4,6,8,13]:
		var a=room(1,zone)
		var b=room(2,zone)
		var origin:Vector2=a.session.origin
		if zone in [3,6,8,13]: expect(a.site==0 and b.site==0,"removed departure falls back to Launch Valley")
		expect(a.area_center==Vector2.ZERO and b.area_center==a.area_center,"fixed room origin")
		expect(a.inside_area(Vector2(-30714,30714)) and not a.inside_area(Vector2(30720,0)), "preserve network envelope")
		map(a)
		a.press(-2,"down")
		a.press(-2,"ok")
		var at:Vector2=a.atlas.pin
		var r=a.session.rally
		r.extra.alternate=true
		b.session.rally.receive(b,1,r.packet(a))
		expect(b.session.rally.extra.pins.get(1)==at and at==spec.PlaceAt(15),"distant pin received")
		map(b)
		b.atlas.index=b.atlas.rows.find_custom(func(row): return row[0].ends_with(" pin"))
		b.press(-2,"cam")
		expect(b.atlas.open and b.session.epoch==0,"peer pins cannot supply a landing")
		b.atlas.index=1
		b.session.rally.marking=true
		b.press(-2,"cam")
		b.session.rally.marking=false
		b.session.partner=1
		b.press(-2,"cam")
		b.session.partner=0
		b.session.watching=1
		b.press(-2,"cam")
		b.session.watching=0
		b.session.rally.playing=true
		b.press(-2,"cam")
		b.session.rally.playing=false
		expect(b.atlas.open and b.session.epoch==0,"no map moves during a tow, spectating or event")
		b.press(-2,"cam")
		var m=b.riders[0]
		expect(not b.atlas.open and b.session.epoch==1 and m.p.z< -2500. and m.v.length()<.1,"coast arrival")
		expect(b.atlas.location(b,0)=="Kestrel Beach","the HUD follows travel without changing the spawn")
		b.boundary(m)
		expect(m.p.z< -2500. and b.area_center==Vector2.ZERO and b.session.origin==origin,"no recentering or snap back")
		b.session.command(b,"restart")
		expect(Vector2(m.p.x,m.p.z).distance_to(origin)<19.,"restart uses original drop")
		# A fall is no jump to another place, so nobody drops out of a challenge.
		var epoch:int=b.session.epoch
		m._crash(Vector3.ZERO,Vector3.ZERO)
		b.press(-2,"reset")
		for tick in ceili(spec.MachineThrowTime*120.)+1:
			b.advance(1./120.,[[0.,0.,0.,0.,0.,false]])
		expect(m.disabled==0. and b.session.epoch==epoch,"getting up online keeps the entry")
		leave(a)
		leave(b)
		await process_frame


func beacon(g,id:int,site:int):
	g.site=site
	g.session.rally.extra.alternate=true
	var packet:=PackedByteArray([id,0])
	packet.append_array(g.session.rally.packet(g))
	return packet


func departure():
	var a=room(1,2)
	var b=room(3,2)
	var r=b.session
	expect(not r.playing,"join waits for leader only in coastal gateway")
	r.room.incoming.append(beacon(a,2,17))
	r.tick(b)
	expect(not r.playing,"ignore a different member's departure")
	r.room.incoming.append(beacon(a,1,15))
	r.tick(b)
	expect(r.playing and b.site==15 and r.room.world[4]==2 and b.riders[0].p.z< -2500.,"validated coast and unmodified room identity")
	r.room.incoming.append(beacon(a,1,16))
	r.tick(b)
	expect(b.site==15 and r.epoch==0,"beacons cannot move a rider after launch")
	leave(b)
	for site in [16,17,18,19,20,21]:
		b=room(2,2)
		b.session.room.incoming.append(beacon(a,1,site))
		b.session.tick(b)
		expect(b.site==site and b.session.origin==spec.PlaceAt(site),"new departure %d survives relay" % site)
		leave(b)
	for invalid in [0,7,14,13,255]:
		b=room(2,2)
		var msg:PackedByteArray=beacon(a,1,15)
		msg[219]=invalid
		b.session.room.incoming.append(msg)
		b.session.tick(b)
		expect(b.site==0 and not b.sand.field.Flooded,"invalid beacon falls back to Launch Valley")
		leave(b)
	leave(a)


func grid(seed:int):
	for zone in [15,16,17]:
		var g=room(1,0,seed)
		var points:Array[Vector2]=[]
		var spacing:=INF
		var dry:=true
		var clear:=true
		for seat in 10:
			g.session.room.seats={1:seat}
			map(g, false)
			g.atlas.index=g.atlas.rows.find_custom(func(row): return row[0]==spec.PlaceName(zone))
			g.press(-2,"cam")
			var m=g.riders[0]
			var p:=Vector2(m.p.x,m.p.z)
			expect(not g.atlas.open and g.session.epoch==seat+1 and p.distance_to(g.start_at(zone))<40.,"seat %d on drop %d"%[seat,zone])
			expect(g.atlas.location(g,0)==g.place_name(zone),"arrival label matches place")
			for q in points: spacing=minf(spacing,p.distance_to(q))
			points.append(p)
			dry=dry and survey.Depth(g.sand,p)<=.08
			clear=clear and trees.Clear(g.sand,p,3.)
		print("  ",seed," / ",zone," minimum seat spacing %.2f m"%spacing)
		expect(spacing>6. and clear and dry,"separate, unobstructed coastal grid")
		leave(g)
		await process_frame


func run():
	weather()
	departure()
	await away()
	for seed in [0,412,999999]: await grid(seed)
	print("Open rooms: %d checks, %d failures"%[checks,failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self,int(failures>0))
