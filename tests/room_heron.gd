extends SceneTree
# Optional integration check. Run through tools/check-copper-rooms with the
# loopback relay that accepts the Heron Wash drop. Never visit a public room.
const Game = preload("res://src/main.tscn")
const Drive = preload("res://tests/fixtures/HeronDriver.gd")
const DT := 1./120.
const IDLE := [0.,0.,0.,0.,0.,false]
var spec = preload("res://tests/RideFixtures.cs").new()
var clients:=[]
var checks:=0
var failed:=0
var due:=0

func pace():
	var now:=Time.get_ticks_usec()
	due=maxi(due+8334,now)
	OS.delay_usec(due-now)

func _initialize():
	run.call_deferred()

func expect(value: bool, message: String):
	checks+=1
	if not value:
		failed+=1
		printerr("FAIL ",message)

func player(kind: int):
	var g=Game.instantiate()
	g.demo=true
	g.store_path="res://build/heron-room-%d.cfg"%clients.size()
	root.add_child(g)
	g.selection[0]=kind
	g.room_endpoint="ws://127.0.0.1:18765/game-relay/v1"
	g.site=14
	g.cursor=g.rows().find("Ride with friend")
	g.press(-2,"ok")
	clients.append(g)
	return g

func join(g, code: String):
	g.press(-2,"down")
	g.press(-2,"ok")
	for digit in code:
		g.lobby.digit(int(digit))
	g.press(-2,"ok")

func wait_for(predicate: Callable, advance:=false) -> bool:
	for i in 840:
		pace()
		if predicate.call(): return true
		if advance:
			for g in clients:
				if g.session.playing: g.advance(DT,[IDLE])
		await process_frame
	return false

func menu(g, label: String, previous:=false):
	g.pause_ride()
	g.cursor=g.rows().find(label)
	expect(g.cursor>=0,"menu offers "+label)
	if g.cursor<0: return
	if previous:
		g.press(-2,"left")
		expect(g.session.rally.kind==spec.RallyHeron and g.value(label)=="Heron Fork","challenge picker")
	g.press(-2,"ok")

func finish():
	for g in clients:
		g.garage()
		g.free()
	await create_timer(.35).timeout
	print("Heron room: %d checks, %d failures"%[checks,failed])
	quit(1 if failed else 0)

func run():
	var host=player(2)
	host.press(-2,"ok")
	expect(await wait_for(func(): return host.session.playing),"host at the wash")
	if failed: return await finish()
	var guest=player(4)
	var code:String=host.session.room.invite
	join(guest,code)
	expect(await wait_for(func(): return guest.session.playing),"guest connected")
	if failed: return await finish()
	var a=host.session.rally
	var b=guest.session.rally
	menu(host,"Challenge",true)
	expect(a.kind==spec.RallyHeron and a.phase==spec.RallyOpen and a.held(),"grid open without marking")
	if failed: return await finish()
	expect(await wait_for(func(): return b.owner==host.session.room.you,true),"invitation")
	menu(guest,"Join challenge")
	expect(await wait_for(func(): return a.roster.size()==2,true),"two entries")
	if failed: return await finish()
	expect(b.held() and guest.riders[0].p.distance_to(host.riders[0].p)>=4.4,"distinct starting slots")
	menu(host,"Start challenge")
	expect(await wait_for(func(): return b.phase==spec.RallyCount,true),"countdown on both")
	var late
	var current:int=a.serial
	var last:=0
	var resets:=0
	for step in 2800:
		pace()
		host.advance(DT,[Drive.control(host.riders[0],false)])
		guest.advance(DT,[Drive.control(guest.riders[0],true)])
		if not late and a.run.Fork.Next>=1:
			late=player(1)
			join(late,code)
		if late and late.session.playing:
			late.advance(DT,[IDLE])
		if a.run.Fork.Next<last or a.serial!=current: resets+=1
		last=a.run.Fork.Next
		await process_frame
		if a.phase==spec.RallyResults and b.phase==spec.RallyResults: break
		if not host.session.playing or not guest.session.playing:
			print("  lost contact at ",step," ",host.status," / ",guest.status)
			break
		if step%480==0:
			print("  tick ",step," gates ",last," / ",b.run.Fork.Next," clock ",a.elapsed," / ",b.elapsed)
	print("  lines ",a.run.Fork.Label," / ",b.run.Fork.Label," times ",a.score," / ",b.score," standings ",a.roster)
	expect(a.run.Fork.Line==1 and b.run.Fork.Line==2,"independent lines")
	expect(a.phase==spec.RallyResults and b.phase==spec.RallyResults and a.score>0. and b.score>0.,"both finish")
	expect(late and late.session.playing and late.session.rally.serial==current and not late.session.rally.playing,"late join follows as spectator")
	expect(resets==0 and a.roster.size()==2 and b.roster.size()==2,"race survives late join")
	expect(a.standings()==b.standings(),"matching results")
	if not failed:
		menu(host,"Rematch")
		expect(await wait_for(func(): return b.phase==spec.RallyOpen and b.serial!=current,true),"rematch invitation")
		expect(a.run.Fork.Next==0 and b.run.Fork.Line==0 and a.roster.size()==1,"fresh grid and empty splits")
		if failed: return await finish()
		menu(guest,"Join challenge")
		expect(await wait_for(func(): return a.roster.size()==2,true),"both riders re-enroll")
		if failed: return await finish()
		menu(host,"Start challenge")
		for step in 1500:
			pace()
			host.advance(DT,[Drive.control(host.riders[0],true)])
			guest.advance(DT,[Drive.control(guest.riders[0],false)])
			late.advance(DT,[IDLE])
			await process_frame
			if b.run.Fork.Next>=2: break
		expect(b.run.Fork.Line==1 and b.run.Fork.Next==2,"new round allows switching to the ford")
		var elapsed:float=b.elapsed
		var before:int=a.run.Fork.Next
		guest.recover(0)
		var m=guest.riders[0]
		# Spawn sets the center of mass above the slot along the terrain normal.
		var slot:Vector3=m.p-m.basis.y*m.com
		expect(b.run.Fork.Next==0 and b.run.Fork.Line==0 and Vector2(slot.x,slot.z).distance_to(
			spec.WashCenter + Vector2(-18.5,-102))<.002,"room recovery returns to the rider's original grid slot")
		expect(b.playing and b.elapsed==elapsed and b.owner==host.session.room.you and b.score==0.,
			"room recovery keeps the running clock and entry")
		expect(await wait_for(func(): return b.elapsed>=elapsed+.4,true) and a.roster.size()==2
			and a.run.Fork.Next>=before and a.run.Fork.Line==2,"recovery does not interrupt other riders")
	await finish()
