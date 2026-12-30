extends SceneTree

static var spec = preload("res://tests/RideFixtures.cs").new()
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")
static var SandApi = load("res://src/simulation/terrain/Sand.cs")
const Atlas = preload("res://src/world/DesertMap.cs")
const Life = preload("res://src/world/LivingDesert.cs")
const Machine = preload("res://src/simulation/vehicles/Machine.cs")
const Sand = preload("res://src/simulation/terrain/Sand.cs")
const KEY := Vector2i(0,-1000000)
var checks := 0
var failures := 0


func _initialize():
	run.call_deferred()


func expect(ok: bool, detail: String):
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ",detail)


func streaming(sand):
	var a := Atlas.new()
	var b := Atlas.new()
	a.reset(sand)
	b.reset(sand)
	# Compare two land cells, then check that the old far-north cell
	# is clear of offshore desert props.
	var offshore := Vector2(-1928.,-3989.)
	a.refresh(sand,[offshore])
	expect(a.active.is_empty(),"open water contains no desert fauna or rocks")
	var negative := Vector2(-1500.,-928.)
	a.refresh(sand,[Vector2.ZERO,negative])
	b.refresh(sand,[negative,Vector2.ZERO])
	var equal = a.active.size() == b.active.size()
	for key in a.active:
		var left = a.active[key]
		var right = b.active.get(key)
		equal = equal and right!=null and left.title==right.title and left.landmarks==right.landmarks and left.rocks==right.rocks
	expect(equal and a.active.size()>21,"independent of viewport order, negative cells")
	expect(not a.refresh(sand,[Vector2.ONE,negative]),"stationary stream reused")
	var props: Array = a.active[KEY].landmarks
	var styles := {}
	var safe := true
	var maximum := 0
	for i in 60:
		a.refresh(sand,[Vector2((i%10)*375.-1750.,(i%7)*610.-1650.),negative])
		maximum = maxi(maximum,a.active.size())
		for k in a.active:
			var site = a.active[k]
			styles[site.style] = true
			if k.y != -1000000:
				for item in site.landmarks:
					var pt: Vector3 = item[1].origin
					safe = safe and not a.protected(Vector2(pt.x,pt.z))
	expect(safe,"ordinary scenery stays out of launch lanes")
	expect(maximum<106 and not a.active.has(KEY),"bounded after repeated teleports")
	expect(styles.size()==6,"all habitats sampled")
	a.refresh(sand,[Vector2.ZERO])
	expect(a.active[KEY].landmarks==props,"same geometry after eviction")
	for i in spec.PlaceIds.size():
		a.refresh(sand,[spec.PlaceAt(spec.PlaceIds[i])])
		var site = a.active[Vector2i(i,-1000000)]
		expect(site.wildlife and site.landmarks.size()>0,"landmarks for drop %d"%i)
	var other = SandApi.Create(0)
	a.reset(other)
	a.refresh(other,[Vector2.ZERO])
	expect(a.active[KEY].landmarks==props,"fresh sessions have matching landmarks")


func rocks(sand):
	var atlas := Atlas.new()
	atlas.reset(sand)
	atlas.refresh(sand,[Vector2.ZERO])
	var arch: Transform3D = atlas.active[KEY].landmarks[0][1]
	var frame := arch.basis.orthonormalized()
	for i in 6:
		var m = MachineApi.Create(sand,i)
		m.basis = frame
		var clear := true
		for k in range(-15,16):
			var point := arch*Vector3(0.,1.,k)
			m.p = point
			atlas.contact(m)
			clear = clear and m.p==point
		expect(clear,"opening clear for vehicle %d"%i)
		m.p = arch*Vector3(-14.,1.,-6.3)
		m.v = frame.z*22.+frame.x*5.
		atlas.contact(m)
		expect(m.v.dot(frame.z)<1. and m.v.dot(frame.x)>3. and m.impact>.5,"pillar deflection %d"%i)
		var above := arch*Vector3(14.,25.,1.)
		m.p = above
		atlas.contact(m)
		expect(m.p==above,"air above pillars clear")


func fixtures(sand):
	var atlas := Atlas.new()
	atlas.reset(sand)
	var m = MachineApi.Create(sand,0)
	for at:Vector2 in [Vector2(23,47),Vector2(1295,-1161),Vector2(380,402),Vector2(-988,1002)]:
		atlas.refresh(sand,[at])
		var point:=Vector3(at.x,sand.base(at.x,at.y)+.8,at.y)
		m.p=point
		atlas.contact(m)
		expect(m.p!=point,"solid landmark at "+str(at))
		m.p=point+Vector3.UP*20.
		atlas.contact(m)
		expect(m.p==point+Vector3.UP*20.,"air above landmark clear")


func animation(sand):
	var view := Life.new()
	root.add_child(view)
	for kind in ["tree","palm","bush"]:
		var mesh: Mesh = view.meshes[kind].mesh
		expect(mesh==preload("res://src/world/DesertPlants.cs").plant(kind),"shared "+kind+" geometry")
		expect(mesh.get_surface_count()==2,"independent bark and leaf passes for "+kind)
	var m = MachineApi.Create(sand,0)
	m.spawn(Vector2.ZERO)
	var eyes := [Vector2.ZERO]
	view.step(sand,eyes,[m])
	var original: Dictionary = view.moving
	var group = view.groups[KEY]
	expect(group.alarm < 0. and view.moving.oryx.size()>=3,"quiet start")
	expect(view.moving.shin.size()==4*view.moving.oryx.size(),"four articulated legs")
	expect(view.moving.wing.size()==2*view.moving.bird.size() and view.moving.hand.size()==view.moving.wing.size(),"two jointed wings")
	expect(view.moving.perch.size()>=7 and view.moving.legs.size()==view.moving.perch.size(),"flock feeds on the ground")
	# Every hop has to join the last. Nothing may jump between two frames.
	var smooth := true
	var last: Array = []
	for i in 1400:
		sand.clock = i/120.
		view.step(sand,eyes,[m])
		var stood: Array = view.moving.legs
		for k in stood.size():
			smooth = smooth and (last.is_empty() or stood[k].origin.distance_to(last[k].origin)<.05)
		last = stood
	expect(smooth,"birds hop without jumping")
	sand.clock = 0.
	view.step(sand,eyes,[m])
	original = view.moving
	var peer = MachineApi.Create(sand,2)
	peer.spawn(group.home+Vector2(1.,2.))
	peer.v = Vector3.BACK*12.
	view.step(sand,eyes,[m,peer])
	expect(group.alarm==sand.clock,"nearby peer startles the animals")
	var tail := 0
	var finite := true
	for i in 60:
		sand.clock = i*.42
		sand.sample_air()
		view.step(sand,eyes,[m])
		for poses in view.moving.values():
			for pose in poses:
				finite = finite and pose.is_finite() and absf(pose.basis.determinant())>.00001
		if i==7:
			expect(view.moving.oryx[0].origin.distance_to(original.oryx[0].origin)>10.,"herd runs")
			expect(not view.moving.has("perch") and view.moving.bird[0].origin.y>original.perch[0].origin.y+2.,"flock takes flight")
		tail = maxi(tail,view.DustCount)
	expect(finite and tail>0 and tail<=spec.LivingDesertPuffs*spec.LivingDesertWhirls,"bounded, finite animation")
	expect(view.moving.oryx[0].origin.distance_to(original.oryx[0].origin)<1.,"grazing resumes")
	expect(view.moving.perch.size()==original.perch.size(),"flock lands")
	expect(not sand.tiles and not sand.edits,"no new track data")
	expect(view.nearby(original.oryx[0].origin)=="","no badge at drop")
	expect(view.nearby(view.chart.active[KEY].landmarks[0][1].origin)!="","discovery label")
	var outcrop := preload("res://src/world/DesertSite.cs").new()
	for seed_value in [-2147483648,-2,-1,0,1,2]:
		outcrop.seed_id=seed_value
		var key := "balloon%d"%((seed_value & 0xffffffff)%3)
		var count:int=view.moving.get(key,[]).size()
		view.balloon(outcrop,sand)
		expect(view.moving.get(key,[]).size()==count+1,"valid balloon batch for %d"%seed_value)
	sand.storm = true
	view.step(sand,eyes,[m])
	expect(not (view.moving.has("balloon0") or view.moving.has("balloon1") or view.moving.has("balloon2")),"grounded in storms")
	view.clear()
	expect(view.groups.is_empty() and view.moving.is_empty() and view.DustCount == 0 and not view.wings.playing,"clear")
	view.free()


func run():
	var sand = SandApi.Create(0)
	streaming(sand)
	rocks(sand)
	fixtures(sand)
	animation(sand)
	print("Living desert: %d checks, %d failures"%[checks,failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)
