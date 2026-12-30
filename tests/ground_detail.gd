extends SceneTree

# Render fixed close views of every ground material on the shared map. The rider
# profile stays untouched. Set GROUND_STILLS to a folder to keep the pictures.
const Game = preload("res://src/main.tscn")
const DT := 1./120.
# Name, place, heading and how many ticks a machine drives there first.
const SPOTS := [
	["01_dune",Vector2(1376,-740),0.,0],
	["02_dune_rut",Vector2(1376,-740),0.,128],
	["03_dune_wide",Vector2(1430,-611),0.,0],
	["04_beach_wet",Vector2(2410,102.5),0.,0],
	["05_beach_rut",Vector2(2410,102.5),0.,128],
	["06_black_ash",Vector2(-1324,1264),-1.57,0],
	["07_black_ash_rut",Vector2(-1324,1264),-1.57,128],
	["08_turf",Vector2(57,675),0.,0],
	["09_turf_rut",Vector2(57,675),0.,146],
	["10_litter",Vector2(-400,-700),0.,0],
	["11_mud",Vector2(-60,-1100),PI,0],
	["12_mud_rut",Vector2(-60,-1100),PI,128],
	["13_lava",Vector2(-2120,1500),-1.57,0],
	["14_lava_wide",Vector2(-2120,1500),-1.57,0],
	["15_salt",Vector2(-1241,1840),-.5,0],
	["16_sandstone",Vector2(433,1136),0.,0],
	["17_sandstone_wide",Vector2(433,1136),0.,0],
	["18_track",Vector2(-820,1050),2.3,0],
	["19_river_wide",Vector2(-342,-762),-.37,0]
]
var g
var out := OS.get_environment("GROUND_STILLS")
var checks := 0
var failed := 0
var captures := 0


func _initialize():
	root.unfocusable=true
	run.call_deferred()


func check(ok: bool, why: String):
	checks+=1
	if not ok:
		failed+=1
		printerr("FAIL ",why)


func bed(p: Vector2, h: float) -> Vector3:
	return Vector3(p.x,g.sand.height(p.x,p.y)+h,p.y)


# Near views sit just above the grain. A drive leaves fresh ruts and looks
# back at the rear wheel from the side.
func place(p: Vector2, axis: Vector2, tag: String, near := true, drive := 0):
	var dir := axis.normalized()
	var side := dir.orthogonal()
	g.clear_fall(0)
	g.riders[0].spawn(p+dir*2.7-side*.41 if near else p,atan2(dir.x,dir.y))
	g.landscape.follow(g.sand,g.riders)
	for i in drive:
		g.advance(DT,[[1.,1. if i<104 else 0.,0.,0.,0.,false]])
	var eye := p-dir*1.54+side*.135
	var focus := p+dir*.21
	if drive:
		var hit: Vector3=g.riders[0].wheels.back().hit
		var hub := Vector2(hit.x,hit.z)
		eye=hub+side*1.72-dir*.94
		focus=hub-dir*.33
	elif not near:
		eye=p-dir*5.2+side*.45
		focus=p+dir*2.4
	var at := bed(eye,(.58 if drive else .53) if near else 2.46)
	var aim := bed(focus,.095 if near else .64)
	var level: float=g.sand.height(p.x,p.y)
	for i in 5:
		g.update_scene(.016)
		var camera: Camera3D=g.cameras[0]
		camera.look_at_from_position(at,aim,Vector3.UP)
		camera.fov=54. if near else 57.
		await process_frame
		RenderingServer.force_draw(false,1./30.)
	var photo := root.get_texture().get_image()
	check(photo!=null and photo.get_width()>=1280,tag+" render")
	if out:
		check(photo.save_png(out.path_join(tag+".png"))==OK,tag+" capture")
	check(is_finite(level) and is_equal_approx(level,g.sand.height(p.x,p.y)),tag+" view leaves contact height unchanged")
	captures+=1


func run():
	g=Game.instantiate()
	g.demo=true
	root.add_child(g)
	g.set_process(false)
	g.set_physics_process(false)
	g.hud=false
	g.weather=0
	g.launch()
	g.ui.hide()
	for spot in SPOTS:
		await place(spot[1],Vector2(sin(spot[2]),cos(spot[2])),spot[0],not spot[0].ends_with("wide"),spot[3])
	check(captures==SPOTS.size(),"rendered every view")
	print("Ground detail: ",checks," checks, ",failed," failures")
	g.garage()
	await create_timer(.3).timeout
	g.free()
	await create_timer(.3).timeout
	quit(int(failed>0))
