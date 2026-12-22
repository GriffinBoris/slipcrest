extends RefCounted
# Demo district. A single distance field drives the tire-contact and shading
# paths. The route is only bound on the regular, unshifted survey seed.
const KNOTS=preload("res://src/roads.gd").LEGS
const STOPS=[Vector2(-214,-238),Vector2(16,42),Vector2(338,370),Vector2(-484,390)]
const LABEL=["Copper Wells","Redwind Mill","Iron Cut","Six Pack"]
const OFFSET=Vector2(-560.,-368.)
const SIZE=2048
const PLAN=[1,2,0]
const WORK=["Fit the pump belt","Collect the ore samples","Deliver the samples"]
const REST=["Wind pump running","Samples on board","Shift complete"]
const STARTS=[Vector2(-214,-265),Vector2(15,16),Vector2(338,337),Vector2(-484,390)]
const HOLD=1.18
var legs:Array[Curve2D]=[]
var distances:PackedFloat32Array=[]
var main_length:=0.
var grid:=PackedByteArray()
var road_tex:ImageTexture
var paper:ImageTexture
var stage:=0
var progress:=0.
var laps:=0
var best:=INF
var elapsed:=0.
var clean:=true
var notice:=""
var cooldown:=0.
var meter:=0.
var mill_time:=-100.
var water:=0.
var sprint:=false
var tagging:=false
var outside:=false
var passed:=0
var air:=0.
var gate_air:=false
var last_z:=0.
var all_jumps:=0
var stops:Array[Vector3]=[]
var retreat:=0.
var truck_s:=47.
var truck_speed:=8.
var follow_speed:=-1.
var truck_pos:=Vector2.ZERO
var truck_dir:=Vector2.UP
var waiting:=false
var clock:=0.
var rotor:=0.
var spin:=0.
var changed:=false

func _init():
	grid.resize(SIZE*SIZE)
	for leg in KNOTS:
		var line:=Curve2D.new()
		line.bake_interval=2.
		for i in leg.size():
			var a:Vector2=leg[maxi(i-1,0)]
			var b:Vector2=leg[i]
			var c:Vector2=leg[mini(i+1,leg.size()-1)]
			var axis:=a.direction_to(c)*.33
			line.add_point(b,-axis*b.distance_to(a),axis*b.distance_to(c))
		legs.append(line)
		if legs.size()<4:
			distances.append(main_length)
			main_length+=line.get_baked_length()
		var points:=line.get_baked_points()
		for j in range(1,points.size()):
			stamp((points[j-1]-OFFSET)*2.,(points[j]-OFFSET)*2.)
	truck_pos=along(truck_s)
	truck_dir=heading(truck_s)

func stamp(a:Vector2,b:Vector2):
	var path:=b-a
	var lensq:=maxf(.00001,path.length_squared())
	for j in range(floori(minf(a.y,b.y))-16,ceili(maxf(a.y,b.y))+17):
		for i in range(floori(minf(a.x,b.x))-16,ceili(maxf(a.x,b.x))+17):
			var v:=Vector2(i,j)-a
			var d:=(v-path*clampf(path.dot(v)/lensq,0.,1.)).length_squared()
			if d<256. and i>=0 and j>=0 and i<SIZE and j<SIZE:
				var slot:=j*SIZE+i
				grid[slot]=maxi(grid[slot],roundi(255.*(1.-sqrt(d)/16.)))

func texture():
	if not road_tex:
		var scan:=Image.create_from_data(SIZE,SIZE,false,Image.FORMAT_R8,grid)
		scan.generate_mipmaps()
		road_tex=ImageTexture.create_from_image(scan)
	return road_tex

func track(x:float,z:float)->float:
	var u:=(x-OFFSET.x)*2.
	var v:=(z-OFFSET.y)*2.
	if u<0. or v<0. or u>=SIZE-1 or v>=SIZE-1:
		return 0.
	var i:=int(v)*SIZE+int(u)
	var f:=u-int(u)
	return lerpf(lerpf(grid[i],grid[i+1],f),lerpf(grid[i+SIZE],grid[i+SIZE+1],f),v-int(v))/255.

func along(distance:float)->Vector2:
	distance=fposmod(distance,main_length)
	var i:=2 if distance>=distances[2] else (1 if distance>=distances[1] else 0)
	return legs[i].sample_baked(distance-distances[i],true)

func heading(distance:float)->Vector2:
	return along(distance-1.7).direction_to(along(distance+1.7))

func terrain_chart(sand):
	if paper:
		return paper
	var map:=Image.create(256,256,false,Image.FORMAT_RGB8)
	for j in 256:
		for i in 256:
			var p:=Vector2(i*4-575,j*4-337)
			var altitude:float=sand.base(p.x,p.y)
			var sun:float=sand.base(p.x-5.,p.y-4.)-altitude
			var ink:=Color('26373b').lerp(Color('887259'),clampf((altitude-4.)/53.,0.,1.))
			var band:=smoothstep(5.2,6.,fposmod(altitude,6.))
			map.set_pixel(i,j,ink*(.91+.105*clampf(sun,-3.,3.)+.19*band))
	paper=ImageTexture.create_from_image(map)
	return paper

func bind(game):
	game.sand.haul=self
	for field in game.fields:
		for mat in [field.material,field.gravel,field.drift]:
			mat.set_shader_parameter("haul_roads",true)
			mat.set_shader_parameter("road_map",texture())

func reset():
	stage=0
	retreat=0.
	progress=0.
	mill_time=-100.
	water=0.
	elapsed=0.
	clock=0.
	clean=true
	sprint=false
	tagging=false
	outside=false
	cooldown=0.
	notice=""
	passed=0
	air=0.
	rotor=0.
	truck_s=47.
	truck_speed=8.
	follow_speed=-1.
	truck_pos=along(truck_s)
	truck_dir=heading(truck_s)
	waiting=false
	spin=0.
	changed=false

func drop(game,which:int):
	var m=game.riders[0]
	game.clear_fall(0)
	m.spawn(STARTS[which])
	game.cameras[0].initialized=false
	progress=0.
	tagging=false
	outside=false
	sprint=which==3
	clean=false
	gate_air=false
	passed=0
	air=0.
	last_z=m.p.z
	cooldown=1.8
	notice="Six jumps   /   Start straight" if sprint else LABEL[which]

func target()->int:
	if sprint:
		return 3
	return PLAN[stage] if stage<3 else 0

func closest_marker(p:Vector2)->Vector2:
	if sprint:
		return STOPS[3]+Vector2(0.,35.+57.*mini(5,passed))
	if stage==3:
		return STOPS[0]
	var road:=legs[stage]
	var near:=road.get_closest_offset(p)
	if p.distance_to(STOPS[target()])<22.:
		return STOPS[target()]
	return road.sample_baked(minf(near+34.,road.get_baked_length()))

func objective()->String:
	if sprint:
		return "Six Pack    /    %d of 6 jumps    /    %.1f s air"%[passed,air] if passed<6 else "Six Pack complete   /   %.1f s air"%air
	if stage==3:
		return "Shift complete    /    Map for another run"
	return WORK[stage]+"    /    "+LABEL[target()]

func work(p:Vector2,speed:float,grounded:bool,dt:float):
	changed=false
	cooldown=maxf(0.,cooldown-dt)
	if mill_time>=0.:
		water=clampf((clock-mill_time-.56)/5.2,0.,1.)
	if outside:return
	if sprint:
		if passed<6:
			var dz:=p.y-STOPS[3].y
			var dx:=absf(p.x-STOPS[3].x)
			var lip:=34.+57.*passed
			if dx<14. and dz>lip-6. and dz<lip+28. and not grounded:
				gate_air=true
				air+=dt
			if gate_air and grounded and dz>lip+1. and dz<lip+49. and dx<16. and p.y>=last_z:
				gate_air=false
				passed+=1
				changed=true
				if passed==6:
					all_jumps+=1
					notice="Clean line    /    %.1f s in the air"%air
					cooldown=4.
			if dz>lip+49.:
				notice="Missed a jump    /    Retry from the map"
				cooldown=1.
			last_z=p.y
		return
	if stage>=3:
		return
	elapsed+=dt
	meter=p.distance_to(STOPS[target()])
	if grounded and meter<8. and speed<2.22:
		progress=minf(HOLD,progress+dt)
	else:
		progress=0.
	if progress>=HOLD:
		if stage==0:
			mill_time=clock
		notice=REST[stage]
		cooldown=2.7
		changed=true
		stage+=1
		progress=0.
		if stage==3:
			laps+=1
			if clean:
				best=minf(best,elapsed)
		else:
			meter=p.distance_to(STOPS[target()])

func yields_to(rider:Vector2, velocity:Vector2)->bool:
	var gap:=rider-truck_pos
	var lead:=gap.dot(truck_dir)
	var approaching:=velocity.dot(truck_dir)<-2.
	var safe:float=clampf(lead/maxf(3.,truck_speed-velocity.dot(truck_dir)),0.,1.2)
	var sideways:=absf((gap+velocity*safe).cross(truck_dir))
	return lead> -3. and lead< (35. if approaching else 21.) and sideways<3.7

func traffic(dt:float, rider:Vector2, velocity:Vector2, others:Variant=null):
	# Only one simulation chooses when the truck yields. Every other
	# client integrates the same speed between periodic corrections.
	if follow_speed>=0.:
		waiting=follow_speed<.2
	else:
		waiting=yields_to(rider,velocity)
		if others and not waiting:
			for id in others:
				var car=others[id].model
				if yields_to(Vector2(car.p.x,car.p.z),Vector2(car.v.x,car.v.z)):
					waiting=true
					break
	var prefer:=follow_speed if follow_speed>=0. else (0. if waiting else 9.2)
	truck_speed=move_toward(truck_speed,prefer,dt*(7.1 if waiting else 2.1))
	var advance:=truck_speed*dt
	truck_s=fposmod(truck_s+advance,main_length)
	truck_dir=heading(truck_s)
	truck_pos=along(truck_s)+truck_dir.orthogonal()*1.64
	spin+=advance

func tick(game,dt:float):
	clock+=dt
	var m=game.riders[0]
	var p:=Vector2(m.p.x,m.p.z)
	work(p,m.v.length(),m.grounded and m.disabled<=0.,dt)
	var spooked:bool=p.distance_to(Vector2(23.,42.))<5.9 or (p.distance_to(Vector2(23.,42.))<22. and m.speed()>14.)
	retreat=move_toward(retreat,1. if spooked else 0.,dt*(.61 if spooked else .104))
	if not tagging:traffic(dt,p,Vector2(m.v.x,m.v.z),game.session.peers if game.session.playing else null)
	if mill_time>=0.:
		rotor+=dt*smoothstep(0.,1.8,clock-mill_time)*(.72+minf(.78,game.sand.air.length()*.08))
	if tagging or outside:return
	# Protect the main tower legs and the support truck. Soft brush and
	# the slim flexible trail posts remain passable.
	var q:=p-truck_pos
	var v:=truck_dir.orthogonal()
	var point:=truck_pos+truck_dir*clampf(q.dot(truck_dir),-1.43,1.43)+v*clampf(q.dot(v),-.5,.5)
	if q.length_squared()<24.:
		block(m,point,1.02,truck_dir*truck_speed)
	for obstacle in stops:
		var off:=p-Vector2(obstacle.x,obstacle.y)
		if off.length_squared()<obstacle.z*obstacle.z:
			block(m,Vector2(obstacle.x,obstacle.y),obstacle.z,Vector2.ZERO)

func block(m,point:Vector2,radius:float,speed:Vector2):
	var p:=Vector2(m.p.x,m.p.z)-point
	if p.length()>=radius or m.p.y-m.sand.base(m.p.x,m.p.z)>2.55:
		return
	var n:=p.normalized() if p.length()>.001 else Vector2.RIGHT
	m.p+=Vector3(n.x,0.,n.y)*minf(.65,radius-p.length())
	var impact:=n.dot(Vector2(m.v.x,m.v.z)-speed)
	if impact<0.:
		m.v-=Vector3(n.x,0.,n.y)*1.05*impact
		m.impact=maxf(m.impact,minf(1.,absf(impact)/11.))
