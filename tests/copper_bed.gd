extends SceneTree

const Field = preload("res://src/simulation/terrain/TerrainField.cs")
const BasinCircuitApi = preload("res://src/gameplay/BasinCircuit.cs")
static var CopperRunApi = load("res://src/delivery/CopperRun.cs")
static var ParcelApi = load("res://src/simulation/terrain/Parcel.cs")
static var UndergrowthApi = load("res://src/world/Undergrowth.cs")
const Sand=preload("res://src/simulation/terrain/Sand.cs")
var checks:=0
var fails:=0
func test(ok:bool,why:String):
	checks+=1
	if not ok:
		fails+=1
		printerr("FAIL ",why)

func _initialize():
	var world:=Sand.new()
	var same:=Sand.new()
	var job = CopperRunApi.create()
	world.haul=job
	same.haul=job
	var plants:=0
	var repeats:=true
	var clear:=true
	var planted:=true
	var barren:=0
	var occupied:=0
	for x in range(-7,8):
		for z in range(-7,8):
			var k:=Vector2i(x,z)
			var garden = UndergrowthApi.colony(world,k)
			repeats=repeats and garden==UndergrowthApi.colony(same,k)
			if not garden:barren+=1
			else:occupied+=1
			for plant in garden:
				var pos:Vector3=plant[1].origin
				plants+=1
				clear=clear and job.track(pos.x,pos.z)<=.33 and Field.Prepared(Vector2(pos.x,pos.z))==0.
				planted=planted and absf(world.height(pos.x,pos.z)-pos.y-.03)<.002
	print("Garden survey ",plants," plants in ",occupied," cells, ",barren," empty")
	test(occupied>45 and barren>10 and plants>250,"populated hollows and empty space")
	test(repeats,"identical plants for two clients")
	test(clear,"keep the lane and the racing line open")
	test(planted,"roots stay at the surface")
	var packet = ParcelApi.new()
	packet.velocity=Vector3(0.,2.,-14.)
	packet.fineness=.02
	var heavy = packet.acceleration(Vector3.ZERO)
	packet.fineness=.99
	var light = packet.acceleration(Vector3.ZERO)
	var gust = packet.acceleration(Vector3.RIGHT*6.)
	packet.moisture=.92
	var damp = packet.acceleration(Vector3.ZERO)
	test(light.z>heavy.z and light.z>damp.z and heavy.z>0.,"grain and moisture change drag")
	test(gust.x>.1 and light.x==0.,"crosswind carries fine grains")
	var monotone:=true
	for i in 16:
		var p = BasinCircuitApi.Gate(i)
		for side in range(-10,11):
			var q = p+BasinCircuitApi.Tangent(i).orthogonal()*side
			monotone=monotone and absf(world.base(q.x,q.y)-Field.Basin(q,-10.))<.0001
	test(monotone,"navigation and collision surface agree across full gate widths")
	print("Copper bed: ",checks," checks, ",fails," failures")
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, int(fails>0))
