extends SceneTree
# Check real aggregate flight, deposition, erosion and a paused save during
# suspension. Heights are in metres. Signed volume includes material aloft.
const Pool = preload("res://tests/fixtures/FordPatch.cs")
const Trail = preload("res://src/storage/TrailStore.cs")
const DT := 1./120.
const AREA := .0390625*.0390625
const AT := Vector3(4.96,8.94,3.)
const DRY := Vector2(-560.,23.)
var checks := 0
var failures := 0

func _initialize():
	run.call_deferred()

func expect(ok: bool, message: String):
	checks+=1
	if not ok:
		failures+=1
		printerr("FAIL ",message)

# Sixty centimetres of still water. It ends 400 m from the origin.
func pool():
	var s := Pool.new()
	s.Depth = .6
	s.reseed(0)
	return s

func mass(s):
	var amount:float=s.tossed
	for page in s.tiles.values():
		for height in page.get_data().to_float32_array():
			amount+=height
	return amount*AREA

func matches(a,b) -> bool:
	if a.tiles.size()!=b.tiles.size() or a.in_flight.size()!=b.in_flight.size():
		return false
	for key in a.tiles:
		if not b.tiles.has(key) or a.encoded_patch(key)!=b.encoded_patch(key):
			return false
	return true

func drop(s, where: Vector3, velocity: Vector3, fine: float):
	s.in_flight.Launch(where,velocity,.14,Vector2.ZERO,s.clock,0.,fine)
	s.tossed+=.14

func projection():
	var s=pool()
	var frame:=preload("res://src/rendering/effects/SprayFrame.cs").new()
	var grit:=preload("res://src/rendering/effects/SprayFrame.cs").new()
	for p in [AT,Vector3(216.,8.88,-20.),Vector3(-102.,8.6,-88.),Vector3(-102.,12.4,-88.)]:
		drop(s,p,Vector3(2.,-1.,0.),.5)
	var before:float=mass(s)
	frame.Project(s,grit,16,16)
	expect(frame.Count==1 and grit.Count==1,"draw only airborne material over the water")
	expect(s.in_flight.size()==4 and mass(s)==before,"projection never consumes suspended material")

func flight():
	var fine = pool()
	var coarse = pool()
	var gust = pool()
	gust.storm=true
	for s in [fine,coarse,gust]:
		drop(s,AT,Vector3(1.1,0.,.1),0. if s==coarse else 1.)
	for i in 24:
		for s in [fine,coarse,gust]:
			s.settle(DT)
	var f = fine.in_flight.front()
	var c = coarse.in_flight.front()
	print("  sinking speeds %.3f / %.3f m/s"%[-f.velocity.y,-c.velocity.y])
	expect(f.pos==gust.in_flight.front().pos and f.velocity==gust.in_flight.front().velocity,
		"air shear cannot accelerate submerged sediment")
	expect(f.moisture==1. and c.moisture==1.,"water saturates both grain sizes")
	expect(c.pos.y<f.pos.y and c.velocity.y<-.32 and f.velocity.y>-.25 and f.velocity.y<-.13,
		"finer aggregates settle more slowly")
	var surface = pool()
	drop(surface,AT+Vector3.UP*.1,Vector3(3.,-3.,0.),.6)
	for i in 4:
		surface.settle(DT)
	var hit=surface.in_flight.front()
	expect(hit.moisture==1. and hit.pos.y<9. and hit.velocity.length()<3.5,
		"apply water drag during the crossing step")
	for s in [fine,coarse,gust,surface]:
		for tick in 500:
			if s.in_flight.is_empty(): break
			s.settle(DT)
		expect(s.in_flight.is_empty() and absf(s.tossed)<1.e-9,"all clumps return to the bed")
		expect(absf(mass(s)-.14*AREA)<1.e-9,"conserved landing across patch boundaries")
	expect(matches(fine,gust) and fine.tiles.size()>=2,"identical submerged deposits across seams")

func restore():
	var a=pool()
	var b=pool()
	var store=Trail.Create("res://build/test-sediment.cfg")
	for i in 3:
		drop(a,AT,Vector3(-1.8,.6,.7),[-1.,.27,.91][i])
	for i in 14:
		a.settle(DT)
	expect(store.save(a,[[Vector2(AT.x,AT.z),0.]]) and store.restore(b),"restore mid-flight")
	expect(b.in_flight.size()==3 and b.in_flight.back().fineness==.91,"retain aggregate size")
	for tick in 500:
		a.settle(DT)
		b.settle(DT)
	expect(matches(a,b) and b.in_flight.is_empty(),"same settled bed after save and reload")
	expect(absf(mass(b)-.42*AREA)<1.e-8,"volume survives the checkpoint")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(store.path_for(0)))

func scour():
	# A 20-second fresh-track grace period precedes the first wind pass.
	var s=pool()
	var d=pool()
	for pair in [[s,Vector2(AT.x,AT.z)],[d,DRY]]:
		var bed=pair[0]
		var center:=Vector2i(pair[1]/.0390625)
		for x in range(-6,6):
			for z in range(-6,6):
				bed.add(center+Vector2i(x,z),.022,0.,false)
		bed.storm=true
		bed.clock=20.
		for tick in 640:
			bed.settle(DT)
	expect(s.blown==0. and d.blown>0.,"gusts move exposed sand and leave the flooded bed alone")
	expect(absf(mass(s)-mass(d))<1.e-8,"wind conserves moved volume")

func run():
	var mismatch:String=preload("res://tests/SedimentFixture.cs").new().Check()
	expect(mismatch.is_empty(),mismatch)
	projection()
	flight()
	restore()
	scour()
	print("Sediment: %d checks, %d failures"%[checks,failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)
