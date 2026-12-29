extends SceneTree
# Superseded by tools/sprays.py. Running this replaces the current plant atlas
# with the older 1024 px one.
# Rebuild with tools/godot --headless -s tools/foliage.gd, then reimport.
# Four 512px sprays. Red stores the leaf light, green the waxy midrib,
# blue the proportion of woody stem. All foliage colours are set in 3D.
var atlas := Image.create(1024,1024,false,Image.FORMAT_RGBA8)
var rng := RandomNumberGenerator.new()
var origin := Vector2i.ZERO

func stroke(a: Vector2, b: Vector2, width: float, value: float, wood := false):
	var length := a.distance_to(b)
	var axis := a.direction_to(b)
	var side := axis.orthogonal()
	var reach := ceili(width)
	for i in ceili(length*1.5):
		var t := i/(length*1.5)
		var p := a.lerp(b,t)
		var radius := width*(1.-.47*t if wood else pow(sin(PI*t),.69))
		if radius<.35:continue
		for j in range(-reach,reach+1):
			if absf(j)>radius:continue
			var point := Vector2i((p+side*j).round())
			if point.x<4 or point.y<4 or point.x>=508 or point.y>=508:continue
			var ridge := .14 if j==0 and not wood else .0
			atlas.set_pixelv(point+origin,Color(value*(.87+.13*t+.12*j/radius),ridge,float(wood)))

func spray(tile:int):
	var root := Vector2(256.,505.)
	var stalk := Vector2(0.,-418.)
	stroke(root,root+stalk,4.,.59,true)
	for i in 19:
		var t := (i+.3)/20.
		var s := 1. if i%2==0 else -1.
		var bud := root+stalk*t
		var tip := bud+Vector2(s*(150.+48.*sin(PI*t))*(1.-.64*t*t),-83.-33.*t)*rng.randf_range(.63,1.17)
		var dir := bud.direction_to(tip)
		stroke(bud,tip,2.5,.65,true)
		for k in 8:
			var p := bud.lerp(tip,(k+1.)/8.)
			var along := dir.rotated(rng.randf_range(.31,1.13)*signf(dir.x)*(1. if k%2 else -1.))
			var end := p + along*rng.randf_range(34.,74.)
			stroke(p,end,1.3,.58,true)
			var light := rng.randf_range(.52,1.)*(.87+.13*t)
			for j in 11:
				var v := p.lerp(end,(j+1.)/11.)
				var ray := along.rotated((1. if j%2 else -1.)*rng.randf_range(.48,1.37))
				var blade := ray*rng.randf_range(11.,23.)
				stroke(v,v+blade, rng.randf_range(2.6,4.3) if tile!=2 else 5.9,light*rng.randf_range(.71,1.12))

func frond():
	stroke(Vector2(256,505),Vector2(256,8),6.,.9,true)
	for s in [-1.,1.]:
		for i in 53:
			var t := (i+rng.randf()*.6)/54.
			var bud := Vector2(256.,461.-427.*t)
			var reach := (83.+142.*pow(sin(PI*pow(t,.75)),.72))*(1.-.45*t*t)
			var tip := bud+Vector2(s*reach*rng.randf_range(.73,1.1),-rng.randf_range(25.,66.)*(1.-.61*t))
			var mid := bud.lerp(tip,.55)+Vector2(0.,-rng.randf_range(1.,12.))
			var shade := rng.randf_range(.54,1.)
			stroke(bud,mid,3.9,shade)
			stroke(bud.lerp(mid,.55),tip,3.1,shade*.93)

func _initialize():
	rng.seed=218
	atlas.fill(Color(.52,0,0,0))
	for tile in 4:
		origin=Vector2i(tile%2,tile/2)*512
		if tile==3:frond()
		else:spray(tile)
	quit(atlas.save_png("res://assets/ground/foliage.png"))
