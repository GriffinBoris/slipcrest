extends SceneTree
const Bed = preload("res://tests/fixtures/FordPatch.cs")
const Probe = preload("res://tests/WakeProbe.cs")
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")
const SandApi = preload("res://src/simulation/terrain/Sand.cs")
const DT:=1./120.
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
	rail.spawn(Vector2(430.,-1375.))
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
			expect(trail.Read(water.clock)==4, "all four free wheels make waves")
			for j in trail.Active:
				var hit := trail.Pulse(j)
				expect(hit.z>0. and hit.w==0., "no silt without contact")
	var total:int = trail.Count
	expect(trail.Sample(rail,water.clock,1) and trail.Count==total,"wheels clear the surface")
	return total

func run():
	var trail:=Probe.new()
	var s:=SandApi.Create(412)
	var m=MachineApi.Create(s,2)
	m.spawn(Vector2(430.,-1396.))
	m.v.z=31.
	m.gear=4
	for wheel in m.wheels: wheel.speed=31./wheel.radius
	var first:=-1.
	var last:=-1.
	var wet:=0
	var floating:=skip()
	var max_energy:=0.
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
		trail.Read(s.clock)
		for i in added:
			var pulse:Vector4=trail.Pulse(i)
			expect(pulse.is_finite() and pulse.x==0. and pulse.y>0. and pulse.z>0.,"finite new wave")
			max_energy=maxf(max_energy,pulse.z)
			max_silt=maxf(max_silt,pulse.w)
			if not any_ground:
				floating+=1
				expect(pulse.w==0.,"water impact without ground contact contributes no sediment")
	expect(samples==73,"sample once every four fixed steps")
	expect(first>.15 and last<2.1 and wet>=23,"actual first channel has a bounded wet interval")
	expect(floating>0,"a free-spinning tire clears the bottom before clearing the water")
	expect(max_energy>.2 and max_silt>.01,"both wave energy and sediment observed")
	var live:int=trail.Read(s.clock)
	var latest:=trail.Center(0)
	expect(live>20 and latest.y<0. and m.p.z> -1340.,"trail stays behind after crossing")
	expect(trail.Read(first-.001)==0,"rewind before entry has no wake")
	var crossing:int=trail.Read(first+.1)
	expect(crossing>0 and crossing<live and trail.Center(0).y<latest.y-5.,"seek moves emission back up the channel")
	expect(trail.Read(s.clock)==live and trail.Center(0)==latest,"live restoration")
	expect(trail.Read(last+4.5)>0 and trail.Read(last+8.01)==0,"foam outlasts the waves and then goes")
	expect(absf(trail.Speed(.001)-sqrt(.00981))<.0001,"long-wave limit")
	expect(trail.Speed(.5)>trail.Speed(.1) and trail.Speed(100.)<1.94,"finite-depth speed")
	var t:float=s.clock
	expect(trail.Sample(m,t-1.,1) and trail.Count==0,"clock restart clears prior run")
	trail.Clear()
	# Worst case for the fixed buffer. Forty tires in the water continuously,
	# for longer than an entire replay and all eight seconds of visible decay.
	m.spawn(Vector2(429.,-1373.))
	for tick in 32:
		m.step(DT,.8,0.,0.,0.,0.,false)
		s.settle(DT)
	m.v.z=15.
	for tick in 630:
		trail.Sample(m,tick/30.,10)
	expect(trail.Count>=25200 and trail.Count<=30100 and trail.Read(20.99)==6400,"bounded ring retains all forty tires")
	var then:int=trail.Read(9.)
	expect(then==6400 and trail.Pulse(0).x==0.,"full wake at oldest replay cursor")
	expect(not trail.Sample(m,629./30.,10),"duplicate time emits no impulses")
	trail.Profile(m,21.)
	print("  ",wet," wet samples, ",floating," free tread pulses, peak wave %.2f / silt %.2f"%[max_energy,max_silt])
	print("  ten riders, ",trail.Active," live impulses, %.1f us per sample and pack, %d B allocated"%[trail.WriteMicroseconds,trail.Allocated])
	expect(trail.Allocated==0,"no per-frame allocations while sampling or packing")
	print("Wake history: %d checks, %d failures"%[checks,failed])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failed else 0)
