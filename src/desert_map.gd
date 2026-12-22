extends RefCounted
# A cell is a cluster of landmarks, not a patch of replacement terrain.
# Derive it from absolute coordinates, so rider order and streaming don't
# change a location. Negative IDs are reserved for authored drop corridors.
const Machine = preload("res://src/machine.gd")
const Parks = preload("res://src/parks.gd")
const District = preload("res://src/district.gd")
const CELL := 176.
const RANGE := 510.
const KEEP := 618.
const SALT := 0x78af37
enum { GROVE, NEEDLES, ARCH, CAMP, STEPPE, SCREE }
const PREFIX := ["Saffron", "Fox", "Split", "Amber", "Painted", "Low", "Blue", "Wren",
	"Echo", "Moon", "Dust", "Shale", "Long", "Copper", "Sun", "White", "High", "Tamarisk"]
const SUFFIX := [["Spring","Grove","Hollow"],["Needles","Crown","Bluffs"],["Arch","Gate","Window"],
	["Station","Outpost","Camp"],["Wash","Basin","Vale"],["Breaks","Shelf","Stones"]]
var anchors := []
var active := {}
var centers := []
var world_seed := -1
var revision := 0
var nearby_rocks := []
var regional := FastNoiseLite.new()


class Site:
	var key: Vector2i
	var seed_id: int
	var style: int
	var center: Vector2
	var yaw: float
	var title: String
	var landmarks := []
	var rocks := PackedVector4Array()
	var wildlife := 0
	var balloon := false
	var whirlwind := false


func reset(terrain, wild: Vector2):
	active.clear()
	nearby_rocks.clear()
	centers.clear()
	anchors = Machine.SITES + [wild] + Parks.SITES
	world_seed = terrain.world_seed
	regional.seed = world_seed ^ SALT
	regional.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	regional.frequency = .00083
	regional.fractal_octaves = 3


func _stream(key: Vector2i) -> RandomNumberGenerator:
	var random := RandomNumberGenerator.new()
	random.seed = (key.x * 73856093) ^ (key.y * 19349663) ^ (world_seed * 83492791) ^ SALT
	return random


static func distance_sq(p: Vector2, eyes: Array) -> float:
	var d := INF
	for eye: Vector2 in eyes:
		d = minf(d, eye.distance_squared_to(p))
	return d


func protected(p: Vector2) -> bool:
	if absf(p.x-149.)<90. and absf(p.y+123.)<168.:return true
	if p.distance_squared_to(District.GARAGE)<10000. or p.distance_squared_to(District.MINE)<10000.:
		return true
	var park := p-District.PARK
	if absf(park.x)<54. and park.y>-80. and park.y<475.:
		return true
	for a: Vector2 in anchors:
		var local := p-a
		if local.length_squared() < 118.*118. or (absf(local.x)<39. and local.y>0. and local.y<180.):
			return true
	# Keep the marked drag strip, tow approach and start of the sprint clear.
	if absf(p.x)<54. and absf(p.y-190.)<330.:
		return true
	if absf(p.x-Parks.SITES[5].x)<42. and absf(p.y-Parks.SITES[5].y)<435.:
		return true
	return false


func locate(key: Vector2i, terrain) -> Site:
	var rng := _stream(key)
	var site := Site.new()
	site.key = key
	site.seed_id = rng.randi()
	site.yaw = rng.randf_range(-PI,PI)
	if key.y == -1000000:
		var index := key.x
		var start: Vector2 = anchors[index]
		var side := -1. if index % 2 == 0 else 1.
		site.center = start + Vector2(side * rng.randf_range(42.,58.),rng.randf_range(71.,98.))
		site.style = [ARCH,STEPPE,NEEDLES,GROVE,NEEDLES,CAMP,ARCH,SCREE,NEEDLES,STEPPE,ARCH,GROVE,SCREE][index]
		site.yaw = side * .48
		site.wildlife = 2 if index in [0,1,3,5,6,9,11] else 1
		site.balloon = index in [0,3,5,6,9]
		site.whirlwind = index in [0,1,2,4,7,8,10,12]
	else:
		var center := (Vector2(key)+Vector2(.5,.5))*CELL
		site.center = center + Vector2(rng.randf_range(-.36,.36),rng.randf_range(-.36,.36))*CELL
		if protected(site.center):
			return null
		var p := site.center
		var h: float = terrain.base(p.x,p.y)
		var relief: float = absf(terrain.base(p.x+8.,p.y)-terrain.base(p.x-8.,p.y)) + absf(terrain.base(p.x,p.y+8.)-terrain.base(p.x,p.y-8.))
		var moisture := regional.get_noise_2dv(p) - clampf((h-26.)*.006,-.21,.31)
		var chance := rng.randf()
		if relief > 6. or moisture < -.24:
			site.style = NEEDLES if chance < .22 else (ARCH if chance < .29 else SCREE)
		elif chance < .09 and relief < 2.8:
			site.style = CAMP
		elif moisture > .16 and chance < .67:
			site.style = GROVE if chance < .31 else STEPPE
		else:
			site.style = ARCH if chance < .14 else (STEPPE if chance < .5 else SCREE)
		site.wildlife = (2 if rng.randf() < .53 else 1) if site.style in [GROVE,STEPPE,CAMP] else int(rng.randf()<.32)
		site.balloon = rng.randf() < .023
		site.whirlwind = site.style in [SCREE,NEEDLES] and rng.randf()<.23
	site.title = PREFIX[rng.randi_range(0,PREFIX.size()-1)] + " " + SUFFIX[site.style][rng.randi_range(0,2)]
	return site


func populate(site: Site, terrain):
	var rng := RandomNumberGenerator.new()
	rng.seed = site.seed_id
	var p := site.center
	match site.style:
		ARCH:
			_add(site,terrain,"arch",p,site.yaw,rng.randf_range(.87,1.22))
		NEEDLES:
			for i in rng.randi_range(3,6):
				var q := p + Vector2.from_angle(i * 2.4)*sqrt(i)*rng.randf_range(6.,13.)
				_add(site,terrain,"spire",q,rng.randf_range(-PI,PI),rng.randf_range(.56,1.44))
		CAMP:
			for i in rng.randi_range(1,3):
				var q := p + Vector2(i*10.,rng.randf_range(-1.,1.)).rotated(-site.yaw)
				_add(site,terrain,"tent" if i%2==0 else "shelter",q,site.yaw,1.)
			_add(site,terrain,"mast",p+Vector2(-6.,2.),site.yaw,1.)
			_add(site,terrain,"lamp",p+Vector2(-6.,2.),site.yaw,1.)
		GROVE, STEPPE:
			var count := rng.randi_range(5,11) if site.style == GROVE else rng.randi_range(2,5)
			for i in count:
				var q := p + Vector2.from_angle(rng.randf()*TAU) * sqrt(i) * (6. if site.style == GROVE else 11.)
				var palm := site.style == GROVE and rng.randf()<.68
				_add(site,terrain,"palm" if palm else "tree",q,rng.randf()*TAU,rng.randf_range(.68,1.32))
	for i in rng.randi_range(4,12):
		var q := p + Vector2.from_angle(rng.randf()*TAU)*rng.randf_range(10.,34.)
		if site.style == ARCH and absf((q-p).rotated(site.yaw).x)<10.:
			continue
		var green := site.style in [GROVE,CAMP,STEPPE] and rng.randf() < .82
		_add(site,terrain,"bush" if green else "stone",q,rng.randf()*TAU,rng.randf_range(.43,1.61))


func _add(site: Site, terrain, kind: String, p: Vector2, yaw: float, size: float):
	if site.key.y != -1000000 and protected(p):
		return
	if terrain.haul:
		if terrain.haul.track(p.x,p.y)>.16:return
		if absf(p.x-149.)<80. and absf(p.y+123.)<157.:return
	if kind in ["tree","palm","bush"]:
		# Choose a nearby runoff pocket, not a point on the skyline.
		var best:=INF
		var foot:=p
		for j in 5:
			var q:=p+Vector2.from_angle(yaw+2.4*j)*sqrt(j)*3.4
			if terrain.haul and terrain.haul.track(q.x,q.y)>.16:continue
			if site.key.y!=-1000000 and protected(q):continue
			var y:float=terrain.base(q.x,q.y)
			var uphill:float=terrain.base(q.x+3.,q.y-8.)-y
			var cost:=y-.52*clampf(uphill,-2.,2.)+.32*j
			if cost<best:
				best=cost
				foot=q
		p=foot
		if best>60. and kind=="palm":kind="tree"
	var point := Vector3(p.x,terrain.base(p.x,p.y),p.y)
	var frame := Basis(Vector3.UP,yaw)
	if kind in ["tent","shelter"]:
		var normal := Vector3(terrain.base(p.x-3.,p.y)-terrain.base(p.x+3.,p.y),6.,
			terrain.base(p.x,p.y-3.)-terrain.base(p.x,p.y+3.)).normalized()
		frame = Basis(Quaternion(Vector3.UP,normal))*frame
	var pose := Transform3D(frame.scaled(Vector3.ONE*size),point)
	site.landmarks.append([kind,pose])
	# Overlapping spheres follow the pillar profiles and arch crown. The
	# renderer and contact proxies share one placement, even without a GPU.
	if kind == "arch":
		for side: float in [-1.,1.]:
			for i in 5:
				sphere(site,pose,Vector3(side*(14.-.5*i),i*4.,0.),7.1-i*.75,size)
			sphere(site,pose,Vector3(side*19.,3.,1.),6.1,size)
			sphere(site,pose,Vector3(side*22.,1.,-1.),4.8,size)
			sphere(site,pose,Vector3(side*17.,9.,1.),4.3,size)
		for i in 9:
			var a := PI*(i+1)/10.
			sphere(site,pose,Vector3(cos(a)*12.,sin(a)*12.+5.,sin(a*4.)*.6),3.4,size)
	elif kind == "spire":
		for i in 5:
			sphere(site,pose,Vector3(i*.25,i*4.,0.),6.-i*.56,size)
		sphere(site,pose,Vector3(-1.,3.,2.),4.6,size)


func sphere(site: Site, pose: Transform3D, point: Vector3, radius: float, scale: float):
	var c := pose*point
	site.rocks.append(Vector4(c.x,c.y,c.z,radius*scale))


func refresh(terrain, eyes: Array) -> bool:
	var next := []
	for eye: Vector2 in eyes:
		next.append(Vector2i((eye / 51.).floor()))
	if next == centers:
		return false
	centers = next
	for key in active.keys():
		if distance_sq(active[key].center,eyes)>KEEP*KEEP:
			active.erase(key)
	var wanted := {}
	for n in anchors.size():
		if distance_sq(anchors[n],eyes)<(RANGE+125.)*(RANGE+125.):
			wanted[Vector2i(n,-1000000)] = true
	for eye: Vector2 in eyes:
		var center := Vector2i((eye/CELL).floor())
		for x in range(-3,4):
			for z in range(-3,4):
				wanted[center+Vector2i(x,z)] = true
	for key in wanted:
		if active.has(key):
			continue
		var site := locate(key,terrain)
		if site and distance_sq(site.center,eyes)<RANGE*RANGE:
			populate(site,terrain)
			active[key] = site
	nearby_rocks.clear()
	for site in active.values():
		if site.rocks.size() and distance_sq(site.center,eyes)<150.*150.:
			nearby_rocks.append(site)
	revision += 1
	return true


func follow(terrain, wild: Vector2, riders: Array):
	if world_seed != terrain.world_seed:
		reset(terrain,wild)
	# A long ride calls this at 120 Hz. Reuse the active district
	# between cell crossings and skip both transient position arrays.
	var same := riders.size()==centers.size()
	if same:
		for i in riders.size():
			var p: Vector3 = riders[i].p
			if Vector2i(floori(p.x/51.),floori(p.z/51.))!=centers[i]:
				same = false
				break
		if same:
			return
	var eyes := []
	for rider in riders:
		eyes.append(Vector2(rider.p.x,rider.p.z))
	refresh(terrain,eyes)


func contact(m: Machine):
	# Resolve the deepest contact once per tick so a seam between columns
	# can't multiply an impact. Keep tangential speed on glancing blows.
	var shove := District.obstacle(Vector2(m.p.x,m.p.z))
	var depth := shove.length()
	if depth>0. and m.p.y>m.sand.base(m.p.x,m.p.z)+5.:
		depth = 0.
	var normal := Vector3(shove.x,0.,shove.y).normalized()
	for site: Site in nearby_rocks:
		if Vector2(m.p.x,m.p.z).distance_squared_to(site.center) > 60.*60.:
			continue
		for stone: Vector4 in site.rocks:
			var offset := m.p-Vector3(stone.x,stone.y,stone.z)
			var limit := stone.w+m.body_radius
			if offset.length_squared() > pow(limit+m.body_reach,2):
				continue
			offset -= m.basis.z*clampf(offset.dot(m.basis.z),-m.body_reach,m.body_reach)
			var overlap := limit-offset.length()
			if overlap>depth:
				depth = overlap
				normal = offset.normalized() if offset.length_squared()>.00001 else -m.basis.z
	if depth <= 0.:
		return
	# Do not drive a grounded machine below the sand at an undercut.
	if normal.y < 0. and m.p.y-m.sand.base(m.p.x,m.p.z)<2.:
		normal.y = 0.
		normal = normal.normalized()
	m.p += normal*minf(depth,1.)
	var speed := -m.v.dot(normal)
	if speed > 0.:
		m.v += normal*speed*1.13
		if speed>2.:
			m.impact = maxf(m.impact,minf(1.,speed*.082))
