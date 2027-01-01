extends "res://tests/sync_link.gd"

# All clocks, delivery times and contact positions are synthetic. The ground is
# deep dune sand, from the corner of a tile.
const CORNER := Vector2(1375.,-740.)
const CELL := Vector2i(35200,-18944)
# Level black sand, west and south of the centre. A slip face would fill the cut again.
# One metre east and four south of a tile corner the wheels cut two tiles at once.
const ASH := Vector2(-1324.,1264.)

func rider(id: int, count: int, at: Vector2):
	var g = make_player(5)
	g.session = Group.new()
	var link = g.session.room
	link.hosting = true
	link.you = id
	for seat in count:
		link.seats[seat+1] = seat
	link.prepare_world(g.session.profile(g),0,5)
	g.session.begin(g)
	g.riders[0].spawn(at)
	return g


func packet(g) -> PackedByteArray:
	return PackedByteArray([g.session.room.you,0])+g.session.frame(g.riders[0])


func tick(g):
	g.sand.drain_contacts(g.riders[0].p)
	g.sand.settle(DT)
	return g.sand.collect()


func travel(link: Link, games: Array, t: int):
	for msg in link.queue.get(t,[]):
		var g = games[msg[2]]
		g.session._frame(g,msg[1])
	link.queue.erase(t)


func broadcast(link: Link, games: Array, i: int, t: int) -> int:
	var wire := packet(games[i])
	for j in games.size():
		if i != j:
			link.send(t,str(i),wire,j)
	return wire.size()-2


func gap(games: Array, center: Vector2i) -> Vector2:
	var error := Vector2.ZERO
	for i in range(1,games.size()):
		error = error.max(spec.SurfaceError(games[0].sand,games[i].sand,center,80))
	return error


func crossing(ms: int, loss: int, at: Vector2):
	var games := [rider(1,3,at),rider(2,3,at)]
	var link := Link.new(ms,loss,ms)
	link.continuous = true
	var center := Vector2i((at/spec.SandPitch).round())
	var deadline := 240 if ms == 120 else 600
	# Join well after both sets of cuts, without retained relay history.
	var join := 840
	for t in join+deadline:
		if t==join:
			games.append(rider(3,3,at))
		travel(link,games,t)
		for i in games.size():
			var g = games[i]
			if t >= 520 and t < 600:
				var axis := Vector3.RIGHT if i == 0 else Vector3.BACK
				var p := Vector3(at.x,0,at.y)+axis*((t-560)*.055)
				g.sand.imprint(p,p-axis*.055,.27,1.+i*.45,2.,DT)
			if t == 599:
				g.sand.add(center,-.15 if i==0 else -.29,.7,false)
			if tick(g):
				broadcast(link,games,i,t)
		if t==599+deadline:
			var error := gap(games.slice(0,2),center)
			print("  crossing ",ms," ms ",error)
			expect(error.x<=.020 and error.y<=.1,"both crossing paths converge")
		if t==join+deadline-1:
			var error := gap(games,center)
			print("  late ",ms," ms ",error)
			expect(error.x<=.020 and error.y<=.1,"late entry restores whole squares")
			expect(games[2].sand.pixel(center.x,center.y)<-.12,"late rider sees a real cut")
	for g in games:
		g.sand.storm=true
	for t in range(join+deadline,join+3600+2*deadline):
		travel(link,games,t)
		for i in games.size():
			if t==join+deadline+3600:
				games[i].sand.resume_wind()
			if tick(games[i]):
				broadcast(link,games,i,t)
	var stable := gap(games,center)
	expect(stable.x<=.020 and stable.y<=.1,"writers publish storm erosion across settled edges")
	for g in games:
		g.free()


# Fill the rotation with old tracks, then lose every early offer of one new rut.
func burst():
	var games:=[rider(1,3,CORNER),rider(2,3,CORNER),rider(3,3,CORNER)]
	var link:=Link.new(120,0,33)
	link.stall=false
	var writer=games[0].sand
	var observer=games[1].sand
	for y in 24:
		for x in 32:
			writer.add(CELL+Vector2i(x+1,y+1)*16,-.08,.5,false)
	var cut:=2400
	var received:=-1
	var other:=-1
	for t in cut+240:
		travel(link,games,t)
		if t==cut:
			writer.add(CELL,-.24,.5,false)
		if tick(games[0]):
			var frame:=packet(games[0])
			if t<cut or t>=cut+64:
				link.send(t,"writer",frame,1)
			link.send(t,"writer",frame,2)
		for i in [1,2]:
			if tick(games[i]):
				broadcast(link,games,i,t)
		if t>=cut and other<0 and absf(games[2].sand.pixel(CELL.x,CELL.y)+.24)<.020:
			other=t-cut
		if t>=cut and received<0 and absf(observer.pixel(CELL.x,CELL.y)+.24)<.020 and absf(observer.packed(CORNER.x,CORNER.y)-.5)<.1:
			received=t-cut
	print("  64-tick blackout, new rut received after ",received," ticks")
	expect(received>=64,"new rut survives loss of every early offer")
	expect(other>=0 and other<received,"the other observer already got a reply")
	for g in games:
		g.free()


func watching():
	var games := [rider(1,2,CORNER),rider(2,2,CORNER+Vector2(450.,0.))]
	var link := Link.new(120,2,121)
	var cell := CELL+Vector2i(48,24)
	games[0].sand.add(cell,-.23,.5,false)
	# The track has aged out of the initial broadcast by the time we watch.
	for t in 1080:
		travel(link,games,t)
		if t==840:
			expect(games[1].sand.pixel(cell.x,cell.y)==0.,"skip a distant quiet track")
			games[1].session.watching=1
		for i in 2:
			if tick(games[i]):
				broadcast(link,games,i,t)
	expect(absf(games[1].sand.pixel(cell.x,cell.y)+.23)<.020,"watching the writer restores a distant track")
	for g in games:
		g.free()


func long_ride():
	var games := [rider(1,2,CORNER),rider(2,2,CORNER)]
	games[0].sand.clock = 1470.
	var link := Link.new(250,5,4891)
	link.continuous = true
	var worst := 0.
	var slew := 0.
	for t in 88000:
		var before:float=games[1].sand.sky_offset
		var ready:bool=spec.ClockReady(games[1].sand)
		travel(link,games,t)
		games[1].sand.clock+=DT*.00015
		for i in 2:
			if tick(games[i]):
				broadcast(link,games,i,t)
		if ready:
			worst=maxf(worst,absf(games[0].sand.clock-games[1].sand.clock-games[1].sand.sky_offset))
			slew=maxf(slew,absf(games[1].sand.sky_offset-before))
	print("  88,000 ticks, worst clock ms ",1000.*worst," max correction ms ",1000.*slew)
	expect(spec.ClockReady(games[1].sand) and worst<.05,"absolute time over another full period")
	expect(slew<=.000401,"clock slews after lock")
	expect(games[0].sand.air_at(Vector3.ZERO).distance_to(games[1].sand.air_at(Vector3.ZERO))<.2,"steady wind agrees after two previous cycles")
	for g in games:
		g.free()


func spread(games: Array) -> float:
	var low:float=games[0].sand.clock
	var high:=low
	for g in games:
		if not spec.ClockReady(g.sand):
			continue
		var time:float=g.sand.clock+g.sand.sky_offset
		low=minf(low,time)
		high=maxf(high,time)
	return high-low


func ten(ms: int, loss: int, stall: bool):
	var games := []
	var link := Link.new(ms,loss,4761)
	link.continuous = true
	link.stall = stall
	var bytes := PackedInt32Array()
	bytes.resize(10)
	var max_frame := 0
	var skew:=0.
	for i in 10:
		var g = rider(i+1,10,CORNER+Vector2(i*3,0))
		g.sand.peer_count=9
		var m=g.riders[0]
		m.physics.Mud=.67
		m.physics.Rinse=.24
		m.physics.Damp=.72
		m.physics.Soak=1.11
		m.physics.Tide=.76
		m.physics.Dust=.57
		m.physics.Damage=.82
		m.physics.Limp=true
		m.wheels[0].bend=.86
		m.wheels[0].failure=true
		games.append(g)
	for t in 120:
		travel(link,games,t)
		skew=maxf(skew,spread(games))
		for i in 10:
			var g=games[i]
			for wheel in 4:
				# A few millimetres decide whether the last grain is sent: not the truck's place, a fixed one.
				var p:=Vector3(CORNER.x+i*3+(wheel%2)*1.4-.7,g.riders[0].p.y,CORNER.y+(wheel/2)*2.+t*.045)
				g.sand.imprint(p,p-Vector3.BACK*.045,.23,1.,1.,DT)
			if tick(g):
				var size:=broadcast(link,games,i,t)
				max_frame=maxi(max_frame,size)
				bytes[i]+=size
			if t%29==0:
				bytes[i]+=g.session.rally.packet(g).size()
	var agrees:=true
	var pairs:=0
	var total:=0
	for i in 10:
		var g=games[i]
		total+=bytes[i]
		for peer in g.session.peers.values():
			pairs+=1
			var m=peer.model
			var body=m.physics
			agrees=agrees and absf(body.Mud-.67)<.01 and absf(body.Rinse-.24)<.01 and absf(body.Damp-.72)<.01
			agrees=agrees and absf(body.Tide-.76)<.04 and absf(body.Soak-1.11)<.04 and absf(body.Dust-.57)<.01
			agrees=agrees and absf(body.Damage-.82)<.01 and body.Limp and absf(m.wheels[0].bend-.86)<.01 and m.wheels[0].failure
			agrees=agrees and absf(absf(m.wheels[0].steer-body.Steer)-.042*.86)<.001
	var error:=Vector2.ZERO
	for t in range(120,720 if ms==250 else 360):
		travel(link,games,t)
		skew=maxf(skew,spread(games))
		for i in 10:
			if tick(games[i]):
				broadcast(link,games,i,t)
	for i in 10:
		for j in 10:
			if i!=j:
				for along in [1.,3.5,6.]:
					var center:=Vector2i(((CORNER+Vector2(i*3,along))/spec.SandPitch).round())
					error=error.max(spec.SurfaceError(games[i].sand,games[j].sand,center,34))
	print("  ten trail error ",ms," ms ",error," worst clock spread ms ",skew*1000.)
	expect(skew<.05 and games.all(func(g):return spec.ClockReady(g.sand)),"all ten clocks agree after lock")
	for g in games:
		g.free()
	# The relay prepends the sender ID to each pose and beacon.
	var relayed:=9*(total+2*10*(30+5))
	print("  ten riders, bytes ",bytes," upstream ",total," relay payload ",relayed," largest frame ",max_frame)
	expect(error.x<=.020 and error.y<=.1,"ten simultaneous tracks by deadline")
	expect(pairs==90 and agrees,"all 90 peer appearances after one second")
	expect(max_frame<=940 and total<=10*(30*940+5*450),"room byte envelope")


func run():
	# A few grains from a crossing can reach the other wheel's square late.
	crossing(120,0,ASH)
	crossing(120,2,CORNER)
	crossing(250,5,ASH)
	burst()
	watching()
	ten(120,2,false)
	ten(250,5,true)
	long_ride()
	print("Sync room: %d checks, %d failures"%[checks,failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self,1 if failures else 0)
