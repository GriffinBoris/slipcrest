extends RefCounted
const Machine=preload("res://src/machine.gd")
const Events=preload("res://src/events.gd")
const Parks=preload("res://src/parks.gd")
const Circuit=preload("res://src/basin_mx.gd")
const MX:=7
var circuit:=Circuit.new()
var storage:=""
var dirty:=false
var save_error:=false
const FLEET=["MX 450","ATV 700","Sand Rail 1600","Dune Twin 350","Turbo UTV","Trophy Truck","Expedition 4×4"]
const TRIM=["Vehicle","Acceleration","Speed gearing","Engine","Power map","Tires","Suspension","Induction","Paint","Restore defaults"]
const PAINT=["Factory","Ember","Glacier","Volt","Graphite"]
const STEPS=[7,8,8,5,5,3,3,3,5,1]
const MENU=["Six Pack","Titan Bowl","Wall Run","Kite Ridge","Salt Flats","Truck tag","Back to district","Red Basin MX"]
const GUIDE=["Link six landings down the marked rhythm lane.","Carve the bowl and earn points for clean rotations.","Carry speed up the face, then turn across the wall.","Use the pennants to line up the stepped jumps.","Test your launch, 0–60 and best speed on the dry lake.","60 seconds. Touch the truck, then evade it. Escape longest to win.","Return to the service lane at Copper Wells.","Two timed laps. Cross each pair of flags in order."]
const HINTS=["Change vehicles here. Every build keeps its own settings.","Pull and throttle response. More can break traction.","Taller gears trade launch force for more wheel speed.","Change the shape of the torque curve.","Set how quickly the motor delivers its power.","Paddles dig in sand. Hardpack rolls better on firm lanes.","Plush absorbs chatter. Firm handles hard landings.","Turbo builds boost. A blower pulls at low revs.","Change graphics on this build.","Return this vehicle to its starting setup."]
const DEFAULT=[0,3,3,0,0,0,0,0,0,0]
const ORIGIN=Vector2(11469.,-450.)
const RADIUS=94.
const TIME=60.
var builds:Array=[]
var car:=0
var style=Events.Run.new()
var activity:=-1
var top:=0.
var sixty:=0.
var measuring:=false
var duration:=0.
var tag_left:=TIME
var runner_time:=0.
var swaps:=0
var immunity:=0.
var chase:=true
var result:=""
var field_clock:=0.
var screen:=0
var row:=0
var orbit:=.25
var game
var route
var assets

func _init():
	for i in FLEET.size():
		var v=DEFAULT.duplicate()
		v[0]=i
		if i==6:
			v[3]=1
			v[5]=1
			v[6]=1
			v[8]=1
		builds.append(v)

func init(g,r,w):
	game=g
	route=r
	assets=w

func value(i:int)->String:
	var v=builds[car][i]
	match i:
		0:return FLEET[car]
		1,2:return "%d%%"%(80+10*v)
		3:return game.CHOICES[1][v]
		4:return game.CHOICES[2][v]
		5:return game.CHOICES[0][v]
		6:return game.CHOICES[3][v]
		7:return game.pit.OPTIONS[0][v]
		8:return PAINT[v]
		_:return "Reset"

# Scale once on a freshly constructed machine. The same numbers drive
# launch, clutch torque, shifts and the workshop's gearing readout.
static func tune(m:Machine,v:Array):
	var launch:float=.8+.1*v[1]
	var stretch:float=.8+.1*v[2]
	m.pull*=launch
	m.throttle_rate*=launch
	m.watts*=launch*sqrt(stretch)
	m.gearing/=stretch
	if v[0]==6:
		m.mass*=1.12
		m.inertia*=1.12
		m.damping*=sqrt(1.12)
		m.stiffness*=1.12
		m.gearing*=1.12
		m.air_drag*=1.1
		m.com+=.038

static func redline(m:Machine)->float:
	return 10250./m.RPM_PER_RAD*m.wheels.back().radius/(m.RATIOS[6]*m.gearing)*2.2369363

func install():
	var v:Array=builds[car]
	var model:=mini(car,5)
	game.trims[0][model][1]=v[8]
	game.selection[0]=model
	game.builds[0][model]=[v[5],v[3],v[4],v[6],0]
	# A replacement owns different nodes, suspension and particle banks.
	if game.session.playing:
		game.session.unhook(game)
		game.session.discontinuity(game)
	game.replay.reset()
	game.hunt.reset(0)
	var prior=game.riders[0]
	game.riders[0]=game.replace_player(0,prior)
	var m:Machine=game.riders[0]
	m.equip([v[7],0,0,0,0,0,0,v[8]])
	tune(m,v)
	m.spawn(Vector2(m.p.x,m.p.z),atan2(m.basis.z.x,m.basis.z.z))
	if game.session.playing:
		game.session.link.mine=game.session.profile(game)
	if game.fields.is_empty():return
	game.rigs[0].paint(v[8])
	game.rigs[0].graphics(v[8])
	game.rigs[0].frame.position.y=-m.com
	if car==6:
		assets.expedition(game.rigs[0])
	game.rigs[0].sync()
	game.fields[0].sync(m.p)
	game.cameras[0].initialized=false
	game.cameras[0].portrait(0.)
	game.look_inputs[0]=[Vector2.ZERO,false]
	if not game.motors[0].players.is_empty():game.motors[0].set_frozen(screen!=0)
	style=Events.Run.new()
	measure_reset()

func measure_reset():
	top=0.
	sixty=0.
	duration=0.
	measuring=false

# A small, versioned profile owned by this prototype. Only validated
# numeric fields cross the boundary into the machine constructor.
static func valid_build(v:Array) -> bool:
	if v.size()!=STEPS.size():return false
	for i in STEPS.size():
		if not (v[i] is float or v[i] is int):return false
		if not is_finite(v[i]) or v[i]!=int(v[i]) or v[i]<0 or v[i]>=STEPS[i]:return false
	return true

func restore(path:String):
	storage=path
	if not FileAccess.file_exists(path):return
	var file:=FileAccess.open(path,FileAccess.READ)
	if not file or file.get_length()>4096:return
	var doc=JSON.parse_string(file.get_as_text())
	if not doc is Dictionary or doc.get("version")!=1:return
	var values=doc.get("garage")
	if not values is Array or values.size()!=FLEET.size():return
	var converted:=[]
	for k in FLEET.size():
		if not values[k] is Array or not valid_build(values[k]) or values[k][0]!=k:return
		converted.append(values[k].map(func(x):return int(x)))
	var vehicle=doc.get("selected")
	var best=doc.get("mx",0.)
	if not (vehicle is float or vehicle is int) or vehicle<0 or vehicle>=FLEET.size() or int(vehicle)!=vehicle:return
	builds=converted
	car=int(vehicle)
	if (best is float or best is int) and best>0. and best<86400.:circuit.best=best

func save() -> bool:
	if storage.is_empty() or not dirty:return true
	var tmp:=storage+".tmp"
	var file:=FileAccess.open(tmp,FileAccess.WRITE)
	save_error=true
	if not file:return false
	file.store_string(JSON.stringify({"version":1,"garage":builds,"selected":car,"mx":circuit.best}))
	file.flush()
	if file.get_error()!=OK:return false
	file.close()
	if DirAccess.rename_absolute(ProjectSettings.globalize_path(tmp),ProjectSettings.globalize_path(storage))!=OK:return false
	dirty=false
	save_error=false
	return true

func edit(delta:int):
	dirty=true
	if row==0:
		car=posmod(car+delta,FLEET.size())
	elif row==TRIM.size()-1:
		var fresh=DEFAULT.duplicate()
		fresh[0]=car
		if car==6:fresh=[6,3,3,1,0,1,1,0,1,0]
		builds[car]=fresh
	else:
		builds[car][row]=posmod(builds[car][row]+delta,STEPS[row])
	install()
	if activity==MX:
		visit(MX)

func visit(k:int):
	if game.session.playing:
		game.session.unhook(game)
		game.session.discontinuity(game)
	game.replay.discontinuity()
	activity=k
	route.outside=k in [1,2,3,4,5,MX]
	route.sprint=false
	route.tagging=false
	route.clean=false
	route.progress=0.
	route.cooldown=0.
	style=Events.Run.new()
	measure_reset()
	field_clock=0.
	result=""
	assets.ring.visible=k==5
	if k==0 or k==6:
		if k==6:activity=-1
		route.drop(game,3 if k==0 else 0)
		return
	if k==MX:
		var grid:=Circuit.grid(2)
		game.clear_fall(0)
		game.riders[0].spawn(grid)
		game.cameras[0].initialized=false
		circuit.reset(grid)
		return
	var p:Vector2=ORIGIN if k==5 else Parks.SITES[[0,1,0,2,5][k]]
	game.clear_fall(0)
	game.riders[0].spawn(p)
	game.cameras[0].initialized=false
	if k==5:
		reset_tag()

func reset_tag():
	tag_left=TIME
	runner_time=0.
	chase=true
	swaps=0
	immunity=0.
	route.tagging=true
	route.truck_pos=ORIGIN+Vector2(0.,19.)
	route.truck_dir=Vector2(0.,1.)
	route.truck_speed=6.
	route.waiting=false

func tag_step(dt:float,p:Vector2,vel:Vector2,y:float):
	if tag_left<=0.:return
	var step:=minf(dt,tag_left)
	tag_left=maxf(0.,tag_left-step)
	immunity=maxf(0.,immunity-step)
	if not chase:runner_time+=step
	var pos:Vector2=route.truck_pos
	var gap:=p-pos
	var offset:=pos-ORIGIN
	var angle:=tag_left*.53
	var axis:Vector2=route.truck_dir
	var aim:=gap+vel.limit_length(25.)*clampf(gap.length()*.023,0.,.65)
	if chase:
		var away:Vector2=-gap.normalized()
		aim=away*1.15+away.orthogonal()*.58*sin(angle)+Vector2.from_angle(angle)*.6
		aim=aim.lerp(-offset.normalized()+offset.normalized().orthogonal()*.62,smoothstep(35.,69.,offset.length()))
	var change:=axis.angle_to(aim)
	axis=axis.rotated(clampf(change,-step*2.15,step*2.15))
	var want:float=(12.8 if chase else 21.1)*(1.-.68*smoothstep(.45,2.52,absf(change)))
	route.truck_speed=move_toward(route.truck_speed,want,dt*10.5)
	route.truck_dir=axis
	route.truck_pos=ORIGIN+(offset+axis*route.truck_speed*step).limit_length(RADIUS-3.)
	route.spin+=step*route.truck_speed
	if gap.length()<3.45 and y<2.22 and immunity<=0.:
		swaps+=1
		chase=not chase
		immunity=2.7
		route.notice="You're it!" if chase else "Tagged!   /   Get away"
		route.cooldown=1.48
	if tag_left<=0.:
		result=("You win" if runner_time>TIME*.5 else ("Tie" if absf(runner_time-TIME*.5)<.001 else "Truck wins"))+"    /    %.1f s free    /    %d tags"%[runner_time,swaps]
		route.truck_speed=0.

func step(dt:float):
	var m:Machine=game.riders[0]
	game.event.style(style,m,dt)
	var speed:=Vector2(m.v.x,m.v.z).length()*2.2369363
	top=maxf(top,speed)
	if not measuring and speed<1.2 and m.throttle>.008:
		measuring=true
		duration=0.
	if measuring:
		duration+=dt
		if speed>=60.:
			sixty=duration if sixty==0. else minf(sixty,duration)
			measuring=false
		elif speed<.12 and m.throttle<.1:
			measuring=false
	field_clock+=dt
	if activity==MX and not circuit.done and not m.parked:
		if circuit.advance(Vector2(m.p.x,m.p.z),dt,m.disabled<=0.) and circuit.done:
			dirty=true
			save()
	if activity==5:
		var p:=Vector2(m.p.x,m.p.z)
		if p.distance_to(ORIGIN)>RADIUS:
			var n:=(p-ORIGIN).normalized()
			var q:=ORIGIN+n*(RADIUS-.7)
			m.spawn(q,atan2(-n.x,-n.y))
			route.notice="Out of bounds   /   Turned around"
			route.cooldown=1.4
			p=q
		tag_step(dt,p,Vector2(m.v.x,m.v.z),m.p.y-m.sand.base(p.x,p.y))
