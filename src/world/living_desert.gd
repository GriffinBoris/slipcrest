extends Node3D
const Atlas = preload("res://src/world/desert_map.gd")
const Shapes = preload("res://src/world/desert_fauna.gd")
const Wildlife = preload("res://src/world/wildlife.gd")
const Dust = preload("res://src/rendering/effects/SprayFrame.cs")
const MOBILE := ["oryx","neck","upper","shin","bird","wing","balloon0","balloon1","balloon2","tumbleweed"]
const WHIRLS := 4
const PUFFS := 56
var chart := Atlas.new()
var placed := -1
var groups := {}
var meshes := {}
var still := []
var airborne := MultiMesh.new()
var moving := {}
var last_frame := []
var wings := AudioStreamPlayer.new()
var water_job
var visitors=Wildlife.new({"key":Vector2i(1,1),"seed_id":596,"center":Vector2(24.,42.),"yaw":0.,"wildlife":2},[])


func _ready():
	wings.stream = preload("res://assets/audio/wings.wav")
	add_child(wings)
	var builder := Shapes.new()
	var library := builder.build()
	builder.animals()
	builder.free()
	for key in library:
		var multi := MultiMesh.new()
		batch(multi,library[key])
		meshes[key] = multi
		if not key in MOBILE:
			still.append(key)
	var puff := QuadMesh.new()
	var dust := ShaderMaterial.new()
	dust.shader = preload("res://shaders/plume.gdshader")
	puff.material = dust
	batch(airborne,puff,true)


func batch(multi: MultiMesh, mesh: Mesh, dust := false):
	multi.transform_format = MultiMesh.TRANSFORM_3D
	multi.use_custom_data = dust
	multi.mesh = mesh
	multi.instance_count = WHIRLS*PUFFS if dust else 8
	multi.visible_instance_count = 0
	var renderer := MultiMeshInstance3D.new()
	renderer.multimesh = multi
	if dust:
		renderer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(renderer)


func clear():
	wings.stream_paused = false
	wings.stop()
	for multi in meshes.values():
		multi.visible_instance_count = 0
	airborne.visible_instance_count = 0
	groups.clear()
	chart = Atlas.new()
	placed = -1
	moving = {}
	last_frame = []


func put(key: String, frame: Transform3D):
	if not moving.has(key):
		moving[key] = []
	moving[key].append(frame)


func upload(keys: Array, samples: Dictionary):
	for key in keys:
		var multi: MultiMesh = meshes[key]
		var poses: Array = samples.get(key,[])
		if poses.size() > multi.instance_count:
			multi.instance_count = poses.size()*2
		for i in poses.size():
			multi.set_instance_transform(i,poses[i])
		multi.visible_instance_count = poses.size()


func display(frame: Array):
	if not frame.is_empty():
		upload(MOBILE,frame[0])
		frame[1].draw(airborne)


func place(eyes: Array):
	var scenery := {}
	for key in groups.keys():
		if not chart.active.has(key):
			groups.erase(key)
	for site in chart.active.values():
		if site.wildlife and not groups.has(site.key):
			groups[site.key] = Wildlife.new(site,chart.anchors)
		var distance := Atlas.distance_sq(site.center,eyes)
		for item in site.landmarks:
			var name_id: String = item[0]
			if name_id in ["bush","stone"] and distance>235.*235.:
				continue
			if not scenery.has(name_id):
				scenery[name_id] = []
			scenery[name_id].append(item[1])
	upload(still,scenery)


func nearby(p: Vector3) -> String:
	var best := 52.*52.
	var label := ""
	for site in chart.active.values():
		var d := Vector2(p.x,p.z).distance_squared_to(site.center)
		if d < best:
			label = site.title
			best = d
	return label


func sync(g):
	chart = g.landscape
	var eyes := []
	for i in g.active:
		var p: Vector3 = g.riders[i].p
		eyes.append(Vector2(p.x,p.z))
	var riders: Array = g.riders.duplicate()
	if g.session.playing:
		if is_instance_of(g.session,g.GroupRide):
			for peer in g.session.peers.values():
				riders.append(peer.model)
		elif g.session.remote:
			riders.append(g.session.remote)
			eyes.append(Vector2(g.session.remote.p.x,g.session.remote.p.z))
	if not g.audio_on:
		wings.stop()
	step(g.sand,g.wild,eyes,riders,g.audio_on,g.active==2)


func step(terrain, wild: Vector2, eyes: Array, riders: Array, sound := false, stereo := false):
	if chart.world_seed != terrain.world_seed:
		groups.clear()
		chart.reset(terrain,wild)
	chart.refresh(terrain,eyes)
	if placed != chart.revision:
		place(eyes)
		placed = chart.revision
	# Replay borrows these arrays. Each new frame owns a fresh set.
	moving = {}
	var dust := Dust.new()
	for site in chart.active.values():
		if site.wildlife:
			var group: Wildlife = groups[site.key]
			var dist := Atlas.distance_sq(group.home,eyes)
			if dist < 336.*336.:
				if group.react(terrain.clock,riders) and group.flock and sound and dist<52.*52.:
					wings.bus = "Master" if not stereo else ("Main left" if group.home.distance_squared_to(eyes[0])==dist else "Main right")
					wings.volume_db = -6.-sqrt(dist)*.16
					wings.pitch_scale = .87+.031*(site.seed_id%9)
					wings.play()
				group.animate(self,terrain,dist,riders)
		if site.style in [Atlas.STEPPE,Atlas.SCREE,Atlas.ARCH]:
			tumble(site,terrain,eyes)
		if site.balloon and not terrain.storm:
			balloon(site,terrain)
		if site.whirlwind and dust.Count < WHIRLS*PUFFS:
			whirl(dust,site,terrain,eyes)
	if water_job and Atlas.distance_sq(Vector2(23.,42.),eyes)<118.*118.:
		var t:float=water_job.clock
		for k in 3:
			var drink:float=smoothstep(0.,1.,water_job.water)*smoothstep(1.5,10.+1.92*k,t-water_job.mill_time)
			var ease:float=drink*(1.-water_job.retreat)
			var dst:=Vector2(22.26+1.26*k,40.19-.32*(k%2))
			var start:=Vector2(27.32+2.3*k,26.3-2.81*k)
			var pt:=start.lerp(dst,ease)
			var facing:=atan2(dst.x-start.x,dst.y-start.y)*(1.-smoothstep(.89,1.,ease))
			var walk:float=sin(ease*PI)
			facing+=PI*smoothstep(.05,.63,water_job.retreat)
			visitors.oryx(self,terrain,pt,facing,t*8.+k*2.,walk*.54,clampf(water_job.retreat,0.,1.),t+2.2*k)
	last_frame = [moving,dust]
	display(last_frame)


func balloon(site, terrain):
	var t: float = terrain.clock
	var phase := float(site.seed_id%331)*.15
	var p: Vector2 = site.center
	if site.key.y == -1000000:
		p = chart.anchors[site.key.x]+Vector2(22.,193.)
	var h: float = terrain.base(p.x,p.y)+33.+8.*sin(.073*t+phase)
	p += Vector2(18.*sin(t*.039+phase),18.*cos(t*.054+phase))
	var rotation := Basis(Vector3.UP,t*.025+phase)*Basis(Vector3.BACK,.036*sin(t*.51+phase))
	put("balloon"+str(site.seed_id%3),Transform3D(rotation,Vector3(p.x,h,p.y)))


func whirl(dust, site, terrain, eyes: Array):
	var t: float = terrain.clock
	var phase := float(site.seed_id%405)*.148
	var origin: Vector2 = site.center
	if site.key.y == -1000000:
		origin = chart.anchors[site.key.x]+Vector2(-42.,211.)
	var p: Vector2 = origin+Vector2(41.*sin(t*.08+phase),26.*cos(t*.12+phase))
	var distance := sqrt(Atlas.distance_sq(p,eyes))
	var density := smoothstep(9.,30.,distance)*(1.-smoothstep(326.,475.,distance))
	if density <= .001:
		return
	var base := Vector3(p.x,terrain.base(p.x,p.y),p.y)
	var air: Vector3 = terrain.air.limit_length(8.)
	var scale_factor := 1.3 if terrain.storm else .86+.28*sin(t*.25+phase)
	for i in PUFFS:
		var f := fposmod(i*.618+t*.22,1.)
		var angle := i*2.396+t*4.-f*7.3+phase
		var tube := Vector3(cos(angle),0.,sin(angle))*(.69+f*f*5.3)
		var center := base+(tube+Vector3.UP*24.*f+air*f*f*1.7)*scale_factor
		var size := (3.8+10.*f)*scale_factor
		var depth := density*.34*(1.-smoothstep(.44,1.,f))
		dust.add(center,Vector3(size,size,1.),Color(fposmod(i*.337,1.),fposmod(i*.855,1.),f,depth))


func tumble(site, terrain, eyes: Array):
	# Advect thistles with the same integrated gusts as the sand. Each
	# travels one cell before it fades, well outside its usual patch.
	var along := Vector2(terrain.DOWNWIND.x,terrain.DOWNWIND.z)
	var across := along.orthogonal()
	var wind: Vector4 = terrain.wind_frame
	for i in 2:
		var offset: float = (site.seed_id%179)+i*43.
		var distance := fposmod(wind.x*(.76+.11*i)+offset,226.)-113.
		var p: Vector2 = site.center+along*distance+across*(wind.y+sin(distance*.14+offset)*1.6)
		var range_sq := Atlas.distance_sq(p,eyes)
		if range_sq>107.*107.:
			continue
		var fade := (1.-smoothstep(89.,113.,absf(distance)))*(1.-smoothstep(76.,107.,sqrt(range_sq)))
		if fade < .055:
			continue
		var factor := fade*(.71+.42*i)
		var bounce := absf(sin(distance*1.83))*(.06+absf(wind.z)*.019)
		var y: float = terrain.base(p.x,p.y)+.39*factor+bounce
		var axis := Vector3(along.y,0.,-along.x).normalized()
		var basis := Basis(axis,distance/(.39*(.71+.42*i)))*Basis(Vector3.UP,offset+distance*.36)
		put("tumbleweed",Transform3D(basis.scaled(Vector3.ONE*factor),Vector3(p.x,y,p.y)))
