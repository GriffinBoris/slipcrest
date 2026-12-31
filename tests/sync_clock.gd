extends "res://tests/sync_room.gd"

func sky(g) -> float:
	return g.sand.clock+g.sand.sky_offset


func slow_entry():
	var a=rider(2,3,CORNER)
	var b=rider(3,3,CORNER)
	var games:=[a,b]
	var link:=Link.new(120,2,6035)
	link.continuous=true
	link.stall=false
	var cell:=CELL+Vector2i(7,-7)
	var change:=0.
	for t in 1750:
		if t==120:
			expect(not spec.CanEnter(a.sand),"wait briefly for a missing clock")
		if t==200:
			expect(spec.CanEnter(a.sand) and spec.CanEnter(b.sand),"load without the first rider")
		if t==760:
			a.sand.add(cell,-.28,.66,false)
		if t==960:
			expect(spec.ClockSource(a.sand)==2 and spec.ClockSource(b.sand)==2,"remaining riders share a source")
			games.append(rider(1,3,CORNER))
		if t==1200:
			expect(absf(games[2].sand.pixel(cell.x,cell.y)+.28)<.02,"slow loader receives pre-entry track")
			games[2].sand.add(cell,-.13,.6,false)
		var before:=sky(a)
		travel(link,games,t)
		for i in games.size():
			if tick(games[i]):
				broadcast(link,games,i,t)
		change=maxf(change,absf(sky(a)-before-DT))
	var spread_ms:=absf(sky(a)-sky(games[2]))*1000.
	print("  delayed seat 1 clock ms ",spread_ms," existing rider slew ms ",1000.*change)
	expect(spread_ms<50 and change<=.000401,"slow first rider adopts the ongoing sky under cover")
	expect(absf(a.sand.pixel(cell.x,cell.y)+.41)<.02,"later edit wins despite a younger local clock")
	for g in games:
		g.free()


func stall_and_leave():
	var games:=[rider(1,3,CORNER),rider(2,3,CORNER),rider(3,3,CORNER)]
	var link:=Link.new(120,2,768)
	link.continuous=true
	link.stall=false
	var peak:=0.
	var cell:=CELL+Vector2i(4,4)
	for t in 10000:
		# Freeze the first client's simulation, including its input queue.
		var frozen:=t>=300 and t<660
		if t==645:
			expect(spec.ClockSource(games[2].sand)==2,"silent leader replaced")
		if t==685:
			games[1].sand.add(cell,-.21,.52,false)
		if t==1200:
			var owner:float=games[0].sand.pixel(cell.x,cell.y)
			var observer:float=games[2].sand.pixel(cell.x,cell.y)
			print("  resumed cut ",owner," observer ",observer)
			expect(owner<-.30 and absf(observer-owner)<.02,"revision order survives clock recovery")
		if t==900:
			games[0].sand.add(cell,-.12,.52,false)
		var before:=sky(games[0])
		if frozen:
			for msg in link.queue.get(t,[]):
				if msg[2]!=0:
					games[msg[2]].session._frame(games[msg[2]],msg[1])
			link.queue.erase(t)
		else:
			travel(link,games,t)
		for i in range(1 if frozen else 0,3):
			if tick(games[i]):
				broadcast(link,games,i,t)
		if t>=660:
			peak=maxf(peak,absf(sky(games[0])-before-DT))
	var error:=absf(sky(games[0])-sky(games[1]))
	print("  suspended leader recovered ms ",1000.*error," peak slew ms ",1000.*peak)
	expect(error<.05 and peak<.000401,"resume without stepping the displayed clock")
	for g in [games[0],games[2]]:
		g.session.room.seats.erase(2)
		spec.RefreshRoster(g.session)
		tick(g)
		expect(spec.ClockSource(g.sand)==3,"oldest active rider takes over after departure")
	for g in games:
		g.free()


func late_echo():
	var games:=[rider(1,2,CORNER),rider(2,2,CORNER)]
	var link:=Link.new(120,2,876)
	link.continuous=true
	link.stall=false
	games[0].sand.clock=.22
	var peak:=0.
	for t in 1600:
		var before:=sky(games[1])
		travel(link,games,t)
		for i in 2:
			if tick(games[i]) and t>850:
				broadcast(link,games,i,t)
		if t==820:
			expect(spec.CanEnter(games[1].sand),"slow network cannot cancel loading")
		peak=maxf(peak,absf(sky(games[1])-before-DT))
	print("  late echo ms ",absf(sky(games[0])-sky(games[1]))*1000.," peak slew ms ",1000.*peak)
	expect(peak<.000401 and absf(sky(games[0])-sky(games[1]))<.05,"first echo after visibility slews")
	for g in games:
		g.free()


func rejoin():
	var a = rider(1, 2, CORNER)
	var b = rider(2, 2, CORNER)
	a.sand.clock = 1470.
	var games := [a,b]
	var link := Link.new(40, 0, 13)
	link.continuous = true
	link.stall = false
	var cell := CELL + Vector2i(7,-7)
	var peak := 0.
	for t in 1000:
		if t == 300:
			b.sand.add(cell,-.25,.65,false)
		if t == 400:
			expect(absf(b.sand.sky_offset - 1470.) < .1, "clock locked before reconnect")
			var room = b.session.room
			room.recovering = true
			room.phase = "retry"
			room.retry_at = Time.get_ticks_msec() + 5000
			b.session.tick(b,DT)
			room.phase = "riding"
			room.recovering = false
			room.rejoined = true
			room.you = 3
			for g in games:
				g.session.room.seats = {1:0,3:1}
				g.session.room.phase = "riding"
				g.session.tick(g,DT)
		travel(link,games,t)
		for i in 2:
			if tick(games[i]) and (i == 0 or t < 300 or t >= 400):
				broadcast(link,games,i,t)
		if t >= 400:
			peak = maxf(peak,absf(b.sand.sky_offset - 1470.))
	expect(peak < .1, "rejoin keeps the displayed tide and weather")
	expect(absf(a.sand.pixel(cell.x,cell.y)+.25) < .02, "new seat advertises earlier settled tracks")
	for g in games:
		g.free()


func run():
	rejoin()
	slow_entry()
	stall_and_leave()
	late_echo()
	print("Sync clock: %d checks, %d failures"%[checks,failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self,1 if failures else 0)
