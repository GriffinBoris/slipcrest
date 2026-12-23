extends SceneTree

static var spec = preload("res://tests/RideFixtures.cs").new()
static var CopperRunApi = load("res://src/delivery/CopperRun.cs")
const Game=preload("res://src/main.tscn")
const Lobby=preload("res://src/delivery/CopperRoom.cs")
const Drives=preload("res://src/delivery/FieldGames.cs")
const MX=preload("res://src/gameplay/BasinMx.cs")
var checks:=0
var bad:=0
var clients:=[]
var start:=0
var driving=0
var gas:=[1.,1.,0.,0.,0.,false]
func _initialize():
	start=Time.get_ticks_msec()
	go.call_deferred()

func check(ok:bool,msg:String):
	checks+=1
	if not ok:
		bad+=1
		printerr("FAIL ",msg)

func _process(dt):
	for c in clients:
		c.tick(dt)
	if Time.get_ticks_msec()-start>65000:
		printerr("FAIL timeout")
		quit(1)
	return false

func _physics_process(dt):
	for c in clients:
		if not c.live:continue
		var g=c.game
		var drive:Array=gas if driving==g.session.room.you else g.session.parked_input(g.riders[0])
		g.advance(dt,[drive])
		CopperRunApi.tick(c.route, g, dt)
	return false

func rider(code:="",index:=0):
	var g=Game.instantiate()
	g.demo=true
	root.add_child(g)
	g.set_process(false)
	g.room_endpoint="ws://127.0.0.1:18765/game-relay/v1"
	g.launch()
	var p=Drives.new()
	var c=Lobby.new()
	var job=CopperRunApi.create()
	CopperRunApi.attach(job, g)
	p.init(g,job,null)
	p.car=index
	p.builds[index][1]=5
	p.builds[index][2]=4
	p.install()
	c.setup(g,p,job,null)
	clients.append(c)
	check(c.start(code),"start")
	return c

func until(f:Callable,desc:String,limit:=6.) -> bool:
	var begin:=Time.get_ticks_msec()
	while Time.get_ticks_msec()-begin<limit*1000.:
		if f.call():
			check(true,desc)
			print("OK ",desc)
			return true
		await process_frame
	check(false,desc)
	for c in clients:print(c.status," active ",c.active," live ",c.live)
	return false

func leave(c):
	clients.erase(c)
	c.stop()
	c.game.garage()
	c.game.free()

func finish():
	while clients:leave(clients.back())
	print("COPPER ONLINE ",checks," checks, ",bad," failures")
	quit(int(bad>0))

func go():
	var a=rider("",6)
	if not await until(func():return a.live,"opened"):return finish()
	var room=a.game.session.room
	var code=room.invite
	check(code.length()==4,"four digits")
	var b=rider(code,0)
	if not await until(func():return b.live and a.compatible.size()==1 and b.compatible.size()==1,"handshake"):return finish()
	var sid=b.game.session.room.you
	var host=room.you
	var p=a.game.session
	var q=b.game.session
	if not await until(func():return q.peers.has(host) and q.peers[host].expedition and p.peers.has(sid) and p.peers[sid].setup_key.size()==10,"custom tuning"):return finish()
	check(absf(q.peers[host].model.mass-a.game.riders[0].mass)<.1,"Expedition mass")
	check(absf(q.peers[host].model.gearing-a.game.riders[0].gearing)<.0001,"gearing")
	var point:=Vector2(-211.,-245.)
	check(absf(a.game.sand.height(point.x,point.y)-b.game.sand.height(point.x,point.y))<.00001,"same graded surface")
	b.play.row=1
	b.play.edit(1)
	if not await until(func():return p.peers[sid].setup_key and p.peers[sid].setup_key[1]==6,"live retune"):return finish()
	check(absf(p.peers[sid].model.watts-b.game.riders[0].watts)<1.,"equal power")
	# Run the live drivetrain through the network, independently of the
	# shared base height. Read back a cut under the actual rear axle.
	driving=sid
	if not await until(func():return p.peers[sid].model.throttle>.4 and a.game.sand.shifted>.003,"rear tire cuts on the other client"):return finish()
	await create_timer(.62).timeout
	var cut:Vector3=b.game.riders[0].wheels[1].hit
	driving=0
	await create_timer(.35).timeout
	var d1:float=a.game.sand.offset(cut.x,cut.z)
	var d2:float=b.game.sand.offset(cut.x,cut.z)
	print("Shared tire cut ",d1," m, ",d2," m")
	check(maxf(d1,d2)<-.02 and absf(d1-d2)<.035,"same rut under rear tire")
	gas=[1.,0.,0.,0.,0.,false]
	driving=sid
	if not await until(func():return p.peers[sid].model.v.length()>3.,"remote rider launches"):return finish()
	var moving=p.peers[sid]
	var coupled:=true
	var observed:=0
	for tick in 48:
		await physics_frame
		for j in moving.model.wheels.size():
			var wheel=moving.model.wheels[j]
			if not wheel.contact:continue
			observed+=1
			var nozzle:Vector3=moving.model.p+moving.model.basis*moving.anchors[j]
			coupled=coupled and nozzle.distance_to(wheel.hit)<.003
	check(observed>0 and coupled,"remote spray follows smoothed contacts")
	driving=0
	a.route.stage=1
	if not await until(func():return b.route.stage==1 and b.route.mill_time>=0.,"shared pump"):return finish()
	a.change(0,0)
	if not await until(func():return q.rally.owner==host,"tag invitation"):return finish()
	b.change(0,0)
	if not await until(func():return p.rally.roster.size()==2,"two ready"):return finish()
	a.change(0,0)
	if not await until(func():return q.rally.phase==spec.RallyLive and q.rally.extra.carrier==host,"countdown and first carrier"):return finish()
	var c=rider(code,1)
	if not await until(func():return c.live and c.game.session.rally.phase==spec.RallyLive,"late spectator"):return finish()
	check(not c.game.session.rally.playing and not p.rally.roster.has(c.game.session.room.you),"spectator cannot enter live game")
	if not await until(func():return p.rally.extra.grace<=0.,"shield expires"):return finish()
	var target:Vector3=a.game.riders[0].p
	b.game.riders[0].spawn(Vector2(target.x+2.4,target.z))
	q.epoch+=1
	if not await until(func():return p.rally.extra.carrier==sid and q.rally.extra.carrier==sid and c.game.session.rally.extra.carrier==sid,"three clients agree on tag"):return finish()
	check(absf(p.rally.roster[sid]-q.rally.score)<.3,"shared time free")
	leave(b)
	if not await until(func():return p.rally.extra.carrier==host and p.rally.roster.size()==1,"departing carrier removed"):return finish()
	a.change(0,0)
	if not await until(func():return c.game.session.rally.phase==spec.RallyResults,"results"):return finish()
	p.rally.clear()
	if not await until(func():return c.game.session.rally.owner==0,"return to free ride"):return finish()
	a.event=1
	a.change(0,0)
	var r=c.game.session.rally
	if not await until(func():return r.kind==spec.RallyMoto and r.owner==host,"MX invitation"):return finish()
	c.change(0,0)
	if not await until(func():return p.rally.roster.size()==2,"MX ready"):return finish()
	check(a.game.riders[0].p.distance_to(c.game.riders[0].p)>4.,"separate lane assignments")
	a.change(0,0)
	if not await until(func():return r.phase==spec.RallyLive and p.rally.phase==spec.RallyLive,"MX start"):return finish()
	check(absf(p.rally.elapsed-r.elapsed)<.32,"start clock")
	leave(a)
	if not await until(func():return r.owner==0 and c.live,"organizer exit keeps ride open"):return finish()
	finish()
