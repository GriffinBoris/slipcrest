extends SceneTree

static var spec = preload("res://tests/RideFixtures.cs").new()
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")
static var SandApi = load("res://src/simulation/terrain/Sand.cs")
const Atlas = preload("res://src/world/DesertMap.cs")
const Life = preload("res://src/world/LivingDesert.cs")
const Machine = preload("res://src/simulation/vehicles/Machine.cs")
const Sand = preload("res://src/simulation/terrain/Sand.cs")
# Kite Field has a herd and a camp, Battery Point a flock, Ash Dunes whirlwinds.
const KEY := Vector2i(11,-1000000)
const FORT := Vector2i(7,-1000000)
var field: Vector2 = spec.PlaceAt(spec.PlaceIds[KEY.x])
var fort: Vector2 = spec.PlaceAt(spec.PlaceIds[FORT.x])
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
	var offshore := Vector2(-3600.,-3600.)
	a.refresh(sand,[offshore])
	expect(a.active.is_empty(),"open water contains no fauna or rocks")
	var negative := Vector2(-1324.,1264.)
	a.refresh(sand,[field,negative])
	b.refresh(sand,[negative,field])
	var equal = a.active.size() == b.active.size()
	for key in a.active:
		var left = a.active[key]
		var right = b.active.get(key)
		equal = equal and right!=null and left.title==right.title and left.landmarks==right.landmarks and left.rocks==right.rocks
	expect(equal and a.active.size()>5,"independent of viewport order, negative cells")
	expect(not a.refresh(sand,[field+Vector2.ONE,negative]),"stationary stream reused")
	var props: Array = a.active[KEY].landmarks
	a.refresh(sand,[Vector2(-2300.,1900.),negative])
	expect(not a.active.has(KEY),"a place far behind is dropped")
	var styles := {}
	var safe := true
	var maximum := 0
	for i in 60:
		a.refresh(sand,[Vector2((i%10)*375.-1950.,(i%7)*540.-1650.),negative])
		maximum = maxi(maximum,a.active.size())
		for k in a.active:
			var site = a.active[k]
			styles[site.style] = true
			if k.y != -1000000:
				for item in site.landmarks:
					var pt: Vector3 = item[1].origin
					safe = safe and not a.protected(Vector2(pt.x,pt.z))
	expect(safe,"scenery stays off starts and tracks")
	print("  At most %d sites around two riders" % maximum)
	expect(maximum<106,"bounded after repeated teleports")
	expect(styles.size()==4,"all habitats sampled")
	a.refresh(sand,[field])
	expect(a.active[KEY].landmarks==props,"same geometry after eviction")
	for i in spec.PlaceIds.size():
		a.refresh(sand,[spec.PlaceAt(spec.PlaceIds[i])])
		var site = a.active[Vector2i(i,-1000000)]
		expect(site.title.length()>5,"a name for drop %d"%i)
	var other = SandApi.Create(0)
	a.reset(other)
	a.refresh(other,[field])
	expect(a.active[KEY].landmarks==props,"fresh sessions have matching landmarks")


# Whatever stands in the way stops a machine, and nothing above it does.
func fixtures(sand):
	var atlas := Atlas.new()
	atlas.reset(sand)
	var m = MachineApi.Create(sand,0)
	var solid := 0
	for id in spec.PlaceIds:
		atlas.refresh(sand,[spec.PlaceAt(id)])
		for site in atlas.active.values():
			if site.rocks.is_empty(): continue
			var stone: Vector4 = site.rocks[0]
			var point := Vector3(stone.x+.2,stone.y+.3,stone.z)
			solid += 1
			atlas.refresh(sand,[site.center])
			m.p = point
			atlas.contact(m)
			expect(m.p!=point,"solid landmark at "+str(point))
			m.p = point+Vector3.UP*24.
			atlas.contact(m)
			expect(m.p==point+Vector3.UP*24.,"air above landmark clear")
			break
	expect(solid>8,"landmarks near most starts, %d" % solid)


func animation(sand):
	var view := Life.new()
	root.add_child(view)
	for kind in ["tree","palm","bush"]:
		var mesh: Mesh = view.meshes[kind].mesh
		expect(mesh==preload("res://src/world/DesertPlants.cs").plant(kind),"shared "+kind+" geometry")
		expect(mesh.get_surface_count()==2,"independent bark and leaf passes for "+kind)
	var m = MachineApi.Create(sand,0)
	m.spawn(field)
	var eyes := [field,fort]
	view.step(sand,eyes,[m])
	var original: Dictionary = view.moving
	var group = view.groups[KEY]
	var flock = view.groups[FORT]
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
	var other = MachineApi.Create(sand,2)
	other.spawn(flock.home+Vector2(1.,2.))
	view.step(sand,eyes,[m,peer,other])
	expect(group.alarm==sand.clock and flock.alarm==sand.clock,"nearby peers startle the animals")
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
			# Another flock may feed within sight of the herd. It stays.
			var stay: int = view.moving.get("perch",[]).size()
			expect(stay<=original.perch.size()-7 and view.moving.bird[0].origin.y>original.perch[0].origin.y+2.,"flock takes flight")
	expect(finite,"finite animation")
	expect(view.moving.oryx[0].origin.distance_to(original.oryx[0].origin)<1.,"grazing resumes")
	expect(view.moving.perch.size()==original.perch.size(),"flock lands")
	expect(not sand.tiles and not sand.edits,"no new track data")
	expect(view.nearby(Vector3(-3600.,0.,-3600.))=="","no badge at sea")
	expect(view.nearby(view.chart.active[KEY].landmarks[0][1].origin)!="","discovery label")
	var ash: Vector2 = spec.PlaceAt(spec.PlaceIds[12])
	for i in 30:
		sand.clock = i*.42
		view.step(sand,[ash],[m])
		tail = maxi(tail,view.DustCount)
	expect(tail>0 and tail<=spec.LivingDesertPuffs*spec.LivingDesertWhirls,"bounded whirlwinds")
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


# The camps on the skyline follow the second rider while the first one stands still.
func skyline(sand):
	var view := Life.new()
	root.add_child(view)
	var bare: int = view.get_child_count()
	var counts := []
	for eyes in [[fort,fort],[fort,field],[field,fort]]:
		for i in 200: view.step(sand,eyes,[])
		await process_frame
		counts.append(view.get_child_count()-bare)
	expect(counts[1]>counts[0] and counts[1]==counts[2],"far camps around either rider, %s" % [counts])
	view.free()


func run():
	var sand = SandApi.Create(0)
	streaming(sand)
	fixtures(sand)
	animation(sand)
	await skyline(sand)
	print("Living desert: %d checks, %d failures"%[checks,failures])
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, 1 if failures else 0)
