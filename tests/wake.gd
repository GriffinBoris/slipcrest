extends SceneTree
const Bed = preload("res://tests/fixtures/FordPatch.cs")
const Probe = preload("res://tests/WakeProbe.cs")
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")
const DT:=1./120.
const HERE:=Vector2.ZERO
var checks:=0
var failed:=0

func expect(value:bool, label:String):
	checks+=1
	if not value:
		failed+=1
		printerr("FAIL ",label)

func _initialize():
	run.call_deferred()

func skip() -> int:
	# Start in free flight at 57 cm depth. The fully extended tires are
	# above the bed and below the waterline. Then rise clear of the surface.
	var water := Bed.new()
	water.Depth = .57
	water.reseed(0)
	var rail = MachineApi.Create(water,2)
	rail.spawn(HERE)
	rail.p.y += .38
	rail.v = Vector3(0.,3.9,14.)
	for w in rail.wheels:
		w.speed = 14./w.radius
	var trail := Probe.new()
	for i in 21:
		rail.step(DT,0.,0.,0.,0.,0.,false)
		water.settle(DT)
		expect(rail.physics.Contacts==0, "skimming tread stays clear of the bed")
		if i==0:
			trail.Sample(rail,water.clock,1)
			expect(trail.Count==4, "all four free wheels make waves")
			trail.Read(water.clock,Vector2(rail.p.x,rail.p.z))
			for j in trail.Active: expect(trail.Silt(j)==0., "no silt without contact")
	var total:int = trail.Count
	expect(trail.Sample(rail,water.clock,1) and trail.Count==total,"wheels clear the surface")
	return total

# A machine that stands in a river stirs it all the same, and the river takes what
# it stirs along. Still water stays smooth around it.
func river():
	var reach := []
	for flow in [0.,1.5]:
		var water := Bed.new()
		water.Depth = .4
		water.Current = Vector2(flow,0.)
		water.reseed(0)
		var m = MachineApi.Create(water,2)
		m.spawn(HERE)
		var trail := Probe.new()
		for i in 480:
			m.step(DT,0.,1.,0.,0.,0.,false)
			water.settle(DT)
			trail.Sample(m,water.clock,1)
		var most := 0.
		for i in trail.Read(water.clock,HERE): most = maxf(most,trail.End(i).x-m.p.x)
		# Broadside on soft clay it creeps. Without grip the river takes it 6 m.
		expect(absf(m.p.x)<2.,"brakes slow it in the current, %.2f m"%m.p.x)
		reach.append(most)
	print("  the river carries the wake of a parked machine %.1f m in 4 s, still water %.1f m"%[reach[1],reach[0]])
	expect(reach[0]<1.6 and reach[1]>4. and reach[1]<8.,"the current takes the wake along")

func run():
	var trail:=Probe.new()
	# A channel 28 m wide and 30 cm deep.
	var s:=Bed.new()
	s.Depth=.3
	s.Reach=14.
	s.reseed(0)
	var m=MachineApi.Create(s,2)
	m.spawn(Vector2(0.,-26.))
	m.v.z=31.
	m.gear=4
	for wheel in m.wheels: wheel.speed=31./wheel.radius
	var first:=-1.
	var last:=-1.
	var wet:=0
	var floating:=skip()
	river()
	var max_wave:=0.
	var max_silt:=0.
	var samples:=0
	for tick in 290:
		m.step(DT,.92,0.,.78 if tick>=48 and tick<128 else 0.,0.,0.,tick>=48 and tick<128)
		s.settle(DT)
		var prior:int=trail.Count
		if not trail.Sample(m,s.clock,1): continue
		samples+=1
		if trail.Count==prior: continue
		if first<0.: first=s.clock
		last=s.clock
		wet+=1
		var any_ground:=false
		for w in m.wheels: any_ground=any_ground or w.contact
		var added:int=trail.Count-prior
		trail.Read(s.clock,HERE)
		expect(added<=5 and trail.Finite(),"one mark per tire and one for the frame")
		if not any_ground: floating+=1
		for i in trail.Active:
			var stroke:Vector4=trail.Stroke(i)
			if stroke.x>0.: break
			max_wave=maxf(max_wave,stroke.y)
			max_silt=maxf(max_silt,trail.Silt(i))
			if not any_ground: expect(trail.Silt(i)==0.,"water impact without ground contact contributes no sediment")
	expect(samples==73,"sample once every four fixed steps")
	expect(first>.15 and last<2.1 and wet>=23,"actual first channel has a bounded wet interval")
	expect(floating>0,"a free-spinning tire clears the bottom before clearing the water")
	expect(max_wave>.05 and max_silt>.01,"both waves and sediment observed")
	var live:int=trail.Read(s.clock,HERE)
	var latest:=trail.End(0)
	expect(live>20 and latest.y<m.p.z-5. and m.p.z>24.,"trail stays behind after crossing")
	expect(trail.Read(first-.001,HERE)==0,"rewind before entry has no wake")
	var crossing:int=trail.Read(first+.1,HERE)
	expect(crossing>0 and crossing<live and trail.End(0).y<latest.y-5.,"seek moves emission back up the channel")
	expect(trail.Read(s.clock,HERE)==live and trail.End(0)==latest,"live restoration")
	expect(trail.Read(s.clock,HERE+Vector2(400.,0.))==0,"a distant camera draws none of it")
	expect(trail.Read(last+5.6,HERE)>0 and trail.Read(last+12.01,HERE)==0,"foam outlasts the waves and then goes")
	expect(trail.Throw(first+.1)>0 and trail.Throw(last+1.2)==0,"spray falls back within a second or so")
	expect(absf(trail.Speed(.001,2.)-sqrt(.00981))<.0001,"long-wave limit")
	expect(trail.Speed(.5,2.)>trail.Speed(.1,2.) and trail.Speed(100.,2.)<1.78,"finite-depth speed")
	var t:float=s.clock
	expect(trail.Sample(m,t-1.,1) and trail.Count==0,"clock restart clears prior run")
	trail.Clear()
	# Worst case for the fixed buffer. Ten machines in the water continuously,
	# for longer than an entire replay and all twelve seconds of visible decay.
	m.spawn(Vector2(0.,-10.))
	for tick in 32:
		m.step(DT,.8,0.,0.,0.,0.,false)
		s.settle(DT)
	m.v.z=15.
	var here:=Vector2(m.p.x,m.p.z)
	for tick in 780:
		trail.Sample(m,tick/30.,10)
	expect(trail.Count==36100 and trail.Read(25.97,here)>3000 and trail.Active<trail.Limit,"bounded ring retains every machine")
	var then:int=trail.Read(13.,here)
	expect(then>3000 and trail.Stroke(0).x==0.,"full wake at oldest replay cursor")
	expect(not trail.Sample(m,779./30.,10),"duplicate time adds no marks")
	trail.Profile(m,26.)
	print("  ",wet," wet samples, ",floating," free of the bed, peak wave %.2f / silt %.2f"%[max_wave,max_silt])
	print("  ten riders, ",trail.Active," live strokes, %.1f us per sample and pack, %d B allocated"%[trail.WriteMicroseconds,trail.Allocated])
	expect(trail.Allocated==0,"no per-frame allocations while sampling or packing")
	print("Wake history: %d checks, %d failures"%[checks,failed])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failed else 0)
