extends SceneTree

# Render fixed close views of every ground material on the shared map. The rider
# profile stays untouched. Set GROUND_STILLS to a folder to keep the pictures.
const Game = preload("res://src/main.tscn")
const DT := 1./120.
const NORTH := Vector2(0,1)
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
	if tag in ["08_salt","10_wall"]:
		var field=g.fields[0]
		var columns: int=field.material.get_shader_parameter("column_count")
		check(columns==field.gravel.get_shader_parameter("column_count"),tag+" ground and stones use the same rock bases")
		check((columns>0)==(tag=="10_wall"),tag+" nearby outcrop streaming")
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
	await place(Vector2(-214,-259),NORTH,"01_wells",false)
	await place(Vector2(-217.35,-252),Vector2(.62,1),"02_yard")
	await place(Vector2(-344,642),Vector2(.49,1),"03_trail")
	await place(Vector2(-344,642),Vector2(.49,1),"04_trail_wide",false)
	await place(Vector2(335.8,344),Vector2(-.36,1),"05_ore")
	await place(Vector2(-137,-86),NORTH,"06_dunes")
	await place(Vector2(2,-35),NORTH,"07_rut",true,128)
	await place(Vector2(1332,-600),NORTH,"08_salt")
	var arch=g.landscape.locate(Vector2i(0,-1000000),g.sand)
	var along := Vector2(sin(arch.yaw),cos(arch.yaw))
	await place(arch.center-along*28.,along,"09_arch",false)
	await place(arch.center+Vector2(along.y,-along.x)*15.-along*6.9,along,"10_wall")
	await place(Vector2(-214,-255),NORTH,"11_depot_cut",true,146)
	check(captures==11,"rendered every view")
	print("Ground detail: ",checks," checks, ",failed," failures")
	g.garage()
	await create_timer(.3).timeout
	g.free()
	await create_timer(.3).timeout
	quit(int(failed>0))
