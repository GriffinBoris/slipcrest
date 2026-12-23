extends RefCounted
const Job = preload("res://src/delivery/copper_run.gd")
const Machine=preload("res://src/simulation/vehicles/machine.gd")
const Events=preload("res://src/gameplay/events.gd")
const Parks=preload("res://src/simulation/terrain/parks.gd")
const Circuit=preload("res://src/gameplay/basin_mx.gd")
const MX:=7
var circuit:=Circuit.Run.new()
const Garage = preload("res://src/storage/FieldGarage.cs")
var profile := Garage.new()
var storage: String:
	get: return profile.Storage
	set(value): profile.Storage = value
var dirty: bool:
	get: return profile.Dirty
	set(value): profile.Dirty = value
var save_error: bool:
	get: return profile.SaveError
const FLEET=["MX 450","ATV 700","Sand Rail 1600","Dune Twin 350","Turbo UTV","Trophy Truck","Expedition 4×4"]
const TRIM=["Vehicle","Acceleration","Speed gearing","Engine","Power map","Tires","Suspension","Induction","Paint","Restore defaults"]
const PAINT=["Factory","Ember","Glacier","Volt","Graphite"]
const MENU=["Six Pack","Titan Bowl","Wall Run","Kite Ridge","Salt Flats","Truck tag","Back to district","Red Basin MX"]
const GUIDE=["Link six landings down the marked rhythm lane.","Carve the bowl and earn points for clean rotations.","Carry speed up the face, then turn across the wall.","Use the pennants to line up the stepped jumps.","Test your launch, 0–60 and best speed on the dry lake.","60 seconds. Touch the truck, then evade it. Escape longest to win.","Return to the service lane at Copper Wells.","Two timed laps. Cross each pair of flags in order."]
const HINTS=["Change vehicles here. Every build keeps its own settings.","Pull and throttle response. More can break traction.","Taller gears trade launch force for more wheel speed.","Change the shape of the torque curve.","Set how quickly the motor delivers its power.","Paddles dig in sand. Hardpack rolls better on firm lanes.","Plush absorbs chatter. Firm handles hard landings.","Turbo builds boost. A blower pulls at low revs.","Change graphics on this build.","Return this vehicle to its starting setup."]
const DEFAULT=[0,3,3,0,0,0,0,0,0,0]
const ORIGIN=Vector2(11469.,-450.)
const RADIUS=94.
var builds: Array:
	get: return profile.Builds
var car: int:
	get: return profile.Selected
	set(value): profile.Selected = value
var style=Events.Run.new()
var activity:=-1
var stats := preload("res://src/delivery/FieldSession.cs").new()
var screen:=0
var row:=0
var orbit:=.25
var game
var route
var assets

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
	m.physics.TuneField(v[0],v[1],v[2])

static func redline(m:Machine)->float:
	return m.physics.RedlineMph()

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
	stats.ResetSpeed()

func restore(path: String):
	if profile.Restore(path):
		circuit.best = profile.Record

func save() -> bool:
	return profile.Save(circuit.best)

func edit(delta: int):
	profile.Edit(row, delta)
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
	stats.ResetSpeed()
	assets.ring.visible=k==5
	if k==0 or k==6:
		if k==6:activity=-1
		Job.drop(route, game,3 if k==0 else 0)
		return
	if k==MX:
		var grid:=Circuit.grid(2)
		game.clear_fall(0)
		game.riders[0].spawn(grid)
		game.cameras[0].initialized=false
		circuit.Reset(grid)
		return
	var p:Vector2=ORIGIN if k==5 else Parks.SITES[[0,1,0,2,5][k]]
	game.clear_fall(0)
	game.riders[0].spawn(p)
	game.cameras[0].initialized=false
	if k==5:
		reset_tag()

func reset_tag():
	stats.ResetTag(route, ORIGIN, RADIUS)

func tag_step(dt:float,p:Vector2,vel:Vector2,y:float):
	stats.Tag(route, dt, p, vel, y)

func step(dt:float):
	var m:Machine=game.riders[0]
	stats.Measure(m.physics, style, dt)
	if activity==MX and not circuit.done and not m.parked:
		if circuit.Advance(Vector2(m.p.x,m.p.z),dt,m.disabled<=0.) and circuit.done:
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
