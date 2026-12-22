extends RefCounted

# The same inputs as tests/mx_launch.gd, with a 3 s lead-in before
# throttle. All camera offsets are metres. The rider and bike share the
# ordinary 120 Hz simulation and 3D presentation.
const STEP := 1./120.
const LEAD := 360
const LENGTH := LEAD+960
var ticks := 0
var depth := 0.
var clearance := 99.
var grip := 0.
var peg := 0.
var states := PackedFloat32Array()
var g

func setup(game):
	g=game
	g.set_process(false)
	g.ui.visible=false
	g.hud=false
	g.garage()
	g.site=0
	g.weather=1 if "--sunset" in OS.get_cmdline_user_args() else 0
	g.selection=[0,1]
	g.sand.reseed(0)
	g.launch()

func drive():
	var i:=ticks-LEAD
	var turn:=.19 if i>90 and i<227 else -.12 if i>399 and i<535 else 0.
	var gas:=1. if i>=32 and i<830 else 0.
	var brake:=1. if i>=32 and i<236 else 0.
	g.advance(STEP,[[gas,brake,turn,0.,0.,false]])
	if i==235:
		depth=g.riders[0].rut_depth
	ticks+=1

func shot(eye: Vector3, aim: Vector3, angle: float):
	var cam: Camera3D=g.cameras[0]
	cam.global_position=eye
	cam.look_at(aim,Vector3.UP)
	cam.fov=angle
	if cam.has_method("portrait"):
		cam.portrait(eye.distance_to(aim))

func present(dt: float):
	g.update_scene(dt)
	var m=g.riders[0]
	var rig=g.rigs[0]
	var cam: Camera3D=g.cameras[0]
	var t:=ticks*STEP
	var p: Vector3=m.p
	var f: Vector3=rig.joints.Helmet.global_position
	var at: Vector3=rig.frame.global_position
	if t<1.6:
		var s:=t/1.6
		shot(p+Vector3(-2.87-.93*s,.08+.18*s,2.6-1.55*s),p+Vector3(0,.18,.03),35.4)
	elif t<3.04:
		var s:=(t-1.6)/1.44
		shot(f+Vector3(1.05+.39*s,.062,1.04-.48*s),f+Vector3(0.,-.15,.028),31.4)
	elif t<4.13:
		var s:=(t-3.04)/1.09
		shot(at+Vector3(1.73+.33*s,.31,-.6-.68*s),at+Vector3(0.,.32,-.44),25.8)
	elif t<5.62:
		var s:=(t-4.13)/1.49
		shot(p+Vector3(3.53+.23*s,.31,-1.75+.76*s),p+Vector3(-.12,.24,-.48),34.5)
	elif t>=8.5:
		var s:=(t-8.5)/2.5
		shot(p+Vector3(-4.67+.79*s,.52-.32*s,-1.48+3.04*s),p+Vector3(0.,.16,-.23),34.1)
	elif cam.has_method("portrait"):
		cam.portrait(0.)
	grip=maxf(grip,rig.grip_error)
	peg=maxf(peg,rig.peg_error)
	var q:=cam.global_position
	clearance=minf(clearance,q.y-g.sand.height(q.x,q.z))
	states.append_array(PackedFloat32Array([p.x,p.y,p.z, m.speed(),m.rut_depth,q.x,q.y,q.z,cam.fov,cam.basis.z.x,cam.basis.z.y,cam.basis.z.z]))

func check() -> bool:
	var m=g.riders[0]
	var passed: bool=m.total>82. and depth>.15 and m.crash_count==0 and m.best_air>.61 and grip<.003 and peg<.003 and clearance>.04
	var digest=HashingContext.new()
	digest.start(HashingContext.HASH_SHA256)
	digest.update(states.to_byte_array())
	print("REEL ", "PASS" if passed else "FAIL", " travel ",m.total," depth ",depth," airtime ",m.best_air," crashes ",m.crash_count," grip ",grip," peg ",peg," eye ",clearance," trace ",digest.finish().hex_encode())
	return passed
