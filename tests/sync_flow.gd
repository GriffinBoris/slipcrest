extends "res://tests/sync_room.gd"

func shape(s, at: Vector2, kind: String):
	var center := Vector2i((at/spec.SandPitch).round())
	match kind:
		"wheel":
			var p:=Vector3(at.x,0.,at.y)
			s.imprint(p,p-Vector3(.1,0.,0.),.23,1.,12.,DT,0.,.34,0.,Vector2.DOWN,0.,12.,.88,0.,1.,.11)
		"pit":
			for y in range(-6,7):
				for x in range(-6,7):
					s.add(center+Vector2i(x,y),-.6,0.,true)
		"face":
			for y in range(-72,73):
				for x in range(-6,7):
					s.add(center+Vector2i(x,y),(.55-.085*abs(x))*(1.-abs(y)/90.),0.,true)
		"bank":
			for y in range(-12,13):
				for x in range(-3,4):
					s.add(center+Vector2i(x,y),.86,.0,true)
		"undercut":
			for y in range(-9,10):
				for x in range(-6,2):
					s.add(center+Vector2i(x,y),-.52,0.,true)
			s.peel_bank(at,Vector2.LEFT,.25,1.)
		"grain":
			s.in_flight.Launch(Vector3(at.x,s.height(at.x,at.y)+1.,at.y),Vector3(2.,-1.,0.),.5,Vector2.ZERO,s.clock,0.,.5)
			s.tossed+=.5
		"swash":
			for x in range(-5,6):
				s.add(center+Vector2i(x,0),.18,0.,false)
		"wind":
			for y in range(-8,9):
				for x in range(-8,9):
					s.add(center+Vector2i(x,y),.28,0.,false)
			s.storm=true


func measure(s, center: Vector2i) -> Vector3:
	var low:=0.
	var high:=0.
	var slope:=0.
	for y in range(-18,19):
		for x in range(-18,19):
			var h:float=s.pixel(center.x+x,center.y+y)
			low=minf(low,h)
			high=maxf(high,h)
			slope=maxf(slope,absf(h-s.pixel(center.x+x+1,center.y+y)))
	return Vector3(low,high,slope)


func compare(kind: String, at: Vector2, ms: int, loss: int, revisit := false):
	var solo = make_player(5)
	var one = rider(1,1,at)
	var games := [rider(1,2,at),rider(2,2,at)]
	var link := Link.new(ms,loss,711)
	link.stall=false
	link.continuous=true
	var center := Vector2i((at/spec.SandPitch).round())
	var deadline := 240 if ms==120 else 600
	for g in [solo,one,games[0]]:
		shape(g.sand,at,kind)
	var stopped:=-1
	var error:=Vector2.ZERO
	for t in 4800:
		travel(link,games,t)
		solo.sand.settle(DT)
		tick(one)
		for i in 2:
			if tick(games[i]):
				broadcast(link,games,i,t)
		if stopped<0 and not solo.sand.pending_slopes and not solo.sand.slides and solo.sand.in_flight.is_empty():
			stopped=t
		if kind=="swash":
			if t==1999: break
		elif kind=="wind":
			if revisit and t==900:
				games[1].riders[0].spawn(at+Vector2(450.,0.))
			if t==3599:
				if revisit:
					var drift:Vector2=spec.SurfaceError(games[0].sand,games[1].sand,center,100)
					print("  returning after storm ",ms," ms, before recovery ",drift)
					expect(drift.x>.020,"wind changed the distant site while away")
					games[1].riders[0].spawn(at)
				for g in [solo,one,games[0],games[1]]:
					g.sand.resume_wind()
			if t==3599+deadline: break
		elif stopped>=0 and t>=stopped+deadline: break
	for g in [one,games[0]]:
		error=error.max(spec.SurfaceError(solo.sand,g.sand,center,100))
	var observed:Vector2=spec.SurfaceError(games[0].sand,games[1].sand,center,100)
	print(kind," ",ms," stopped ",stopped," low/high/step solo ",measure(solo.sand,center)," one ",measure(one.sand,center)," error ",error," observer ",observed," blown ",one.sand.blown," slid ",one.sand.slid)
	expect(stopped>=0 and error==Vector2.ZERO,kind+" writer matches offline")
	expect(observed.x<=.020 and observed.y<=.1,kind+" replica converges")
	if kind=="swash": expect(one.sand.pixel(center.x,center.y)<.179,"waves erode the ridge")
	if kind=="wind": expect(one.sand.blown>0.,"wind moves room sand")
	if kind=="undercut": expect(one.sand.slid>0.,"released the shelf")
	for g in [solo,one,games[0],games[1]]:
		g.free()


# The wheel never leaves the rut. Waiting for quiet would leave observers
# driving on speculative sweeps for the whole burnout.
func digging(ms: int, kind: int, at: Vector2):
	var games:=[room(1,kind),room(2,kind)]
	var link:=Link.new(ms,5,314)
	link.stall=false
	link.continuous=true
	var body=games[0].riders[0]
	body.spawn(at)
	games[1].riders[0].spawn(at+Vector2(10.,0.))
	var hit:=Vector3.ZERO
	# Where the tire first cuts 5 cm deep, and when.
	var mark:=Vector3.ZERO
	var cut:=-1
	var first:=-1
	for t in 960:
		travel(link,games,t)
		body.step(DT,1.,1.,0.,0.,0.,false)
		if body.wheels[-1].contact: hit=body.wheels[-1].hit
		for i in 2:
			if tick(games[i]):
				broadcast(link,games,i,t)
		if cut<0 and games[0].sand.offset(hit.x,hit.z)<-.05:
			cut=t
			mark=hit
		if cut>=0 and first<0 and games[1].sand.offset(mark.x,mark.z)<-.05: first=t
	var depth:float=-games[0].sand.offset(hit.x,hit.z)
	var seen:float=-games[1].sand.offset(hit.x,hit.z)
	print("  digging ",ms," model ",kind," cut ",cut," seen ",first," writer ",depth," observer ",seen)
	expect(cut>=0 and first>=0 and first-cut<120,"the digging tire is visible within one second")
	expect(depth>.2 and absf(depth-seen)<.10,"the ongoing cut replaces speculative depth")
	for g in games: g.free()


func run():
	for kind in [0,1]:
		digging(120,kind,CORNER)
		digging(250,kind,CORNER)
	for kind in ["wheel","pit","face","bank","undercut","grain","wind"]:
		compare(kind,CORNER+Vector2(40.,40.),120,2)
		compare(kind,CORNER+Vector2(40.,40.),250,5)
	compare("wind",CORNER+Vector2(40.,40.),120,2,true)
	compare("wind",CORNER+Vector2(40.,40.),250,5,true)
	var coast=preload("res://tests/IslandFixture.cs").new()
	compare("swash",coast.Strand(0.,-8.),120,2)
	compare("swash",coast.Strand(0.,-8.),250,5)
	print("Sync flow: %d checks, %d failures"%[checks,failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self,1 if failures else 0)
