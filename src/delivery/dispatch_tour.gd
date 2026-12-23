extends RefCounted
const Job = preload("res://src/delivery/copper_run.gd")
# The preview is five real rides cut together in the same live world. Keep
# cameras on the same absolute path for the original / new comparison.
const STEP:=1./120.
const LENGTH:=2400
var ticks:=0
var g
var job
var scene
var states:=PackedFloat32Array()
var min_eye:=INF
var grip:=0.
var stops:=0
var air:=0.
var crashes:=0
var speed:=0.
const LOCATIONS=["Copper Wells","Service road","Redwind Mill","Iron Cut","Six Pack"]
func setup(game,run=null,assets=null):
	g=game
	job=run
	scene=assets
	g.set_process(false)
	g.ui.visible=false
	g.hud=false
	g.garage()
	g.site=0
	g.weather=1 if "--sunset" in OS.get_cmdline_user_args() else 0
	g.selection=[0,1]
	g.sand.reseed(0)
	g.launch()
	if job:
		Job.attach(job, g)
		job.reset()
	spawn(Vector2(-214.,-262.),0.)

func spawn(p:Vector2,yaw:float):
	g.clear_fall(0)
	g.riders[0].spawn(p,yaw)
	g.cameras[0].initialized=false
	g.cameras[0].portrait(0.)

func drive():
	var gas:=0.
	if ticks<360:
		gas=.65 if ticks>101 else 0.
	elif ticks<648:
		if ticks==360:
			stops=1
			var road:=Vector2(-202.,-167.)
			if job:
				job.truck_s=91.
				job.truck_speed=8.
			spawn(road,.964)
		gas=.72
	elif ticks<1392:
		if ticks==648:
			stops=2
			spawn(Vector2(16.,40.),.068)
	elif ticks<1728:
		if ticks==1392:
			stops=3
			spawn(Vector2(338.,337.),0.)
		gas=.72
	else:
		if ticks==1728:
			stops=4
			spawn(Vector2(-484.,390.),0.)
		gas=1.
	g.advance(STEP,[[gas,0.,0.,0.,0.,false]])
	if job:Job.tick(job, g, STEP)
	var m=g.riders[0]
	air=maxf(air,m.best_air)
	crashes=maxi(crashes,m.crash_count)
	speed=maxf(speed,m.speed())
	ticks+=1

func pos(x:float,y:float,z:float)->Vector3:
	return Vector3(x,g.sand.base(x,z)+y,z)

func shot(eye:Vector3,point:Vector3,fov:float,portrait:=false):
	var c:Camera3D=g.cameras[0]
	c.global_position=eye
	c.look_at(point,Vector3.UP)
	c.fov=fov
	c.portrait(eye.distance_to(point) if portrait else 0.)
	min_eye=minf(min_eye,eye.y-g.sand.height(eye.x,eye.z))
	states.append_array(PackedFloat32Array([eye.x,eye.y,eye.z,point.x,point.y,point.z,fov]))

func present(dt:float):
	g.update_scene(dt)
	if scene:scene.render_live(g,dt)
	var t:=ticks*STEP
	var s:=0.
	if t<=3.:
		s=t/3.
		shot(pos(-210.2-2.*s,1.82+1.1*s,-269.+8.*s*s),pos(-214.,1.78,-260.+10.*s*s),38.)
	elif t<=5.4:
		s=(t-3.)/2.4
		shot(pos(-204.+s*19.,5.46-2.3*s,-179.+s*8.),pos(-196.+s*18.,1.4,-160.+s*11.),39.)
	elif t<=9.1:
		s=(t-5.4)/3.7
		shot(pos(16.5-s*6.,2.07+1.21*s,24.+s*4.),pos(20.,4.56,44.),45.)
	elif t<=11.6:
		s=(t-9.1)/2.5
		shot(pos(21.2+s*2.,2.44,38.4-.61*s),Vector3(24.54,20.61,41.88),33.,true)
	elif t<=14.4:
		s=(t-11.6)/2.8
		shot(pos(333.4+s*6.,2.7+4.3*s,325.+12.*s),pos(337.1,5.63,364.),38.)
	else:
		s=t-14.4
		var rider:Vector3=g.riders[0].p
		var offset:=Vector3(-6.3+1.15*cos(s),1.24+.55*cos(s*1.12),-3.8+1.11*s)
		var eye:=rider+offset
		eye.y=maxf(eye.y,g.sand.base(eye.x,eye.z)+.75)
		shot(eye,rider+Vector3(0.,.16,.29),34.)
	grip=maxf(grip,g.rigs[0].grip_error)

func check():
	var h:=HashingContext.new()
	h.start(HashingContext.HASH_SHA256)
	h.update(states.to_byte_array())
	var ok:bool=stops==4 and speed>45. and min_eye>.22 and grip<.005 and (not job or job.water>.99)
	print('TOUR ','PASS' if ok else 'FAIL',' speed ',speed,' min clearance ',min_eye,' grip ',grip,' flight ',air,' crashes ',crashes,' views ',states.size()/7,' cameras ',h.finish().hex_encode())
	return ok
