extends RefCounted
# Small grazing groups and coveys. This motion is local decoration. It
# never moves a machine, edits the ground or consumes the physics RNG.
var home: Vector2
var flee := Vector2.ZERO
var dodge: Array[Vector2] = [Vector2.ZERO,Vector2.ZERO,Vector2.ZERO,Vector2.ZERO,Vector2.ZERO]
var previous := -1.
var alarm := -100.
var seed_id: int
var herd: bool
var flock: bool


func _init(site, anchors: Array):
	seed_id = site.seed_id
	herd = site.wildlife == 2
	flock = site.wildlife == 1
	home = site.center + Vector2.from_angle(site.yaw)*18.
	if site.key.y == -1000000:
		home = anchors[site.key.x]+Vector2(-6. if site.key.x%2==0 else 6.,19.)
		flock = true


func react(time: float, riders: Array) -> bool:
	if time-alarm < 23.:
		return false
	var best := INF
	for m in riders:
		var offset := home-Vector2(m.p.x,m.p.z)
		var speed: float = Vector2(m.v.x,m.v.z).length()
		var d := offset.length()
		if d < best and d < minf(43.,10.+speed*2.7):
			best = d
			# Peel away from the track instead of running ahead of a bike.
			var side := signf(offset.x) if absf(offset.x)>.1 else 1.
			flee = (offset.normalized()+Vector2(side*.92,0.)).normalized()
	if best == INF:
		return false
	alarm = time
	return true


func sidestep(i: int, pos: Vector2, riders: Array, dt: float) -> Vector2:
	# Split the herd around a projected line when a driver catches it.
	var best := 6.
	var move := Vector2.ZERO
	for m in riders:
		var delta := pos-Vector2(m.p.x,m.p.z)
		var speed := Vector2(m.v.x,m.v.z)
		if speed.length_squared()<5. or delta.length_squared()>36.*36.:
			continue
		var lead := clampf(delta.dot(speed)/speed.length_squared(),0.,.53)
		var gap := (delta-speed*lead).length()
		if gap<best:
			best = gap
			var side := speed.normalized().orthogonal()
			move = side*(1. if delta.dot(side)>0. else -1.)*(6.-gap)
	dodge[i] = dodge[i].move_toward(move,dt*(8. if best<6. else 1.3))
	return dodge[i]


func animate(view, terrain, distance: float, riders: Array):
	var now: float = terrain.clock
	var dt := clampf(now-previous,0.,.1)
	previous = now
	var phase := float(seed_id % 641)*.31
	if herd and distance < 160.*160.:
		for i in 3+seed_id%3:
			var age := now-alarm-.13*i
			var offset := Vector2(-2.4*i+.86*(i%2)+2.1,1.69*(i%3)+.53*i)
			var d := flee.rotated(.10*(i-1.5))
			var run := clampf((age-.26)/6.,0.,1.)
			var back := smoothstep(9.,22.,age)
			var excursion := (1.-pow(1.-run,1.65))*(1.-back)
			var pos := home+offset+d*excursion*44.
			pos += sidestep(i,pos,riders,dt)
			var strength := smoothstep(.07,.52,age)*(1.-smoothstep(3.,6.6,age))
			var travel := strength + .48*sin(PI*back)
			var turn := smoothstep(-.03,.53,age)*(1.-smoothstep(20.,22.,age))
			var face := 1.51 + .65*sin(i*2.9+phase)
			var yaw := lerp_angle(face,atan2(d.x,d.y),turn)
			yaw += PI*smoothstep(8.6,10.,age)*(1.-smoothstep(20.,22.,age))
			var watch := smoothstep(-.2,.06,age)*(1.-smoothstep(19.,22.,age))
			var stride := now*8. + 9.*minf(7.,maxf(age,0.)) + phase + 2.17*i
			oryx(view,terrain,pos,yaw,stride,travel,watch,now+phase+2.67*i)
	if flock and distance < 205.*205.:
		for i in 7+seed_id%5:
			var age := now-alarm-.054*((i*5)%11)
			var lift := smoothstep(0.,4.6,age)*(1.-smoothstep(15.,21.,age))
			var progress := clampf(age,0.,21.)
			var arc := progress*(.343+.021*i)
			var origin := home+Vector2(8.,4.)+Vector2.from_angle(i*2.4+phase)*sqrt(i)*1.54
			var dir := flee.rotated(-1.6+.25*i)
			var span := (20.+.38*i)*(1.-smoothstep(14.,21.,age))
			var pt := origin+dir.rotated(arc*.5)*(2.*span*sin(arc*.5))
			var altitude := lift*(12.+i*.81)+2.8*smoothstep(0.,1.1,age)*(1.-smoothstep(1.,4.,age))
			var heading := lerp_angle(phase+i,atan2(dir.x,dir.y)-arc,smoothstep(-.14,.25,age))
			var flap := smoothstep(-.12,.12,age)*(1.-smoothstep(20.5,21.,age))
			bird(view,terrain,pt,altitude,heading,now*19.+phase+i*3.33,flap,1.1)
	# A pair of soaring birds use the warm rising air over each colony.
	for i in 2:
		var angle := phase+now*(.21+.03*i)+.87*i
		var pos := home+Vector2.from_angle(angle)*(34.+12.*i)
		bird(view,terrain,pos,26.+4.*i+2.*sin(angle*2.),-angle,now*9.+phase+i,.14,1.63)


func bird(view, terrain, p: Vector2, height: float, yaw: float, beat: float, strength: float, size: float):
	var glide := smoothstep(4.,11.,height)
	var power := strength*(1.-glide*smoothstep(-.6,.41,sin(beat*.085)))
	var y: float = terrain.base(p.x,p.y)+height+.166+.087*power*cos(beat)
	var frame := Basis(Vector3.UP,yaw)*Basis(Vector3.BACK,.23*glide)
	frame = frame.scaled(Vector3.ONE*size)
	var center := Vector3(p.x,y,p.y)
	view.put("bird",Transform3D(frame,center))
	var angle := .09+power*.95*sin(beat)
	var fold := 1.-smoothstep(0.,.24,height)
	for side: float in [-1.,1.]:
		var wing := Basis(Vector3.UP,side*1.3*fold)*Basis(Vector3.BACK,angle*side)
		wing *= Basis.from_scale(Vector3(side*(1.-.53*fold),1.,1.-.72*fold))
		view.put("wing",Transform3D(frame*wing,center))


func oryx(view, terrain, p: Vector2, yaw: float, beat: float, speed: float, alert: float, phase: float):
	var body := Basis(Vector3.UP,yaw)
	var head := body.z
	var h: float = terrain.base(p.x,p.y)+terrain.sheet(p.x,p.y).x
	var ahead: float = terrain.base(p.x+head.x*.52,p.y+head.z*.52)+terrain.sheet(p.x+head.x*.52,p.y+head.z*.52).x
	body *= Basis(Vector3.RIGHT,atan2(h-ahead,.52)+.088*speed*sin(beat))
	var browse := (1.-alert)*smoothstep(-.72,.06,sin(phase*.92))
	var y := .973+speed*(.06+.122*sin(beat))-.08*browse
	var center := Vector3(p.x,h+y,p.y)
	view.put("oryx",Transform3D(body,center))
	var neck := body*Basis(Vector3.UP,.22*sin(phase*1.34)*(1.-speed))
	neck *= Basis(Vector3.RIGHT,1.92*browse+.071*cos(beat)*speed-.19*alert)
	view.put("neck",Transform3D(neck,center+body*Vector3(0.,.104-.28*browse,.43)))
	for leg in 4:
		var side := -1. if leg%2 else 1.
		var front := 1. if leg<2 else -1.
		var cycle := beat+(.48*side if leg<2 else 3.67+.36*side)
		var hip := center+body*Vector3(.132*side,-.04,.40*front)
		var foot := center+body*Vector3(.147*side,0.,.412*front+.49*speed*sin(cycle))
		foot.y = terrain.base(foot.x,foot.z)+terrain.sheet(foot.x,foot.z).x+.034+speed*.31*maxf(0.,cos(cycle))
		var knee := hip.lerp(foot,.51)+body.z*front*(.089+.096*speed)
		segment(view,"upper",hip,knee,body.x)
		segment(view,"shin",knee,foot,body.x)


func segment(view, key: String, start: Vector3, end: Vector3, across: Vector3):
	var delta := end-start
	var z := across.cross(delta).normalized()
	view.put(key,Transform3D(Basis(delta.cross(z).normalized(),delta,z),start))
