extends RefCounted
# Shared, seeded meshes. Bark and foliage batch independently, so only
# the leaves need a two-sided alpha test in the shadow pass.
const HEIGHT := 7.6
static var meshes := {}
var rng := RandomNumberGenerator.new()
var wood := SurfaceTool.new()
var leaves := SurfaceTool.new()


static func plant(kind: String) -> ArrayMesh:
	if not meshes.has(kind):
		var builder := new()
		meshes[kind] = builder.build(kind)
	return meshes[kind]


func build(kind: String) -> ArrayMesh:
	rng.seed = 87534 if kind=="tree" else 8103
	wood.begin(Mesh.PRIMITIVE_TRIANGLES)
	leaves.begin(Mesh.PRIMITIVE_TRIANGLES)
	match kind:
		"tree": acacia()
		"bush": shrub()
		"palm": palm()
	var bark := ShaderMaterial.new()
	bark.shader = preload("res://shaders/bark.gdshader")
	bark.set_shader_parameter("grain",preload("res://assets/sand/grain.jpg"))
	wood.set_material(bark)
	wood.index()
	var mesh := wood.commit()
	var foliage := ShaderMaterial.new()
	foliage.shader = preload("res://shaders/foliage.gdshader")
	foliage.set_shader_parameter("sprays",preload("res://assets/ground/foliage.png"))
	leaves.set_material(foliage)
	leaves.index()
	return leaves.commit(mesh)


func limb(a: Vector3, b: Vector3, r0: float, r1: float, hue: Color, sides := 7):
	var axis := a.direction_to(b)
	var radial := axis.cross(Vector3.BACK if absf(axis.z)<.9 else Vector3.RIGHT).normalized()
	var length := a.distance_to(b)
	var turn := rng.randf()*TAU
	for j in sides:
		for key in [0,2,1,2,3,1]:
			var t := float(key>>1)
			var u := float(j+(key&1))/sides
			var ray := radial.rotated(axis,u*TAU)
			var warp := sin(5.*u*TAU+turn)
			var r := lerpf(r0,r1,t)*(1.+.073*warp)
			wood.set_normal((ray+axis*((r0-r1)/length)).normalized())
			wood.set_color(hue.srgb_to_linear()*(.9+.1*warp))
			wood.set_uv(Vector2(u,t*length))
			wood.add_vertex(a.lerp(b,t)+ray*r)


func ribbon(tile:int, color:Color, from:Vector3, to:Vector3, left:Vector3, right:Vector3,
		t0:float, t1:float):
	var offset := Vector2(tile%2,tile/2)
	var normal := (left+right).cross(to-from).normalized()
	if normal.y<0.:normal=-normal
	normal = (normal+Vector3.UP*.62).normalized()
	var hue := color.srgb_to_linear()
	for key in [0,1,2,2,1,3]:
		var s := float(key&1)
		var start: bool = key<2
		var t := t0 if start else t1
		var across := left if start else right
		var point := from if start else to
		var tint := hue*(.53+.60*t)
		tint.a = t*t
		leaves.set_color(tint)
		leaves.set_normal(normal)
		leaves.set_uv((offset+Vector2(s,1.-t))*.5)
		leaves.add_vertex(point+across*(2.*s-1.))


func spray(at:Vector3, ray:Vector3, width:float, hue:Color, tile:int):
	var side := ray.cross(Vector3.UP).normalized().rotated(ray.normalized(),rng.randf_range(-.89,.89))*width
	var mid := at+ray*.48+Vector3.UP*width*.28
	var tip := at+ray
	ribbon(tile,hue,at,mid,side,side,0.,.5)
	ribbon(tile,hue,mid,tip,side,side.rotated(ray.normalized(),.24),.5,1.)


# Overlap short, tapering sections to give old wood a crooked silhouette.
func bough(a:Vector3, b:Vector3, r0:float, r1:float, hue:Color, sides:int):
	var axis := a.direction_to(b)
	var side := axis.cross(Vector3.BACK).normalized()
	var turn := rng.randf_range(-PI,PI)
	var bow := side.rotated(axis,turn)*a.distance_to(b)*rng.randf_range(.065,.16)
	var start := a-axis*r0*.61
	var last := start
	var rows := 5
	for i in rows:
		var u := (i+1.)/rows
		var t := u*u*(3.-2.*u)
		var at := start.lerp(b,u)+bow*sin(PI*u)+side*.031*sin(3.*PI*u)
		var size := lerpf(r0,r1,t)
		var v := float(i)/rows
		var base := lerpf(r0,r1,v*v*(3.-2.*v))
		limb(last-axis*base*.39,at+axis*size*.36,base,size,hue,sides)
		last=at


func acacia():
	var trunk := Color("775742")
	var joint := Vector3(.21,1.04,.04)
	var fork := Vector3(.47,1.83,.31)
	bough(Vector3.DOWN*.86,joint,.41,.244,trunk,16)
	bough(joint,fork,.251,.20,trunk,13)
	for i in 7:
		var out := Vector3.RIGHT.rotated(Vector3.UP,i*2.4)
		limb(joint*.42,out*rng.randf_range(.62,1.06)-Vector3.UP*.21,.111,.028,trunk,8)
	for i in 10:
		var ray := Vector3.RIGHT.rotated(Vector3.UP,i*2.39996)
		var start := joint.lerp(fork,1. if i>5 else rng.randf_range(.02,.91))
		var shoulder := start+ray*rng.randf_range(.44,1.24)+Vector3.UP*rng.randf_range(.39,1.1)
		var out := ray.rotated(Vector3.UP,rng.randf_range(-.54,.54))
		var end := shoulder+out*rng.randf_range(.37,1.46)+Vector3.UP*rng.randf_range(.46,1.14)
		bough(start,shoulder,.127,.080,trunk,9)
		bough(shoulder,end,.087,.052,trunk,7)
		for j in 5:
			var branch := out.rotated(Vector3.UP,j*1.21+rng.randf_range(-.33,.33))
			var axis := end if j%2 else shoulder
			var mid := axis+branch*rng.randf_range(.36,1.18)+Vector3.UP*rng.randf_range(.31,.81)
			var tip := mid+branch.rotated(Vector3.UP,-.61)*.49+Vector3.UP*.36
			limb(axis,mid,.049,.025,trunk)
			limb(mid,tip,.032,.012,trunk,5)
			var hue := Color("657233").lerp(Color("a5a457"),rng.randf())
			for k in 6:
				var twig := Vector3.RIGHT.rotated(Vector3.UP,k*2.4+i)
				var rise := rng.randf_range(-.38,.88)
				var leaf := twig*rng.randf_range(.55,1.37)+Vector3.UP*rise
				spray(mid.lerp(tip,rng.randf()),leaf,rng.randf_range(.32,.69),hue.lightened(rise*.09),k%2)


func shrub():
	for i in 18:
		var ray := Vector3.RIGHT.rotated(Vector3.UP,i*2.4)
		var end := ray*rng.randf_range(.1,.76)+Vector3.UP*rng.randf_range(.25,.95)
		var root := ray*rng.randf_range(.0,.13)-Vector3.UP*.18
		limb(root,end,.024,.009,Color("715337"),5)
		var hue := Color("7e854c").lerp(Color("c8b074"),rng.randf())
		for j in 5:
			var leaf := ray.rotated(Vector3.UP,j*1.25)*rng.randf_range(.25,.6)+Vector3.UP*rng.randf_range(.16,.53)
			spray(root.lerp(end,rng.randf_range(.38,.95)),leaf,.29,hue,2)


func palm():
	var bend := Vector3(.69,0.,-.38)
	var tip := Vector3.DOWN
	for i in 43:
		var t := (i+1.)/43.
		var next := bend*t*t+Vector3.UP*(t*HEIGHT)
		var r := .162+.085*pow(1.-t,4.)+.052*smoothstep(.81,1.,t)
		limb(tip-Vector3.UP*.016,next,r*1.23,r,Color("99704d").darkened(rng.randf()*.26),13)
		tip = next
	for i in 34:
		var crown := i/33.
		var ray := Vector3.RIGHT.rotated(Vector3.UP,i*2.39996)
		var side := ray.cross(Vector3.UP)
		var reach := rng.randf_range(2.6,3.66)*(1.-.57*pow(crown,4.))
		var hue := Color("56672d").lerp(Color("a0a54d"),rng.randf())
		if i<7:
			hue=Color("be8b50").darkened(rng.randf()*.36)
			reach*=.51
		var base := tip-Vector3.UP*(.54*(1.-crown))
		var previous := base
		var twist := rng.randf_range(-.48,.48)
		var half := side*.78
		for j in 10:
			var t := (j+1.)*.1
			var pos := base+ray*reach*t+side*twist*t*t
			pos+=Vector3.UP*t*(.51+3.72*crown-2.63*t)
			var across := side.rotated(ray,twist*t)*.78
			ribbon(3,hue,previous,pos,half,across,j*.1,t)
			if j<5:limb(previous,pos,.041-.005*j,.036-.005*j,Color("98743f"),5)
			previous=pos
			half=across
