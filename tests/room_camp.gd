extends SceneTree

static var spec = preload("res://tests/RideFixtures.cs").new()
# Loopback-only two-client acceptance test. Explicitly pace simulated
# inputs, including reconnect waits, to respect the real relay limits.
const Game = preload("res://src/main.tscn")
const link := "ws://127.0.0.1:18765/game-relay/v1"
const DT := 1.0/120.
const TEST := "res://build/room-integration-"
var due := 0
var checks := 0


func pace():
	var now := Time.get_ticks_usec()
	due = maxi(due+8334,now)
	OS.delay_usec(due-now)

var errors := 0
func _initialize():
	run.call_deferred()


func check(value: bool,text: String):
	checks += 1
	if not value:
		printerr("FAIL ",text)
		errors += 1
	else:
		print("PASS ",text)


func player(n):
	var g = Game.instantiate()
	g.demo=true
	g.store_path=TEST+str(n)+".cfg"
	root.add_child(g)
	g.selection[0]=4
	g.room_endpoint=link
	g.site=14 if OS.get_environment("SLIPCREST_TEST_WASH")=="1" else spec.RideGameParkStart+5
	g.weather=5
	g.cursor = g.rows().find("Ride with friend")
	g.press(-2,"ok")
	return g


func wait_until(ok: Callable):
	for i in 960:
		pace()
		if ok.call():
			return true
		await process_frame
	return false


func join(g,code):
	g.press(-2,"down")
	g.press(-2,"ok")
	for d in code:
		g.lobby.digit(int(d))
	g.press(-2,"ok")


func save(g):
	g.pause_ride()
	g.cursor=g.rows().find("Save camp")
	g.press(-2,"ok")


func run():
	var a=player(1)
	a.press(-2,"ok")
	check(await wait_until(func(): return a.session.playing),"create unlisted ride")
	var code: String=a.session.room.invite
	var base: Vector2=a.session.origin
	var b=player(2)
	join(b,code)
	check(await wait_until(func(): return b.session.playing),"friend joined")
	if a.site==14:
		a.riders[0].spawn(Vector2(12868.,231.))
		a.session.discontinuity(a)
		b.riders[0].spawn(Vector2(12860.,231.))
		b.session.discontinuity(b)
	var stamp := Time.get_ticks_msec()
	var error := 0.
	var high := 0.
	for step in 220:
		pace()
		a.advance(DT,[[1.,1.,0.,0.,0.,false]])
		b.advance(DT,[[0.,0.,0.,0.,0.,false]])
		if a.site==14:
			var tire:Vector3=a.riders[0].wheels[-1].hit
			var gap:=absf(a.sand.offset(tire.x,tire.z)-b.sand.offset(tire.x,tire.z))
			error+=gap
			high=maxf(high,gap)
		await process_frame
	print("220 frames in ms ", Time.get_ticks_msec()-stamp)
	var p: Vector3=a.riders[0].wheels[-1].hit
	var depth: float=a.sand.offset(p.x,p.z)
	print("Cut under power ",depth," m, mirrored ",b.sand.offset(p.x,p.z))
	check(depth<-.06,"cut real pit under power")
	if a.site==14:
		print("Live cut mean/peak %.1f/%.1f mm"%[error*1000./220.,high*1000.])
		check(error/220.<.060,"active wet cut stays close throughout the burnout")
		# Measure the same spot after the last tire stroke clears the network.
		# Moving off the cut avoids pinning the surface under an idle wheel.
		a.riders[0].spawn(Vector2(p.x+8.,p.z+2.))
		a.session.discontinuity(a)
		for step in 240:
			pace()
			a.advance(DT,[[0.,0.,0.,0.,0.,false]])
			b.advance(DT,[[0.,0.,0.,0.,0.,false]])
			await process_frame
		depth = a.sand.offset(p.x,p.z)
		var remote_depth:float = b.sand.offset(p.x,p.z)
		print("Settled cut ",depth," m, mirrored ",remote_depth)
		check(depth<-.06 and absf(depth-remote_depth)<.05,"settled wet bed within two inches")
	var current: float=a.sand.clock
	save(a)
	check(a.status.contains("Camp saved"),"save from the ride menu")
	a.garage()
	b.garage()
	a.free()
	b.free()
	await process_frame
	a=player(1)
	check(a.lobby.has_camp,"fresh game detects saved camp")
	a.press(-2,"up")
	check(a.lobby.choice==4,"camp is reachable with controller")
	a.press(-2,"ok")
	check(await wait_until(func(): return a.session.playing),"resume with new invite")
	check(a.session.camp.reopen and a.session.origin==base and a.sand.clock==current,"seed, clock and drop restored")
	check(absf(a.sand.offset(p.x,p.z)-depth)<.001,"full rut restored at the host")
	b=player(2)
	join(b,a.session.room.invite)
	check(await wait_until(func(): return b.session.playing),"fresh friend joined restored room")
	var replicated:=0.
	stamp=Time.get_ticks_msec()
	for i in 650:
		pace()
		if not a.session.playing or not b.session.playing:
			printerr("Disconnect ",i," in ms ",Time.get_ticks_msec()-stamp," ",a.status," / ",b.status)
			quit(1)
			return
		a.advance(DT,[[0.,0.,0.,0.,0.,false]])
		b.advance(DT,[[0.,0.,0.,0.,0.,false]])
		await process_frame
		replicated = minf(replicated,b.sand.offset(p.x,p.z))
	print("Received ",b.session.camp.saved.size()," old patches, depth ",replicated)
	check(replicated<-.025,"guest receives a physical pit")
	check(absf(replicated-depth)<.05,"restored pit within two inches")
	var m = b.riders[0]
	m.spawn(Vector2(p.x-.81,p.z-8.))
	b.session.discontinuity(b)
	var lowest := 0.
	for i in 230:
		pace()
		a.advance(DT,[[.0,.0,.0,0.,0.,false]])
		b.advance(DT,[[.54,0.,0.,0.,0.,false]])
		await process_frame
		for w in m.wheels:
			if w.contact:
				lowest=minf(lowest,b.sand.offset(w.hit.x,w.hit.z))
	print("Lowest contact ",lowest," m. Speed ",m.speed()*.621," mph")
	check(lowest<-.02 and m.v.is_finite(),"guest wheels contact deformable surface")
	var before: int = b.session.room.you
	check(b.session.room.interrupt(),"interrupt guest")
	var start_rejoin := Time.get_ticks_msec()
	for z in 600:
		pace()
		await process_frame
		if b.session.room.phase=="riding" and not b.session.room.recovering:
			break
	print("Reconnect ",before," now ",b.session.room.you," phase ",b.session.room.phase," in ",Time.get_ticks_msec()-start_rejoin," ms")
	check(b.session.room.phase=="riding" and not b.session.room.recovering,"automatic rejoin")
	check(a.session.playing and b.session.playing and b.riders[0]==m and b.session.room.invite==a.session.room.invite,"rejoin keeps vehicle and ride")
	for g in [a,b]:
		g.garage()
		g.free()
	# Allow queued frees from the last client to drain before engine teardown.
	await create_timer(.3).timeout
	print("Checkpoint integration: ",checks," checks, ",errors," failures")
	quit(1 if errors else 0)
