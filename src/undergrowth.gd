extends RefCounted

# Dry bunchgrass grows in irregular colonies in sheltered low ground.
# Sample shelter once per colony as cells stream, not for each blade vertex.
# Both cameras use the same seed and sample the same undeformed bed.
static var tussock: ArrayMesh


static func foliage() -> ArrayMesh:
	if tussock:
		return tussock
	var rng := RandomNumberGenerator.new()
	rng.seed = 375153
	var points := PackedVector3Array()
	var colors := PackedColorArray()
	var index := PackedInt32Array()
	for i in 39:
		var a := i * 2.39996
		var out := Vector3(cos(a), 0., sin(a))
		var r := sqrt(rng.randf())
		var base := out * r * .109 - Vector3.UP * .065
		var tall := rng.randf_range(.42, .91) * (1. - .48 * r)
		var reach := out * (.04 + r * .423)
		var high := Vector3.UP * tall
		var tip := base + reach + high * (1. - .43 * r * r)
		var mid := base + .31 * reach + high * .612
		var width := out.cross(Vector3.UP) * rng.randf_range(.009, .027)
		var j := points.size()
		points.append_array(PackedVector3Array([
			base - width, base + width, mid - width * .76, mid + width * .76, tip
		]))
		var hue := rng.randf()
		# Linear vertex channels encode root occlusion and dry straw colour.
		for light: float in [.14, .19, .78, .64, 1.]:
			colors.append(Color(light, hue, r))
		for k in [0, 1, 2, 2, 1, 3, 2, 3, 4]:
			index.append(j + k)
	var mesh_arrays := []
	mesh_arrays.resize(Mesh.ARRAY_MAX)
	mesh_arrays[Mesh.ARRAY_VERTEX] = points
	mesh_arrays[Mesh.ARRAY_COLOR] = colors
	mesh_arrays[Mesh.ARRAY_INDEX] = index
	tussock = ArrayMesh.new()
	tussock.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, mesh_arrays)
	return tussock


static func cluster(layer: int, bounds: AABB, material: ShaderMaterial, shrubs := false) -> MultiMeshInstance3D:
	var patch := MultiMeshInstance3D.new()
	patch.layers = layer
	patch.top_level = true
	patch.custom_aabb = AABB(Vector3(-26000., bounds.position.y, -26000.), Vector3(52000., bounds.size.y, 52000.))
	patch.multimesh = MultiMesh.new()
	patch.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	patch.multimesh.mesh = brush() if shrubs else foliage()
	patch.multimesh.use_custom_data = true
	patch.multimesh.instance_count = 384 if shrubs else 960
	patch.multimesh.visible_instance_count = 0
	material.shader = preload("res://shaders/tussock.gdshader")
	material.set_shader_parameter("shrubs", shrubs)
	patch.material_override = material
	return patch


# Each clump contains a fan of folded yucca blades, silver leaves on woody
# stems and an occasional flower spike. The shader varies the colony mix.
static var scrub: ArrayMesh


static func brush() -> ArrayMesh:
	if scrub:
		return scrub
	var rng := RandomNumberGenerator.new()
	rng.seed = 781530
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 32:
		var a := i * 2.39996
		var out := Vector3(cos(a), 0., sin(a))
		var lean := sqrt(rng.randf())
		var root := out * lean * .13 - Vector3.UP * .06
		var blade := out * (.08 + .78 * lean) + Vector3.UP * (1.35 - .92 * lean)
		var width := out.cross(Vector3.UP) * rng.randf_range(.026, .064)
		var elbow := root + .51 * blade + Vector3.UP * .21
		var fold := elbow + out * .035
		var tip := root + blade
		var hue := rng.randf()
		for sign_x: float in [-1., 1.]:
			for v: Vector3 in [root, elbow + width * sign_x, fold, fold, elbow + width * sign_x, tip]:
				var light := clampf(.32 + v.y * .76 + sign_x * .085, .08, 1.)
				st.set_color(Color(light, hue, .1))
				st.add_vertex(v)
	for i in 10:
		var phi := i * 2.39996
		var out := Vector3(cos(phi), 0., sin(phi))
		var start := Vector3.DOWN * .08
		var right := out.cross(Vector3.UP)
		var end := Vector3.UP * rng.randf_range(.38, .95) + out * rng.randf_range(.33, .71)
		if i == 0:
			end = Vector3(.14, 1.73, -.04)
		st.set_color(Color(.46, .14, .55))
		for v: Vector3 in [start - right * .05, end, start + right * .05]:
			st.add_vertex(v)
		for j in 10:
			var at := start.lerp(end, .43 + .057 * j)
			var sprig := right * (.19 if j % 2 else -.19) + Vector3.UP * .10
			if i == 0:
				at = start.lerp(end, .75 + .024 * j)
				sprig *= .48
			var fan := out * rng.randf_range(.045, .095)
			st.set_color(Color(.39 + .05 * j, rng.randf(), .97 if i == 0 else .74))
			for v: Vector3 in [at, at + sprig * .74 + fan, at + sprig, at, at + sprig, at + sprig * .64 - fan]:
				st.add_vertex(v)
	scrub = st.commit()
	return scrub

const CELL := 24.
const RADIUS := 7
var cells := {}
var center := Vector2i(99999,99999)
var batches := []
var terrain_id := -1
var surveyed := false
static var visits:Array[Vector2i]=[]

func setup(layer:int,bounds:AABB,grass:ShaderMaterial,brush_mat:ShaderMaterial,parent):
	for node in [cluster(layer,bounds,grass),cluster(layer,bounds,brush_mat,true)]:
		parent.add_child(node)
		batches.append(node.multimesh)

static func clear_lane(world,p:Vector2) -> bool:
	if absf(p.x-12288.)<1024. and absf(p.y)<1024.:return false
	if absf(p.x)<6. and absf(p.y-123.)<288.:return false
	if absf(p.x+484.)<14. and absf(p.y-575.)<215.:return false
	if absf(p.x-149.)<62. and absf(p.y+123.)<142.:return false
	if p.distance_squared_to(Vector2(-214,-238))<2240. or p.distance_squared_to(Vector2(338,370))<2240.:return false
	if world.haul and world.haul.track(p.x,p.y)>.33:return false
	return true

static func colony(world,key:Vector2i) -> Array:
	var plants:=[]
	var rand:=RandomNumberGenerator.new()
	rand.seed=world.world_seed*9840357 ^ key.x*73856093 ^ key.y*19349663 ^ 195298
	var wind:=Vector2(-.357,.934)
	for i in 3:
		var p:=(Vector2(key)+Vector2(rand.randf(),rand.randf()))*CELL
		if not clear_lane(world,p):continue
		var h:float=world.base(p.x,p.y)
		var ahead:=p+wind*12.
		var back:=p-wind*12.
		var h1:float=world.base(ahead.x,ahead.y)
		var h2:float=world.base(back.x,back.y)
		var high:float=world.base(p.x+9.,p.y)-world.base(p.x-9.,p.y)
		var grade:=Vector2(high/18.,(h1-h2)/24.).length()
		var basin:=smoothstep(-1.3,3.6,(h2+h1)*.5-h)
		var lee:=smoothstep(-.1,4.,h2-h)
		var flow:Color=world.flow_at(p.x,p.y)
		var source:=1.-smoothstep(7.,33.,p.distance_to(Vector2(26.,42.)))
		var moisture:=clampf(.17+.47*basin+.3*lee+.42*flow.b+.37*(1.-smoothstep(15.,45.,h))+source,0.,1.)
		var cover:=moisture*(1.-smoothstep(.16,.44,grade))
		if rand.randf()>cover:continue
		# Roots capture seed in a short downwind wake. Colonies follow
		# drainage across gentle slopes, leaving the active crests bare.
		var tangent:=Vector2(h2-h1,high).normalized()
		var line:=wind.lerp(tangent if wind.dot(tangent)>0. else -tangent,.48).normalized()
		for j in rand.randi_range(3,7+int(cover*6.)):
			var woody:=j==0 or rand.randf()<.11
			var out:=line*rand.randfn(1.1,3.8)+line.orthogonal()*rand.randfn(0.,1.69)
			var q:=p+out
			if not clear_lane(world,q):continue
			var bed:float=world.base(q.x,q.y)
			if absf(h-bed)>.43*out.length()+.12:continue
			bed+=world.sheet(q.x,q.y).x
			var size:=rand.randf_range(.48,1.32)*(.6+.6*moisture)*(1.-.48*smoothstep(2.,9.,out.length()))
			if woody:size*=rand.randf_range(.63,1.05)
			var data:=Color(rand.randf(),size,moisture,rand.randf())
			plants.append([int(woody),Transform3D(Basis.IDENTITY,Vector3(q.x,bed-.03,q.y)),data])
	return plants

func sync(world,eye:Vector2,reset:bool):
	var key:=Vector2i((eye/CELL).floor())
	if reset or world.get_instance_id()!=terrain_id or surveyed!=(world.haul!=null):
		terrain_id=world.get_instance_id()
		surveyed=world.haul!=null
		cells.clear()
	elif key==center:return
	center=key
	var window:=Rect2i(key-Vector2i.ONE*RADIUS,Vector2i.ONE*(RADIUS*2+1))
	for prior in cells.keys():
		if not window.has_point(prior):cells.erase(prior)
	var slots:=[0,0]
	# Stream closest first. In a rich pocket the cap now drops distant
	# shrubs instead of losing an entire side of the camera. Keep a cell
	# half-diagonal of margin so a camera can move until the next refresh.
	if visits.is_empty():
		for z in range(-RADIUS,RADIUS+1):
			for x in range(-RADIUS,RADIUS+1):
				var step:=Vector2i(x,z)
				if step.length_squared()<=53:visits.append(step)
		visits.sort_custom(func(a,b):return a.length_squared()<b.length_squared())
	var middle:=(Vector2(key)+Vector2(.5,.5))*CELL
	for offset in visits:
		var cell:=key+offset
		if not cells.has(cell):cells[cell]=colony(world,cell)
		for plant in cells[cell]:
			var k:int=plant[0]
			var batch:MultiMesh=batches[k]
			var n:int=slots[k]
			if n>=batch.instance_count:continue
			var xform:Transform3D=plant[1]
			var p:=Vector2(xform.origin.x,xform.origin.z)
			if p.distance_squared_to(middle)>(23104. if k else 11664.):continue
			batch.set_instance_transform(n,xform)
			batch.set_instance_custom_data(n,plant[2])
			slots[k]+=1
	for i in 2:batches[i].visible_instance_count=slots[i]
