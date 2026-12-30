extends SceneTree

const Survey = preload("res://tests/ForestFixture.cs")
const Game = preload("res://src/main.tscn")
static var Sand = load("res://src/simulation/terrain/Sand.cs")
static var Machine = load("res://src/simulation/vehicles/Machine.cs")
const DT := 1. / 120.
const DRIVE := [.85,0.,0.,0.,0.,false]

var lab := Survey.new()
var checks := 0
var failures := 0


func _initialize():
	run.call_deferred()


func expect(ok:bool, label:String):
	checks += 1
	if not ok:
		printerr("FAIL ",label)
		failures += 1


func run():
	var children := root.get_child_count()
	exercise()
	await preload("res://tests/fixtures/scene_cleanup.gd").drain(self)
	expect(root.get_child_count() == children, "all game scenes left the tree")
	print("Alder Flats: %d checks, %d failures" % [checks,failures])
	quit(int(failures>0))


func exercise():
	var stress := "--stress" in OS.get_cmdline_user_args()
	var library:MeshLibrary = load("res://assets/ground/woodland.res")
	expect(library.get_item_list().size()==12,"six trees, four clumps and two shrubs")
	for id in 6:
		expect(library.get_item_mesh(id).get_aabb().size.y>8,"tree height")
	far_forms()
	for seed_id in ([0,412,999999] if stress else [412]):
		var sand = Sand.Create(seed_id)
		var trunk := survey(sand, seed_id)
		for id in 6:
			strike(sand, id, trunk)
		cross(seed_id,stress)


# Every plant has nine stored views. The importer must cut the atlas into the
# rows that the table of sizes counts on, or plants show each other's pictures.
func far_forms():
	var table := FileAccess.get_file_as_string("res://shaders/stand_forms.gdshaderinc")
	var forms := table.get_slice("FORM_SIZE[",1).get_slice("]",0).to_int()
	var layers := 0
	for sheet in ["trees","scrub"]:
		var paint: TextureLayered = load("res://assets/ground/%s.png"%sheet)
		var shape: TextureLayered = load("res://assets/ground/%s_form.png"%sheet)
		expect(paint.get_layers()==shape.get_layers(),"pigment and shape of the %s share layers"%sheet)
		layers += paint.get_layers()
	expect(forms==20 and layers==9*forms,"nine views of each far form")


func survey(sand, seed_id:int) -> Vector4:
	var other = Sand.Create(seed_id+1)
	var size:int = lab.CellSize
	var center := Vector2i(floori(216./size),floori(-2350./size))
	var cells := {}
	var count := 0
	var changed := 0
	var trunk := Vector4.ZERO
	var safe := true
	var clear_lane := true
	var lifted := 0.
	var sunk := 0.
	for x in range(-5,6):
		for y in range(-3,6):
			var cell := center+Vector2i(x,y)
			var trees := lab.Grove(sand,cell)
			cells[cell] = trees
			count += trees.size()
			if trees != lab.Grove(other,cell): changed += 1
			for t in trees:
				var p := Vector2(t.x,t.z)
				# The bed under a trunk rises and falls with the loam. Roots may go
				# into a hummock but must never hang over a hollow.
				var bed: float = sand.base(t.x,t.z)+sand.sheet(t.x,t.z).x
				lifted = maxf(lifted,t.y-bed)
				sunk = maxf(sunk,bed-t.y)
				safe = safe and sand.base(t.x,t.z)>.119 and not lab.Clear(sand,p,0.)
				if t.w>trunk.w and t.y>1.2: trunk=t
	for i in 65:
		clear_lane = clear_lane and lab.Clear(sand,Vector2(216,-2350+i),6.)
	expect(count>110 and changed>25,"seeded woodland")
	print("  Trunks %.3f m above and %.3f m below the bed at worst" % [lifted,sunk])
	expect(safe and lifted<.005 and sunk<.24,"grounded trunks with collision volumes")
	expect(clear_lane,"open ford")
	expect(trunk.w>.2,"mature tree for contact fixture")
	# Explore beyond the cache in one eye, then come back in reverse.
	for i in 3220:
		lab.Grove(sand,Vector2i(100+i%230,-83+floori(i/230.)))
	expect(lab.Resident(sand)<=3072,"bounded stand cache")
	var reverse := cells.keys()
	reverse.reverse()
	for cell in reverse:
		expect(cells[cell]==lab.Grove(sand,cell),"stable after eviction %s"%cell)
	print("  seed %d, %d trunks, %d changed cells, target %s"%[seed_id,count,changed,trunk])
	return trunk


func energy(m) -> float:
	var local:Vector3 = m.basis.transposed()*m.spin
	return .5*(m.mass*m.v.length_squared()+local.dot(m.inertia*local))


func strike(sand,id:int,t:Vector4):
	var root_pos := Vector3(t.x,t.y,t.z)
	var m = Machine.Create(sand,id)
	var axis := Vector3.BACK
	for direction in [-1.,1.]:
		m.spawn(Vector2(t.x,t.z))
		m.basis = Basis.IDENTITY
		m.spin = Vector3.ZERO
		var depth:float = m.body_radius+.91*t.w-.075
		m.p = root_pos+Vector3(depth*direction,.84,-m.body_reach*.74)
		m.v = Vector3(-6.*direction,0.,5.)
		var before := energy(m)
		lab.Resolve(m)
		expect(m.spin.y*direction>.25 and m.v.x*direction> -5.,"opposite yaw on each side %d"%id)
		expect(energy(m)<before and m.crash_count==0,"dissipative scrape %d"%id)
		expect(m.impact>.2,"impact feedback %d"%id)
	m.spin = Vector3.ZERO
	m.p = root_pos+Vector3(0.,29.,0.)
	m.v = axis*24.
	lab.Resolve(m)
	expect(m.v==axis*24.,"clear above crown")
	m.p = root_pos+Vector3(0.,.74,-m.body_reach-m.body_radius-.87*t.w)
	lab.Resolve(m)
	expect(m.v.z<0 and m.v.length()<=3 and m.crash_count==1,"hard hit %d"%id)
	expect(m.crash_velocity==axis*24.,"release preserves incoming velocity")


func cross(seed_id:int,stress:bool):
	var g = Game.instantiate()
	g.demo = true
	root.add_child(g)
	g.site = 16
	for id in ([0,1,2,3,4,5] if stress else [0,5]):
		g.selection[0]=id
		g.launch()
		g.sand.reseed(seed_id)
		var m = g.riders[0]
		m.spawn(Vector2(216,-2350))
		for tick in 1800:
			g.advance(DT,[DRIVE])
			if m.disabled>0 or m.p.z>=-2286: break
		expect(m.p.z>=-2286 and m.crash_count==0,"drive past forest seed %d rig %d ends %s"%[seed_id,id,m.p])
		g.garage()
	g.free()
