extends "res://src/world/outposts.gd"
# Small pieces are merged into site-relative batches. Only lights, the
# actual moving steelwork and the liquid have independent transforms.
const Run=preload('res://src/delivery/copper_run.gd')
const OIL=Color('252425')
const TIN=Color('94a5a3')
const PIPE=Color('4d5a58')
const JADE=Color('297a7f')
const PAINT=Color('e45e29')
const CLOTH=Color('fff2cd')
const TIMBER=Color('815539')
const Brass=Color('d69437')
const Truck=preload("res://src/rendering/vehicles/rig.gd")
var enamel:=ShaderMaterial.new()
var textile:=ShaderMaterial.new()
var liquid:=ShaderMaterial.new()
var water:MeshInstance3D
var jet:Node3D
var servo:Node3D
var counter:MeshInstance3D
var pump:Node3D
var buckets:=[]
var water_lamp:StandardMaterial3D
var mine_parts:Node3D
var support:Node3D
var chassis
var route:Run.Route
var obstacles := PackedVector3Array()
var sand:Sand
var rng:=RandomNumberGenerator.new()

func _ready():
	set_process(false)

func start(g,job:Run.Route):
	route=job
	sand=g.sand
	rng.seed=451004
	enamel.shader=preload('res://shaders/enamel.gdshader')
	enamel.set_shader_parameter('ash',preload('res://assets/study/shoal_albedo.jpg'))
	enamel.set_shader_parameter('grit',preload('res://assets/sand/grain.jpg'))
	textile.shader=preload('res://shaders/sock.gdshader')
	liquid.shader=preload('res://shaders/trough.gdshader')
	liquid.set_shader_parameter('surface_pattern',preload('res://assets/sand/minerals.jpg'))
	servo=g.outposts.rotors[0]
	g.outposts.set_process(false)
	obstacles=PackedVector3Array([Vector3(23.,47.,2.05),Vector3(26.,54.,2.8)])
	cistern()
	watering()
	stockyard()
	works()
	lines()
	road_signs()
	planting()
	playfield()
	motocross()
	traffic()
	route.Obstacles = obstacles
	g.life.water_job=job
	render_live(g,0.)

func at(p:Vector2,level:=0.)->Vector3:
	return Vector3(p.x,sand.base(p.x,p.y)+level,p.y)

func begin():
	batch.clear()
	batch.begin(Mesh.PRIMITIVE_TRIANGLES)

func finish(location:Vector3,mat:Material=enamel,reach:=380.)->MeshInstance3D:
	_finish(batch,mat)
	var node:MeshInstance3D=get_child(-1)
	node.position=location
	node.visibility_range_end=reach
	batch.clear()
	return node

func tube(c:Vector3,r:float,h:float,shade:Color,n:=32,top:=-1.,cap:=true):
	var t:=r if top<0. else top
	for i in n:
		var a:=Vector3.BACK.rotated(Vector3.UP,TAU*i/n)
		var b:=Vector3.BACK.rotated(Vector3.UP,TAU*(i+1)/n)
		var u:=c+Vector3.UP*h
		_quad(c+a*r,c+b*r,u+b*t,u+a*t,shade)
		if cap:
			_quad(u,u+a*t,u+b*t,u,shade)
			_quad(c,c+b*r,c+a*r,c,shade)

func type_on(node:Node3D,words:String,p:Vector3,h:float,yaw:=PI,color:=CLOTH):
	var t:=Label3D.new()
	t.text=words
	t.font=BOLD_FONT
	t.font_size=104
	t.outline_size=0
	t.pixel_size=h/79.
	t.shaded=true
	t.double_sided=false
	t.modulate=color
	t.position=p
	t.rotation.y=yaw
	t.visibility_range_end=153.
	node.add_child(t)

const BOLD_FONT=preload("res://assets/fonts/BarlowCondensed-BlackItalic.ttf")

func cistern():
	var c:=at(Vector2(26.,54.))
	begin()
	for x in [-1.44,1.44]:
		for z in [-1.44,1.44]:
			var a:=Vector3(x,0.,z)
			block(a+Vector3.DOWN*.66,Vector3(.72,2.35,.72),CEMENT)
			block(a+Vector3.UP*.58,Vector3(.54,.20,.54),RUST)
			_pole(a,a+Vector3.UP*6.5,.166,PIPE)
			for k in [0,1]:
				var foot:Vector3=a+Vector3.UP*(.63+k*2.81)
				var q:Vector3=foot*Vector3(-1,1,1) if x*z>0 else foot*Vector3(1,1,-1)
				_pole(foot,q,.069,ZINC)
				_pole(foot,q+Vector3.UP*2.81,.052,RUST)
				_pole(q,foot+Vector3.UP*2.81,.052,RUST)
	tube(Vector3(0,6.12,0),2.72,.23,PIPE,48)
	tube(Vector3(0,6.35,0),2.24,3.88,TIN,64)
	for j in 64:
		var rim:=Vector3(0.,6.36+j*.061,0.)
		tube(rim,2.247,.029,JADE if j in range(18,41) else Color('a5afa7'),64,2.27,false)
		tube(rim+Vector3.UP*.029,2.27,.032,Color('2f6c6f') if j in range(18,41) else TIN,64,2.247,false)
	for h in [6.34,6.56,7.42,8.87,9.85,10.23]:
		tube(Vector3(0,h,0),2.314,.064,PIPE,64,-1.,false)
	tube(Vector3(0,10.3,0),2.5,.85,RUST,48,.31)
	for i in 24:
		var radial:=Vector3.BACK.rotated(Vector3.UP,TAU*i/24.)
		_pole(radial*2.49+Vector3.UP*10.32,radial*.24+Vector3.UP*11.17,.026,Color('ae6441'))
		if i%2==0:
			var foot:=radial*2.62+Vector3.UP*6.29
			_pole(foot,foot+Vector3.UP*1.04,.028,ZINC)
			_pole(foot+Vector3.UP*1.04,radial.rotated(Vector3.UP,PI/6.)*2.62+Vector3.UP*7.33,.031,ZINC)
	tube(Vector3(0,11.1,0),.238,.43,PIPE)
	tube(Vector3(0,11.53,0),.34,.14,TIN,24,.09)
	_pole(Vector3(0.,-.51,0.),Vector3.UP*6.39,.22,RUST)
	for j in 8:
		tube(Vector3.UP*(.52+j*.72),.275,.086,PIPE,16)
	for x in [-.24,.24]:
		_pole(Vector3(x,-.3,-2.74),Vector3(x,7.48,-2.74),.045,Brass)
	for j in 22:
		var pt:=Vector3(-.26,.19+j*.318,-2.74)
		_pole(pt,pt+Vector3.RIGHT*.52,.036,Brass)
	block(Vector3(0,8.19,-2.32),Vector3(3.45,1.13,.1),JADE)
	var tower:=finish(c)
	type_on(tower,"REDWIND",Vector3(0,8.2,-2.39),.68)
	type_on(tower,"07",Vector3(-2.31,8.21,0),.76,-PI*.5)
	# Elevated pipes are jointed to the tower, pump and valve.
	begin()
	var post:=at(Vector2(23,47))-c
	_pole(Vector3.UP*3.,post+Vector3.UP*3.,.083,PIPE)
	_pole(post+Vector3.UP*3.,post-Vector3.UP*.4,.097,RUST)
	for i in 4:
		tube(post+Vector3.UP*(.43+.7*i),.15,.083,PIPE,18)
	finish(c,enamel,170.)
	begin()
	var shaft:=Vector3.UP*3.4
	_pole(shaft,shaft+Vector3.UP*6.3,.048,Brass)
	tube(shaft,.16,.3,PAINT,18)
	tube(shaft+Vector3.UP*.27,.13,.076,TIN,18)
	pump=finish(c+post,enamel,180.)
	begin()
	var rod:=Vector3(0.,.23,0.)
	_pole(Vector3(-.22,0.,0.),Vector3(.22,0.,0.),.06,OIL)
	_pole(rod,Vector3.ZERO,.056,PAINT)
	counter=finish(c+post+Vector3.UP*9.66,enamel,155.)

func watering():
	var c:=at(Vector2(23.78,41.86))
	begin()
	for x in [-1.99,-.75,.75,1.99]:
		block(Vector3(x,-.24,0),Vector3(.33,.97,1.39),TIMBER)
		block(Vector3(x,.13,0),Vector3(.4,.14,1.49),TIMBER)
	for z in [-.62,.62]:
		block(Vector3(0,.48,z),Vector3(4.94,.59,.11),TIN)
		for y in [.27,.56,.77]:
			block(Vector3(0,y,z),Vector3(4.98,.052,.154),PIPE)
		for x in [-2.34,-1.2,0.,1.2,2.34]:
			block(Vector3(x,.5,z*1.13),Vector3(.061,.59,.048),RUST)
	for x in [-2.42,2.42]:
		block(Vector3(x,.48,0),Vector3(.11,.61,1.32),TIN)
	block(Vector3(0,.22,0),Vector3(4.92,.15,1.25),OIL)
	var a:=Vector3(1.72,1.52,1.1)
	var b:=at(Vector2(23.,47.),1.52)-c
	_pole(a,b,.089,RUST)
	_pole(a,Vector3(1.72,1.52,0),.082,PIPE)
	_pole(a,a-Vector3.UP*2.34,.082,RUST)
	_pole(Vector3(1.72,1.61,0),Vector3(1.72,1.28,0),.081,RUST)
	tube(Vector3(1.72,1.29,0),.108,.065,TIN,18)
	_pole(a,a+Vector3.UP*.32,.033,Brass)
	tube(a+Vector3.UP*.29,.216,.048,PAINT,22,-1.,false)
	for i in 6:
		_pole(a+Vector3.UP*.31,a+Vector3.UP*.31+Vector3.BACK.rotated(Vector3.UP,TAU*i/6.)*.22,.019,PAINT)
	var bin:=finish(c,enamel,170.)
	type_on(bin,"WATER   /   07",Vector3(-.6,.42,-.72),.16,PI,OIL)
	for i in 5:
		obstacles.append(Vector3(c.x-2.+i,c.z,1.04))
	begin()
	_quad(Vector3(-2.38,0,-.578),Vector3(2.38,0,-.578),Vector3(2.38,0,.578),Vector3(-2.38,0,.578),Color.WHITE)
	water=finish(c,liquid,140.)
	water.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	begin()
	for i in 24:
		var e:=Vector3(cos(i*2.4),0.,sin(i*2.4))
		var h:=i%5*.025
		_pole(e*.014+Vector3.UP*.12,e*.061+Vector3.UP*(1.+h),.01,Color('bfe4de'))
	var stream:=StandardMaterial3D.new()
	stream.roughness=.11
	stream.albedo_color=Color('c8e1da99')
	stream.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA
	jet=finish(c+Vector3(1.72,1.29,0),stream,86.)
	jet.rotation.x=PI
	begin()
	block(Vector3(0,1.02,0),Vector3(.68,2.4,.42),PIPE)
	block(Vector3(0,1.37,-.23),Vector3(.61,1.36,.12),PAINT)
	for k in 9:
		block(Vector3(0,.9+.037*k,-.305),Vector3(.46,.016,.047),OIL)
	block(Vector3(0,1.49,-.30),Vector3(.46,.3,.027),OIL)
	block(Vector3(0,2.23,0),Vector3(.81,.11,.57),TIN)
	var cabinet:=finish(at(Vector2(21.16,45.2)),enamel,148.)
	type_on(cabinet,"PUMP  07",Vector3(0,1.84,-.321),.122)
	water_lamp=StandardMaterial3D.new()
	water_lamp.emission_enabled=true
	begin()
	block(Vector3(0,1.51,-.334),Vector3(.34,.12,.034),CLOTH)
	finish(cabinet.position,water_lamp,97.)
	obstacles.append(Vector3(21.16,45.2,.68))

func drum(x:float,z:float,y:float,hue:Color):
	var p:=Vector3(x,y,z)
	tube(p,.32,.934,hue,20)
	for k in [0.,.27,.62,.92]:
		tube(p+Vector3.UP*k,.334,.028,PIPE,20)
	tube(p+Vector3.UP*.31,.323,.18,Color('d5bb91'),20,-1.,false)
	tube(p+Vector3(.14,.934,.14),.042,.034,Brass,8)

func crate(p:Vector3):
	block(p+Vector3.UP*.36,Vector3(1.05,.7,.84),Color('ad7c4a'))
	for i in [-.45,.45]:
		for j in [-.42,.42]:
			block(p+Vector3(i,.39,j),Vector3(.12,.78,.072),TIMBER)
	for x in [-.31,.31]:
		block(p+Vector3(x,.39,0.),Vector3(.046,.69,.855),OIL)
	for z in [-.26,0.,.26]:
		block(p+Vector3(0,.72,z),Vector3(1.06,.09,.242),Color('d1a06e'))

func stockyard():
	for right in [-1.,1.]:
		begin()
		for z in [-28.,-10.,10.,28.]:
			var x:float=right*8.
			crate(Vector3(x,0,z))
			crate(Vector3(x,0,z+1.05))
			if z<0:
				crate(Vector3(x,.76,z+.35))
			drum(x-1.*right,z,-.02,JADE)
			drum(x-1.*right,z+.83,-.02,PAINT)
			for j in 4:
				var p:=Vector3(x-1.55*right,.3*j,z+2.)
				tube(p,.484,.31,OIL,26,-1.,false)
				for h in [0.,.27]:
					tube(p+Vector3.UP*h,.47,.051,Color('373336'),26,.26,false)
				tube(p,.26,.31,Color('191815'),20,-1.,false)
			for j in 3:
				obstacles.append(Vector3(-214.+x-1.*right,-238.+z+j,1.16))
		for z in [-6.7,6.7]:
			var x:float=right*4.07
			tube(Vector3(x,0,z),.20,.26,CEMENT,16)
			for j in 6:
				tube(Vector3(x,.21+j*.17,z),.092,.17,SUN if j%2 else OIL,16)
			_pole(Vector3(x,0.,z),Vector3(x,4.,z),.046,IRON)
		finish(at(Run.STOPS[0]),enamel,178.)
	begin()
	for x in [-3.3,3.3]:
		_pole(Vector3(x,0.,-5.25),Vector3(x,5.28,-5.25),.044,PIPE)
		_pole(Vector3(x,4.4,-5.32),Vector3(x,4.4,-6.34),.044,PIPE)
		for z in [-4.,4.]:
			var u:=Vector3(x*1.14,1.84,z)
			_pole(u,u+Vector3.UP*.63,.226,RUST)
			block(u+Vector3.UP*.66,Vector3(.52,.16,.55),ZINC)
			for j in 17:
				var t:=j*TAU/17.
				var b:float=t+TAU/17.
				var shift:=Vector3(0.,-.14,.51*signf(z))
				_pole(u+shift+Vector3(.17*cos(t),.74*sin(t),0),u+shift+Vector3(.17*cos(b),.74*sin(b),0),.032,OIL)
	block(Vector3(0,6.46,-5.7),Vector3(11.91,1.275,.18),Color('213e41'))
	block(Vector3(0,7.11,-5.7),Vector3(12.21,.087,.34),Brass)
	block(Vector3(0,4.5,-6.03),Vector3(5.15,.7,.14),PAINT)
	var bay:=finish(at(Run.STOPS[0]))
	type_on(bay,"DISPATCH    /    01",Vector3(0,4.51,-6.124),.393)
	for i in [-1,1]:
		sock(Run.STOPS[0]+Vector2(6.*i,-27.))
	sock(Vector2(10.,48.))
	sock(Vector2(331.,342.))
	sock(Vector2(-493.,395.))

func sock(p:Vector2):
	var a:=at(p)
	begin()
	_pole(Vector3.DOWN,Vector3.UP*6.17,.062,ZINC)
	tube(Vector3.UP*5.64,.089,.59,RUST,12)
	for k in 3:
		_pole(Vector3.UP*6.,Vector3(.34*cos(k*TAU/3.),6.+.34*sin(k*TAU/3.),.58),.01,IRON)
	finish(a,enamel,231.)
	begin()
	for j in 6:
		for i in 12:
			var d:=Vector3.RIGHT.rotated(Vector3.BACK,TAU*i/12.)
			var e:=d.rotated(Vector3.BACK,TAU/12.)
			var r:=.34-j*.035
			var k:=Vector3.BACK*(.58+j*.38)
			_quad(k+d*r,k+e*r,k+e*(r-.035)+Vector3.BACK*.38,k+d*(r-.035)+Vector3.BACK*.38,PAINT if j%2==0 else CLOTH)
	var fabric:=finish(a+Vector3.UP*6.,textile,295.)
	fabric.rotation.y=-.367

func works():
	var c:=at(Run.STOPS[2])
	begin()
	# The discharge conveyor physically ends over the loading platform.
	for i in 3:
		var p:=Vector3(-17,3.6,-11).lerp(Vector3(-6.5,6.1,0),i*.5)
		for s in [-1.,1.]:
			var q:=p+Vector3(.85*s,0.,-.81*s)
			_pole(Vector3(q.x,-.24,q.z),q+Vector3.UP*.68,.089,Brass)
			_pole(q,q-Vector3(.85*s,0.,-.81*s)*2.,.15,PIPE)
	for s in [-1.,1.]:
		var p:=Vector3(-17,3.6,-11)+Vector3(.85*s,0.,-.81*s)
		var q:=Vector3(-6.5,6.1,0)+Vector3(.85*s,0.,-.81*s)
		_pole(p,q,.18,RUST)
		_pole(p+Vector3.UP*.67,q+Vector3.UP*.67,.067,SUN)
		for j in 18:
			var u:=p.lerp(q,j/18.)
			_pole(u,p.lerp(q,(j+1)/18.)+Vector3.UP*.67,.049,PIPE)
			if s>0:
				_pole(u,u-Vector3(1.7,0,-1.62),.088,OIL)
	for x in [-8.7,-4.7]:
		for z in [-1.8,1.8]:
			_pole(Vector3(x,-1.,z),Vector3(x,4.81,z),.125,PIPE)
			tube(Vector3(x,0.,z),.29,.49,Brass,12)
	block(Vector3(-6.7,4.44,0),Vector3(4.27,1.03,4.),RUST)
	block(Vector3(-6.7,5.01,0),Vector3(4.46,.16,4.2),Brass)
	tube(Vector3(-6.7,2.82,0.),.48,1.14,PIPE,12,1.73)
	for x in [-5.,5.]:
		block(Vector3(x,2.71,-24.),Vector3(.42,7.56,.37),RUST)
		_pole(Vector3(x,4.,-24.),Vector3(x-signf(x)*2.,6.22,-24.),.104,PIPE)
		for j in 6:
			block(Vector3(x,.26+j*.41,-24.),Vector3(.45,.37,.43),Brass if j%2 else OIL)
	block(Vector3(0,6.55,-24),Vector3(10.61,1.54,.33),PIPE)
	block(Vector3(0,7.39,-24.),Vector3(11.,.20,.49),SUN)
	for k in 4:
		crate(Vector3(6.1,0.,-8.+1.2*k))
		drum(-5.6,-5.9+k,-.06,Brass if k%2 else JADE)
	var tower:=finish(c)
	type_on(tower,"IRON CUT    /    MILL  02",Vector3(0.,6.57,-24.19),.77)
	begin()
	for i in 36:
		var r:=rng.randf_range(.16,.29)
		var p:=Vector3(rng.randf_range(-.67,.67),.14+rng.randf_range(-.05,.12),rng.randf_range(-.36,.36))
		tube(p,r,r,RUST.lerp(IRON,rng.randf()),6,.07)
	block(Vector3(0,.12,0),Vector3(1.81,.24,1.06),OIL)
	block(Vector3(0,.211,0.),Vector3(1.82,.07,1.12),Brass)
	var bucket:=finish(c,enamel,158.)
	buckets.append(bucket)
	for i in 11:
		var obj:=MeshInstance3D.new()
		obj.mesh=bucket.mesh
		obj.visibility_range_end=158.
		add_child(obj)
		buckets.append(obj)
	begin()
	for i in 3:
		crate(Vector3(.0,.0,1.11*i))
	crate(Vector3(0,.8,.7))
	mine_parts=finish(c+Vector3(-4.56,0.,2.6),enamel,115.)
	obstacles.append(Vector3(c.x-6.7,c.z,2.62))
	for side in [-1.,1.]:
		obstacles.append(Vector3(c.x+side*5.,c.z-24.,.69))

func lines():
	for n in route.legs.size():
		var road:Curve2D=route.legs[n]
		var last:=Vector3.ZERO
		var distance:=61. if n!=3 else 17.
		var m:=0
		var turn:=-1. if n==1 else 1.
		# The wire sags with span length. Place poles with the terrain
		# height at each actual lateral offset, not the road centre.
		begin()
		var base:=at(road.get_point_position(0))
		while distance<road.get_baked_length()-41.:
			var dir:=road.sample_baked(distance-1.).direction_to(road.sample_baked(distance+1.))
			var a:=road.sample_baked(distance)+dir.orthogonal()*(7.8+rand_at(m)*1.05)*turn
			var q:=at(a)-base
			var orth:=Vector3(-dir.y,0,dir.x)
			if n<2 or (n==2 and m<9):
				_pole(q-Vector3.UP*1.6,q+Vector3.UP*7.69,.152,TIMBER)
				for h in [.3,.71,7.31]:
					tube(q+Vector3.UP*h,.163,.134,IRON,10)
				var head:=q+Vector3.UP*7.05
				_pole(head-orth*1.4,head+orth*1.4,.096,TIMBER)
				for side in [-1.,1.]:
					var start:Vector3=head+orth*side
					_pole(head-Vector3.UP*.69,start,.047,IRON)
					tube(start,.096,.27,Color("669795"),10)
					tube(start+Vector3.UP*.18,.151,.058,ZINC,10)
				var next:=head+Vector3.UP*.24
				if m>0:
					for j in 14:
						var f:=j/14.
						var g:=(j+1.)/14.
						var sag:=minf(1.45,last.distance_to(next)*.045)
						var s:=last.lerp(next,f)-Vector3.UP*4.*f*(1.-f)*sag
						var t:=last.lerp(next,g)-Vector3.UP*4.*g*(1.-g)*sag
						_pole(s,t,.021,OIL)
				last=next
				obstacles.append(Vector3(a.x,a.y,.62))
			for side in [-1.,1.]:
				var marker:Vector2=road.sample_baked(distance)+dir.orthogonal()*5.7*side
				var pt:=at(marker)-base
				_pole(pt-Vector3.UP*.52,pt+Vector3.UP*1.21,.096,PIPE)
				tube(pt+Vector3.UP*.89,.104,.36,PAINT if n!=3 else JADE,8)
				tube(pt+Vector3.UP*1.14,.111,.1,CLOTH,8)
			distance+=32.+rand_at(m)*3.75
			m+=1
		finish(base,enamel,340.)

func rand_at(i:int)->float:
	return sin(i*7.32+.27)

func board(p:Vector2,yaw:float,line:String,small:String,accent:Color):
	begin()
	for x in [-1.35,1.35]:
		_pole(Vector3(x,-1.,0.),Vector3(x,3.19,0),.083,PIPE)
		tube(Vector3(x,.1,0.),.114,.34,Brass,14)
	block(Vector3(0.,2.31,0),Vector3(3.86,1.65,.16),CLOTH)
	block(Vector3(0.,2.59,-.083),Vector3(3.75,.98,.04),Color('1b3335'))
	block(Vector3(0.,1.84,-.083),Vector3(3.75,.51,.04),accent)
	for x in [-1.78,1.78]:
		for y in [1.7,2.97]:
			_pole(Vector3(x,y,-.11),Vector3(x,y,-.145),.04,TIN)
	var post:=finish(at(p),enamel,212.)
	post.rotation.y=yaw
	type_on(post,line,Vector3(0.,2.59,-.12),.46)
	type_on(post,small,Vector3(0.,1.84,-.12),.24)
func road_signs():
	board(Vector2(-220,-196),0.,"REDWIND","WIND PUMP    /    0.2 MI",PAINT)
	board(Vector2(9.,33),0.,"REDWIND","WATER    /    07",JADE)
	board(Vector2(24.,67.),.34,"IRON CUT","MINE    /    0.3 MI",PAINT)
	board(Vector2(331.,408.),-.3,"RETURN","COPPER WELLS    /    0.8 MI",PAINT)
	board(Vector2(-172.,211.),-2.05,"SIX PACK","JUMP LINE    /    0.3 MI",JADE)
	board(Vector2(-477.,386.),0.,"SIX PACK","6 JUMPS    /    KEEP STRAIGHT",JADE)

func planting():
	# Reeds only grow in the spill channel just downhill of the trough.
	# A dry seed head and a fresh blade share each bent stem.
	begin()
	var source:=Vector2(26.8,42.)
	var base:=at(source)
	for j in 126:
		var along:=pow(rng.randf(),1.43)*12.
		var p:=source+Vector2(along,sin(along*.69)*1.28+rng.randfn()*(.54+along*.035))
		var a:=at(p,-.08)-base
		var h:=rng.randf_range(.39,1.48)*(1.-along*.045)
		for i in 9:
			var ray:=Vector3.RIGHT.rotated(Vector3.UP,rng.randf()*TAU)
			var bend:=Vector3(-.08,0.,.17)+ray*rng.randf_range(.11,.43)
			var tip:=a+Vector3.UP*h*rng.randf_range(.62,1.01)+bend
			var mid:=a.lerp(tip,.51)+Vector3.UP*.113
			var side:=ray.cross(Vector3.UP)*.026
			var tone:=Color('a1a342').lerp(Color('4e622e'),rng.randf())
			if i%3==0:
				tone=Color('cd9f50')
			_quad(a-side,a+side,mid+side,mid-side,tone.darkened(.18))
			_quad(mid-side,mid+side,tip,tip,tone)
			if i==0:
				_pole(tip,tip+Vector3.UP*.12,.022,Color('dfc17e'))
	var mat:=StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo=true
	mat.vertex_color_is_srgb=true
	mat.cull_mode=BaseMaterial3D.CULL_DISABLED
	finish(base,mat,121.)

var plume:=MultiMesh.new()
func traffic():
	support=Truck.new()
	add_child(support)
	chassis=Machine.new(sand,Machine.TRUCK,[])
	chassis.spawn(route.truck_pos)
	support.setup(chassis,true)
	support.paint(1)
	support.dust(.65)
	var billboard:=MultiMeshInstance3D.new()
	billboard.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var face:=QuadMesh.new()
	var mist:=ShaderMaterial.new()
	mist.shader=preload("res://shaders/plume.gdshader")
	face.material=mist
	plume.transform_format=MultiMesh.TRANSFORM_3D
	plume.use_custom_data=true
	plume.mesh=face
	plume.instance_count=44
	billboard.multimesh=plume
	add_child(billboard)

func truck(g):
	var t: float = route.clock
	var p: Vector2 = route.truck_pos
	var f: Vector2 = route.truck_dir
	var near:=p.distance_to(Vector2(g.riders[0].p.x,g.riders[0].p.z))<282.
	support.visible=near
	if not near:
		plume.visible_instance_count=0
		return
	# Fit the axles to four contact patches. Keep the tread angle tied to
	# distance travelled, including when yielding to a stopped rider.
	var tangent:=f.orthogonal()
	var fore:=p+f*1.44
	var aft:=p-f*1.44
	var a:=sand.height(fore.x,fore.y)
	var b:=sand.height(aft.x,aft.y)
	var l:=sand.height(p.x+tangent.x,p.y+tangent.y)
	var r:=sand.height(p.x-tangent.x,p.y-tangent.y)
	var nose:=Vector3(f.x,(a-b)/2.88,f.y).normalized()
	var side:=Vector3(tangent.x,(l-r)*.5,tangent.y).normalized()
	var up:=nose.cross(side).normalized()
	chassis.p=Vector3(p.x,(a+b+r+l)*.25,p.y)+up*chassis.com
	chassis.basis=Basis(up.cross(nose),up,nose)
	chassis.v=nose*route.truck_speed
	chassis.steer=-.79*f.angle_to(route.heading(route.truck_s+3.)) if not route.tagging else 0.
	chassis.brake=1. if route.waiting else 0.
	for w in chassis.wheels:
		w.angle=route.spin/w.radius
	support.headlights(g.weather!=0)
	support.sync()
	var air:=preload('res://src/rendering/effects/SprayFrame.cs').new()
	for i in 44:
		var age:=fposmod(i*.618+t*.62,1.)
		var away: float = 1.7+age*route.truck_speed*1.46
		var ground: Vector2 = p-f*away-tangent*1.64 if route.tagging else route.along(route.truck_s-away)
		var away_dir: Vector2 = tangent if route.tagging else route.heading(route.truck_s-away).orthogonal()
		var shift:=ground+away_dir*(1.64+(.98 if i%2 else -.98)+.3*cos(i*.9))
		var pt:=at(shift,.2+age*(.58+.42*sin(i*.74)))+sand.air*.18*age
		var w:float=.71+2.53*age
		air.add(pt,Vector3(w,w,1.),Color(fposmod(.88*i,1.),fposmod(.576*i,1.),age,(1.-age)*.017*route.truck_speed))
	air.draw(plume)

func render_live(g,dt:float):
	var t: float = route.clock
	var phase: float = route.rotor
	servo.rotation.z=phase
	counter.rotation.z=phase*2.
	var amount:float=.195*cos(phase*2.)
	pump.position.y=sand.base(23.,47.)+amount
	textile.set_shader_parameter('gust',Vector4(0.,0.,minf(1.,sand.air.length()/6.),t))
	var started: bool = route.mill_time>=0.
	var flow:=smoothstep(.45,1.23,t-route.mill_time) if started else 0.
	liquid.set_shader_parameter('phase',t)
	liquid.set_shader_parameter('pressure',flow)
	water.visible=route.water>.001
	water.position.y=sand.base(23.78,41.86)+.30+route.water*.389
	jet.visible=flow>.01
	jet.scale=Vector3(flow,1.29-.30-route.water*.389,flow)*(.93+.038*cos(phase*4.))
	water_lamp.emission=Color('89ffb2') if started else Color('ff6419')
	water_lamp.emission_energy_multiplier=2.01 if started else .88+.61*sin(4.*t)
	mine_parts.visible=route.stage<2
	var c:=at(Run.STOPS[2])
	var a:=c+Vector3(-17.,3.84,-11.)
	var b:=c+Vector3(-6.5,6.34,0.)
	for i in buckets.size():
		var bin:MeshInstance3D=buckets[i]
		var u:=fposmod(i/12.+t*.152,1.)
		bin.position=a.lerp(b,u)
		bin.rotation=Vector3(-.162+smoothstep(.93,1.,u)*1.47,.762,0.)
		bin.scale=Vector3.ONE*maxf(.001,smoothstep(0.,.047,u)*(1.-smoothstep(.97,1.,u)))
	truck(g)

var ring:Node3D
func playfield():
	var games=preload("res://src/delivery/field_games.gd")
	var p:Vector2=games.ORIGIN
	var base:=at(p)
	begin()
	for i in 48:
		var d:=Vector2.from_angle(TAU*i/48.)
		var foot:=at(p+d*games.RADIUS)-base
		_pole(foot-Vector3.UP*.43,foot+Vector3.UP*3.96,.07,PIPE)
		for j in 2:
			var a:=foot+Vector3.UP*(3.9-j*.67)
			var flag:=Vector3(-.72,-.29,1.42)
			_quad(a,a+flag,a+flag*.91-Vector3.UP*.56,a-Vector3.UP*.56,PAINT if j==0 else CLOTH)
		tube(foot,.21,.37,Brass,12)
	ring=finish(base,enamel,310.)
	ring.visible=false

func expedition(rig):
	begin()
	# Loaded roof basket and tool cases on the long-travel truck.
	for x in [-.82,.82]:
		for z in [-.69,.45]:
			block(Vector3(x,2.081,z),Vector3(.16,.232,.17),PIPE)
	for h in [2.18,2.48]:
		for x in [-.99,.99]:
			_pole(Vector3(x,h,-.94),Vector3(x,h,.58),.034,OIL)
		for z in [-.94,.58]:
			_pole(Vector3(-.99,h,z),Vector3(.99,h,z),.034,OIL)
	for j in 9:
		var x:float=-.96+.24*j
		_pole(Vector3(x,2.18,-.94),Vector3(x,2.18,.58),.018,IRON)
		for z in [-.94,.58]:
			_pole(Vector3(x,2.18,z),Vector3(x,2.48,z),.015,TIN)
	for j in 3:
		var x:float=-.59+.59*j
		block(Vector3(x,2.39,-.42),Vector3(.51,.43,.84),Color("998055") if j!=1 else PAINT)
		block(Vector3(x,2.61,-.42),Vector3(.54,.064,.86),Brass if j==1 else Color("b19b6b"))
		for d in [-.161,.161]:
			block(Vector3(x+d,2.424,-.42),Vector3(.052,.45,.87),OIL)
	for i in 6:
		var a:=Vector3(-.823+i*.33,2.31,.588)
		_pole(a-Vector3.BACK*.116,a+Vector3.BACK*.077,.124,OIL)
		_pole(a+Vector3.BACK*.073,a+Vector3.BACK*.118,.094,CLOTH if i in [1,2,3,4] else Brass)
	var whip:=Vector3(-1.,2.13,-.92)
	_pole(whip,whip+Vector3.UP*1.45,.013,OIL)
	_quad(whip+Vector3.UP*1.44,whip+Vector3(0,1.31,-.7),whip+Vector3(0,1.16,-.68),whip+Vector3.UP*1.19,PAINT)
	var box:=finish(Vector3.ZERO,enamel,211.)
	box.reparent(rig.frame,false)

const MX=preload('res://src/gameplay/basin_mx.gd')
var tag_flags:Node3D
func motocross():
	var origin:=at(MX.START)
	begin()
	for i in MX.COUNT:
		var axis:=MX.tangent(i)
		var edge:=axis.orthogonal()
		for side in [-1.,1.]:
			var p:=at(MX.gate(i)+edge*side*MX.WIDTH)-origin
			var shade:=PAINT if side>0. else JADE
			tube(p+Vector3.UP*.54,.198,1.4,shade,10,.155)
			tube(p+Vector3.UP*1.01,.184,.18,CLOTH,10)
			_pole(p+Vector3.UP,p+Vector3.UP*3.23,.052,PIPE)
			for j in 2:
				var a:=p+Vector3.UP*(3.2-.49*j)
				var wind:=Vector3(-.48,-.16,.96)
				_quad(a,a+wind,a+wind*.89-Vector3.UP*.43,a-Vector3.UP*.43,shade if j==0 else CLOTH)
	# Alternating earth-coloured track blocks define both banked turns.
	for side in [-1.,1.]:
		for i in 25:
			var u:Vector2=Vector2.from_angle(PI*i/24.)*side
			for radius in [29.,56.]:
				var foot:=at(MX.CENTER+Vector2(0.,80.*side)+u*radius)-origin
				var a:=Vector3(-u.y,0.,u.x)
				for j in 3:
					var center:=foot+a*(j-1)*.67+Vector3.UP*.21
					tube(center,.36,.68,PAINT if i%4<2 else CLOTH,9,.34)
	for side in [-1.,1.]:
		for x in [11.3,12.7]:
			var a:=Vector3(side*x,-1.,0.)
			_pole(a,a+Vector3.UP*9.,.13,PIPE)
		for j in 7:
			var a:=Vector3(side*11.3,j,0.)
			_pole(a,a+Vector3(side*1.4,1,0),.057,TIN)
			_pole(a+Vector3.UP,a+Vector3(side*1.4,0,0),.054,PIPE)
	block(Vector3(0.,7.17,0.),Vector3(26.,1.91,.62),OIL)
	for row in 2:
		for i in 40:
			block(Vector3(i*.64-12.48,6.52-row*.35,-.33),Vector3(.641,.35,.09),OIL if (row+i)%2 else CLOTH)
	for side in [-1.,1.]:
		block(Vector3(9.71*side,7.52,-.35),Vector3(6.54,1.13,.2),PAINT)
	var node:=finish(origin,enamel,487.)
	type_on(node,"RED BASIN   /   MX",Vector3(0.,7.47,-.37),.89)
	board(MX.START+Vector2(-15.,-19.),.22,"RED BASIN","2 LAPS    /    16 GATES",PAINT)
	paddock()
	# A separate ring bounds multiplayer tag within the main room area.
	var base:=at(MX.TAG_CENTER)
	begin()
	for i in 54:
		var f:=at(MX.TAG_CENTER+Vector2.from_angle(TAU*i/54.)*MX.TAG_RADIUS)-base
		_pole(f-Vector3.UP*.2,f+Vector3.UP*3.7,.065,PIPE)
		for j in 3:
			var a:=f+Vector3.UP*(3.65-j*.57)
			var b:=a+Vector3(-.96,-.23,1.43)
			_quad(a,b,b-Vector3.UP*.51,a-Vector3.UP*.51,PAINT if j!=1 else CLOTH)
	tag_flags=finish(base,enamel,318.)
	tag_flags.visible=false

# A single infield batch. The shaded service bays face the start grid.
# The open short side leaves a clear cut-through into the surrounding basin.
func paddock():
	var point:=MX.START+Vector2(-22.,11.)
	var base:=at(point)
	begin()
	for j in 3:
		var pit:=at(point+Vector2(-2.,[-18.,14.,27.][j]))-base
		_tent(pit,-1.,JADE if j==1 else PAINT)
		for i in 3:
			drum(pit.x+3.4+i*.67,pit.z+4.58,pit.y,PAINT if i%2==0 else PIPE)
		crate(pit+Vector3(1.95,0.,-1.23))
		crate(pit+Vector3(.88,0.,-1.38))
		crate(pit+Vector3(1.35,.725,-1.26))
	for side in [-1.,1.]:
		for end in [-1.,1.]:
			var leg:=Vector3(2.2*side,0.,3.65*end)
			_pole(leg-Vector3.UP*.7,leg+Vector3.UP*7.13,.117,PIPE)
			_pole(leg,leg+Vector3(0.,4.22,-7.3*end),.056,TIN)
			_pole(leg,leg+Vector3(-4.4*side,4.22,0.),.063,TIN)
	block(Vector3(0.,4.15,0.),Vector3(5.,.43,7.9),OIL)
	block(Vector3(0.,4.91,0.),Vector3(4.66,1.32,7.57),PAINT)
	block(Vector3(0.,6.12,0.),Vector3(4.26,1.42,7.22),Color('253940'))
	block(Vector3(0.,6.97,0.),Vector3(5.4,.34,8.23),CLOTH)
	for i in 6:
		for side in [-1.,1.]:
			block(Vector3(2.19*side,6.05,1.45*i-3.625),Vector3(.112,1.59,.086),TIN)
	for i in 12:
		_pole(Vector3(-.53,4.35+i*.31,3.92),Vector3(.3,4.35+i*.31,3.92),.023,TIN)
	for x in [-.53,.3]:
		_pole(Vector3(x,4.21,3.92),Vector3(x,7.8,3.92),.046,TIN)
	_pole(Vector3(.45,7.,-.97),Vector3(.45,10.5,-.97),.065,PIPE)
	for i in 3:
		_pole(Vector3(-.23,9.8+i*.25,-.97),Vector3(1.15,9.8+i*.25,-.97),.03,TIN)
	for i in 11:
		var z:=i*6.3-26.
		var a:=at(point+Vector2(7.,z))-base
		_pole(a-Vector3.UP*.34,a+Vector3.UP*1.13,.057,PIPE)
		for k in 2:
			block(a+Vector3(0.,.52+.38*k,3.14),Vector3(.087,.198,6.31),CLOTH if i%2 else PAINT)
	var timing:=finish(base,enamel,466.)
	type_on(timing,"RED BASIN",Vector3(0.,4.91,-3.82),.45)
	type_on(timing,"TIMING",Vector3(2.36,4.88,0.),.57,PI/2.)
	sock(point+Vector2(6.9,-8.5))
