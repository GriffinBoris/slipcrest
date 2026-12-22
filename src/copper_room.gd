extends RefCounted

# Copper Run borrows the ten-seat room's poses and contact stream. The
# course and driver settings fit in the unused tail of the normal beacon.
const MX=preload("res://src/basin_mx.gd")
const Drives=preload("res://src/field_games.gd")
const Ride=preload("res://src/room_ride.gd")
const Round=preload("res://src/rally.gd")
# Generation 2 shares the contact-scale bed. Older clients would disagree on axle heights.
const MAGIC:=0x435002
const GROUPS=["Rider tag","Red Basin MX","Stunt jam"]
const KINDS=[Round.TAG,Round.MOTO,Round.STUNT]
var game
var route
var works
var play
var status:=""
var digits:="0000"
var digit:=0
var entering:=false
var event:=0
var live:=false
var active:=false
var compatible:={}
var syncs:={}
var entered:=false
var pending_recovery:=false
var vehicle_key:=0
var leader:=0

func setup(g,p,r,w):
	game=g
	play=p
	route=r
	works=w

func start(code:="")->bool:
	if active:return false
	if code!="" and (code.length()!=4 or not code.is_valid_int() or code[0] in ["+","-"]):return false
	if game.session.playing:return false
	game.session=Ride.new()
	var s=game.session
	s.room.endpoint=game.room_endpoint
	s.rally.copper=self
	game.world_seed=0
	game.site=0
	game.lobby.code=code
	route.tagging=false
	active=true
	live=false
	entered=false
	pending_recovery=false
	leader=0
	compatible.clear()
	syncs.clear()
	status="Creating a private ride…" if code=="" else "Joining "+code+"…"
	game.lobby.message=""
	s.press(game,"host" if code=="" else "join")
	entering=false
	return true

func locked()->bool:
	if not live:return false
	var race=game.session.rally
	return race.playing and race.phase in [Round.OPEN,Round.COUNT,Round.LIVE]

func labels() -> Array:
	if not active:return ["Create private ride","Enter invite code"]
	if not live:return ["Cancel connection"]
	var r=game.session.rally
	var rows:=[r.action(game.session.room.you) if r.owner else "Open challenge", "Find a rider"]
	if r.owner==game.session.room.you:rows.append("Close challenge")
	rows.append("Leave ride")
	return rows

func drive_to(i:int):
	var s=game.session
	var others:Array=s.peers.keys()
	others.sort()
	if not others:
		status="Waiting for another rider"
		return
	var id:int=others[posmod(i,others.size())]
	var m=s.peers[id].model
	var point:Vector3=m.p-m.basis.z*7.+m.basis.x*4.
	if not game.inside_area(Vector2(point.x,point.z)):return
	s.unhook(game)
	s.discontinuity(game)
	game.riders[0].spawn(Vector2(point.x,point.z),atan2(m.basis.z.x,m.basis.z.z))
	status="Moved behind P%d"%(1+s.room.seats[id])

func stop(why:="Ride closed"):
	if not active:return
	if game.session is Ride:
		game.session.close(game)
		game.session=game.FriendRide.new()
	status=why
	active=false
	live=false
	entering=false
	if works:
		works.tag_flags.visible=false
		works.ring.visible=false
	if entered:
		game.launch()
		route.bind(game)
		route.reset()
		if works:works.sand=game.sand
		game.riders[0].spawn(route.STARTS[0])
		game.controls.slots[0]=game.menu_pad
		play.activity=-1
		play.install()
	entered=false

func tick(dt:float):
	if not active:return
	var s=game.session
	s.tick(game,dt)
	if game.session!=s or s.room.phase.is_empty():
		var why:String=s.room.reason if s.room.reason!="" else game.lobby.message
		stop(why if why!="" else "Disconnected")
		return
	if not s.playing:return
	if s.room.recovering:
		status="Reconnecting to "+s.room.invite
		pending_recovery=true
		return
	if pending_recovery:
		compatible.clear()
		syncs.clear()
		pending_recovery=false
		leader=0
		status="Reconnected"
	if not live:
		entered=true
		if game.world_seed!=0 or game.site!=0 or game.weather>1 or s.room.listed:
			stop("Use a private Copper Run code")
			return
		live=true
		status="Ride open"
		route.bind(game)
		route.reset()
		route.clean=false
		if works:
			works.sand=game.sand
			works.ring.visible=false
		play.activity=-1
		game.riders[0].spawn(route.STARTS[0]+Vector2(s.launch_offset.x*.71,s.launch_offset.y+3.))
		play.install()
		game.controls.slots[0]=game.menu_pad
	for id in compatible.keys():
		if not s.room.seats.has(id):
			compatible.erase(id)
			syncs.erase(id)
	route.outside=locked()
	var oldest:int=s.room.seats.keys().min()
	if leader!=oldest:
		leader=oldest
		route.follow_speed=-1.
	if works:works.tag_flags.visible=s.rally.owner!=0 and s.rally.kind==Round.TAG
	if game.status_time>0.:
		status=game.status
		game.status_time=maxf(0.,game.status_time-dt)

func change(chosen:int,delta:int)->bool:
	var s=game.session
	if not live:return false
	var r=s.rally
	if chosen==1:
		if not locked():drive_to(vehicle_key)
		return not locked() and not s.peers.is_empty()
	if chosen!=0:return false
	if not r.owner:
		event=posmod(event+delta,GROUPS.size())
		if delta!=0:return false
		r.kind=KINDS[event]
		r.start=MX.START if r.kind==Round.MOTO else MX.TAG_CENTER
		r.goal=MX.gate(1) if r.kind==Round.MOTO else r.start
		r.open(game)
	elif delta==0:
		r.press(game,"ok")
	return delta==0

func position(r):
	var seat:int=game.session.room.seats[game.session.room.you]
	var p:=MX.grid(seat)
	var yaw:=0.
	if r.kind==Round.TAG:
		var sector:=TAU*seat*.381966
		var away:=Vector2.from_angle(sector)
		p=MX.TAG_CENTER+away*24.
		yaw=atan2(-away.x,-away.y)
	game.session.unhook(game)
	game.session.epoch+=1
	game.session.arrival=.7
	game.clear_fall(0)
	game.riders[0].spawn(p,yaw)
	if game.cameras:game.cameras[0].initialized=false
	r.circuit.reset(p)
	route.sprint=false
	route.tagging=false
	route.outside=true
	play.activity=-1
	play.style=play.Events.Run.new()

func write(data:PackedByteArray,r):
	var room=game.session.room
	var v:Array=play.builds[play.car]
	data.encode_u32(216,MAGIC)
	data[220]=game.session.epoch & 255
	for i in 9:data[221+i]=v[i]
	data[230]=route.stage
	data.encode_float(231,route.clock)
	data.encode_float(235,route.truck_s)
	data[239]=r.circuit.passed
	data[283]=roundi(clampf(route.truck_speed,0.,10.)*20.)
	if r.owner!=room.you or r.kind!=Round.TAG:return
	var k:=0
	for id in r.roster:
		if k>=10:break
		data.encode_u16(240+k*4,id)
		data.encode_u16(242+k*4,roundi(clampf(r.roster[id],0.,60.)*1000.))
		k+=1
	data[280]=k
	data.encode_u16(281,roundi(r.extra.grace*1000.))

func read(id:int,data:PackedByteArray)->bool:
	if data.decode_u32(216)!=MAGIC:
		# A mismatched late join must never disconnect an existing group.
		var link=game.session.room
		if id<link.you and compatible.is_empty():
			link.stop("Different build. Use matching Copper Run games.")
		else:
			status="One rider needs the matching Copper Run build"
		return false
	var vals:=Array(data.slice(221,230))
	vals.append(0)
	if not Drives.valid_build(vals) or data[239]>MX.TOTAL:return false
	var room=game.session.room
	compatible[id]=true
	syncs[id]=[data[220],vals,data[239]]
	# Service stop progress is monotonic during a room. A late joiner can
	# restore the pump from any peer, even if the original rider left.
	if data[230]>route.stage and data[230]<=3:
		route.stage=data[230]
		if route.mill_time<0.:route.mill_time=route.clock
		route.progress=0.
	if id==room.seats.keys().min():
		var distance:=data.decode_float(235)
		var clock:=data.decode_float(231)
		if distance>=0. and distance<route.main_length and clock>=0. and clock<1.e7 and data[283]<=200:
			var diff:=wrapf(distance-route.truck_s,-route.main_length*.5,route.main_length*.5)
			var snap:bool=leader!=id or route.follow_speed<0. or absf(diff)>30.
			leader=id
			route.truck_s=fposmod(route.truck_s+(diff if snap else clampf(.23*diff,-.66,.66)),route.main_length)
			route.follow_speed=data[283]*.05
			if snap:route.truck_speed=route.follow_speed
	return true

func scoreboard(r,data:PackedByteArray):
	if data[280]>10:return
	var room=game.session.room
	r.extra.grace=clampf(data.decode_u16(281)*.001,0.,2.7)
	for i in data[280]:
		var id:=data.decode_u16(240+i*4)
		if not room.seats.has(id):continue
		var seconds:=minf(60.,data.decode_u16(242+i*4)*.001)
		if id==room.you:
			if not r.playing:continue
			r.score=seconds
		r.roster[id]=seconds
		r.seen[id]=0.

func score_tag(r,dt:float):
	var s=game.session
	var m=game.riders[0]
	if r.playing:
		var out:=Vector2(m.p.x,m.p.z)-MX.TAG_CENTER
		if out.length()>MX.TAG_RADIUS:
			var n:=out.normalized()
			m.spawn(MX.TAG_CENTER+n*(MX.TAG_RADIUS-3.),atan2(-n.x,-n.y))
			s.epoch+=1
			s.arrival=.36
			game.notify_user("Outside the ring")
	if r.owner!=s.room.you:return
	for id in r.roster:
		var b=r.extra.model(game,id)
		if not b or b.disabled>0. or id==r.extra.carrier:continue
		if Vector2(b.p.x,b.p.z).distance_to(MX.TAG_CENTER)<=MX.TAG_RADIUS:
			r.roster[id]=minf(60.,r.roster[id]+dt)
	r.score=r.roster.get(s.room.you,0.)
