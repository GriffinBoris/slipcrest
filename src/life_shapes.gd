extends "res://src/outposts.gd"
# Offline mesh builder. Never attached to the scene tree. Reuse the same
# pole, tent and frond construction as the existing manned outposts.
var library := {}
var random := RandomNumberGenerator.new()
var paint := StandardMaterial3D.new()
var rock := ShaderMaterial.new()


func build() -> Dictionary:
	random.seed = 97312
	paint.vertex_color_use_as_albedo = true
	paint.vertex_color_is_srgb = true
	paint.roughness = .81
	paint.cull_mode = BaseMaterial3D.CULL_DISABLED
	rock.shader = preload("res://shaders/mesa.gdshader")
	preload("res://src/ground_material.gd").bind(rock)
	batch.begin(Mesh.PRIMITIVE_TRIANGLES)
	lights.begin(Mesh.PRIMITIVE_TRIANGLES)
	_arch()
	save("arch",rock)
	column(Vector3.ZERO,5.6,19.,.33)
	column(Vector3(-1.,0.,2.),4.2,12.,.85)
	save("spire",rock)
	column(Vector3.ZERO,1.3,1.57,.8)
	column(Vector3(1.5,0.,.3),.8,.82,.5)
	save("stone",rock)
	_tent(Vector3.ZERO,-1.,FLAME)
	save("tent")
	_tent(Vector3.ZERO,1.,OCEAN)
	save("shelter")
	_tower(Vector3.ZERO,false)
	save("mast")
	glow.vertex_color_use_as_albedo = true
	glow.emission_enabled = true
	glow.emission = Color("ff963d")
	glow.emission_energy_multiplier = 5.
	lights.generate_normals()
	lights.set_material(glow)
	library["lamp"] = lights.commit()
	batch.clear()
	_palm(Vector2.ZERO,7.6,random)
	var trunk: Mesh = fixtures.back().mesh
	trunk.surface_set_material(0,paint)
	library["palm"] = trunk
	batch.begin(Mesh.PRIMITIVE_TRIANGLES)
	acacia()
	save("tree")
	for j in 13:
		var at := Vector3.RIGHT.rotated(Vector3.UP,j*2.4)*random.randf_range(.1,.81)
		var tip := at+Vector3.UP*random.randf_range(.34,1.22)
		_pole(Vector3.DOWN*.16,tip,.033,ROPE)
		clump(tip,Vector3(.47,.36,.46),Color("87834b").darkened(random.randf()*.31))
	save("bush")
	for i in 3:
		balloon(i)
		save("balloon"+str(i))
	brush()
	save("tumbleweed")
	return library


func save(key: String, mat: Material = null):
	batch.generate_normals()
	batch.index()
	batch.set_material(mat if mat else paint)
	library[key] = batch.commit()
	batch.clear()
	batch.begin(Mesh.PRIMITIVE_TRIANGLES)


func strip(previous: PackedVector3Array, next: PackedVector3Array, color: Color, smooth := false):
	if previous.is_empty():
		return
	for j in previous.size():
		var k := (j+1)%previous.size()
		if smooth:
			batch.set_smooth_group(0)
			batch.set_color(color)
			for v in [previous[j],previous[k],next[k],previous[j],next[k],next[j]]:
				batch.add_vertex(v)
		else:
			_quad(previous[j],previous[k],next[k],next[j],color)


func column(at: Vector3, radius: float, height: float, tilt: float):
	var last := PackedVector3Array()
	var n := 23
	var spin := random.randf()*TAU
	var phase := random.randf()*TAU
	var strata := [[-1.8,1.19],[0.,1.25],[.16,1.01],[.26,.97],[.285,.89],[.47,.78],
		[.54,.76],[.56,.89],[.60,.91],[.67,.76],[.83,.7],[.88,.66],[.902,.86],[.974,.85],[1.,.71],[1.02,.01]]
	for row in strata:
		var y: float = row[0]*height if row[0]>0 else row[0]*radius
		var layer := PackedVector3Array()
		for j in n:
			var angle := TAU*j/n
			var d := Vector3(cos(angle),0.,sin(angle))
			var factor := 1. + .11*sin(angle*5.+spin) + .16*sin(angle*3.+phase+y*.13) + .058*sin(angle*8.+spin)
			var q: Vector3 = at + d * radius * row[1] * factor
			q.x += tilt * y * .19
			q.y += y + radius*(.045 * sin(angle*4. + phase) + .085*d.x)
			layer.append(q)
		strip(last,layer,Color.WHITE.darkened(.12 + .09*cos(y*2.7)))
		last = layer


func _arch():
	for sign_x in [-1.,1.]:
		column(Vector3(sign_x*14.,0.,0.),6.8,19.3,-sign_x*.74)
		column(Vector3(sign_x*18.,0.,1.),6.2,12.2,-sign_x*.6)
		column(Vector3(sign_x*22.,0.,-1.),4.6,7.5,sign_x*.56)
	var last := PackedVector3Array()
	for i in 41:
		var a := PI * i / 40.
		var crown := Vector3(cos(a)*12.,sin(a)*12.+5.,sin(a*4.)*.6)
		var ring := PackedVector3Array()
		for j in 22:
			var b := TAU*j/22.
			var r := 3.12 + 1.38*absf(cos(a)) + .36*sin(b*4.+a*3.) + .31*cos(b*7.-a*4.)
			var d := Vector3(cos(a)*cos(b),sin(a)*cos(b),sin(b)*1.28)
			ring.append(crown + d*r + Vector3.UP * random.randf_range(-.22,.22))
		strip(last,ring,Color("e3e3e3"))
		last = ring


func clump(p: Vector3, extent: Vector3, hue: Color):
	var last := PackedVector3Array()
	for j in 5:
		var ring := PackedVector3Array()
		var a := PI*(j*.25-.5)
		for k in 8:
			var r := cos(a)*random.randf_range(.78,1.18)
			var v := Vector3(r*cos(TAU*k/8.),sin(a),r*sin(TAU*k/8.))
			ring.append(p + extent*v)
		strip(last,ring,hue.darkened((4.-j)*.09))
		last = ring


func acacia():
	var fork := Vector3(.47,2.,.13)
	_pole(Vector3.DOWN*1.4,fork,.278,ROPE)
	for i in 9:
		var out := Vector3.RIGHT.rotated(Vector3.UP,i*2.39996)
		var joint := fork + out*random.randf_range(.78,2.1)+Vector3.UP*random.randf_range(.38,1.1)
		_pole(fork,joint,.142,ROPE)
		for j in 3:
			var tip := joint + out.rotated(Vector3.UP,random.randf_range(-1.4,1.4))*random.randf_range(.6,2.5)
			tip.y += random.randf_range(.94,1.61)
			_pole(joint,tip,.065,Color("584434"))
			var color := Color("606733").lerp(Color("a3984d"),random.randf()*.86)
			clump(tip,Vector3(1.34,.63,1.24),color)
			for k in 2:
				var sprig := tip+Vector3.RIGHT.rotated(Vector3.UP,random.randf()*TAU)*1.18
				clump(sprig,Vector3(.55,.33,.56),color.darkened(random.randf()*.26))


func balloon(which: int):
	var colors: Array = [[FLAME,Color("922921"),SUN,DUCK],[OCEAN,Color("123b54"),DUCK,SUN],
		[Color("a92a22"),Color("f38d23"),DUCK,Color("30394a")]][which]
	var profile := [[0.,1.34],[1.,1.64],[3.,3.29],[5.,5.07],[7.,6.44],[9.,7.33],
		[11.,7.52],[13.,7.15],[15.,6.26],[16.7,4.76],[17.8,2.92],[18.23,.99],[18.32,.01]]
	for i in 20:
		var base := TAU*i/20.
		var last := PackedVector3Array()
		for j in profile.size():
			var ring := PackedVector3Array()
			for k in 5:
				var a := base + TAU*.0125*k
				var r: float = profile[j][1]*(.965+.05*sin(k*PI*.25))
				ring.append(Vector3(r*cos(a),profile[j][0],r*sin(a)))
			if last:
				var stripe := (i/2)%2
				if j in [4,5,8]:
					stripe = 2 if (i+j)%4<2 else 3
				if j in [1,12]:
					stripe = 1
				for k in 4:
					_quad(last[k],last[k+1],ring[k+1],ring[k],colors[stripe])
			last = ring
		if i%2==0:
			var d := Vector3(cos(base),0.,sin(base))
			_pole(d*1.34,d*.79-Vector3.UP*2.6,.035,IRON)
		var q := Vector3(cos(base),0.,sin(base))
		var w := Vector3(cos(base+TAU/20.),0.,sin(base+TAU/20.))
		_quad(q*.81-Vector3.UP*2.55,w*.81-Vector3.UP*2.55,w*.73-Vector3.UP*3.9,q*.73-Vector3.UP*3.9,ROPE)


func brush():
	# A dry thistle with an open core and fine, forked tips.
	for i in 42:
		var y := 2.*(i+.5)/42.-1.
		var r := sqrt(1.-y*y)
		var d := Vector3(cos(i*2.4)*r,y,sin(i*2.4)*r)
		var bent := d.rotated(Vector3.UP,.36)
		var base := d*.245
		var color := Color("7b5130").lerp(Color("e4b567"),random.randf())
		_pole(d*.075,base,.012,color)
		for side: float in [-1.,1.]:
			var end := base+bent.rotated(Vector3.RIGHT,side*.73)*random.randf_range(.14,.22)
			_pole(base,end,.009,color)
			_pole(end,end+d.rotated(Vector3.UP,side*1.5)*.102,.006,color)
