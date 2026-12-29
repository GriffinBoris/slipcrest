extends SceneTree

static var spec = preload("res://tests/RideFixtures.cs").new()
static var BasinCircuitApi = load("res://src/gameplay/BasinCircuit.cs")
static var BasinMxApi = load("res://src/gameplay/BasinMx.cs")
static var CopperRunApi = load("res://src/delivery/CopperRun.cs")
static var FieldGamesApi = load("res://src/delivery/FieldGames.cs")
static var MachineApi = load("res://src/simulation/vehicles/Machine.cs")
const Sand=preload("res://src/simulation/terrain/Sand.cs")
const Machine=preload("res://src/simulation/vehicles/Machine.cs")
const DT=1./120.
# Steer by looking ahead along the bank. The bike moves only through
# normal throttle, brake and steering. No pose or wheel is written here.
func _initialize():
	var s=Sand.new()
	s.haul=CopperRunApi.create()
	var m = MachineApi.Create(s,0,[])
	FieldGamesApi.tune(m,spec.FieldGamesDefault)
	var c = BasinCircuitApi.new()
	m.spawn(BasinMxApi.grid(2))
	c.Reset(BasinMxApi.grid(2))
	var worst:=0.
	var airtime:=0.
	for i in 120*119:
		var p = Vector2(m.p.x,m.p.z)-spec.BasinMxCenter
		var dir:=Vector2(m.basis.z.x,m.basis.z.z)
		var v:=Vector2(m.v.x,m.v.z)
		var edge:=Vector2(0.,clampf(p.y,-80.,80.))
		var radial = p-edge
		var tangent = -radial.normalized().orthogonal()
		var forward = p+tangent*clampf(v.length()*.7,6.,15.)
		edge=Vector2(0.,clampf(forward.y,-80.,80.))
		var target:=edge+edge.direction_to(forward)*42.
		var angle:=dir.angle_to(target-p)
		var steer:=clampf(2.1*angle+.45*m.spin.y,-1.,1.)
		var wanted:=lerpf(18.,12.5,smoothstep(40.,74.,absf(p.y)))
		var speed = m.v.length()
		var accel:=clampf(.19+.22*(wanted-speed),-1.,1.)
		m.step(DT,maxf(0.,accel),maxf(0.,-accel),steer if m.grounded else 0.,0.,0.,false)
		s.settle(DT)
		worst=maxf(worst,absf(radial.length()-42.))
		airtime=maxf(airtime,m.air)
		c.Advance(Vector2(m.p.x,m.p.z),DT,m.disabled<=0.)
		if c.done or worst>20. or m.disabled>0.:break
	print("Pilot passed ",c.passed," splits ",c.splits," max error ",worst," air ",airtime)
	var criteria:=[c.done and c.passed==spec.BasinMxTotal,c.splits.min()>0.,m.crash_count==0,
		airtime>.18,worst<spec.BasinMxWidth,c.elapsed<119.]
	var failures:=criteria.count(false)
	print("Basin ride: ",criteria.size()," checks, ",failures," failures")
	preload("res://tests/fixtures/scene_cleanup.gd").finish(self, int(failures>0))
