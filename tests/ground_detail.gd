extends SceneTree

static var CopperRunApi = load("res://src/delivery/CopperRun.cs")
static var DistrictApi = load("res://src/simulation/terrain/District.cs")
# Render the playable Copper Run scene, without changing the user profile.
# Fixed sites include both a rider's sight line and near-ground grazing angles.
const DT:=1./120.
var demo
var out:=OS.get_environment("GROUND_STILLS")
var checks:=0
var failed:=0
var captures:=0
var profile:="--profile" in OS.get_cmdline_user_args()

func _initialize():
	root.unfocusable=true
	run.call_deferred()

func check(ok:bool,why:String):
	checks+=1
	if not ok:
		printerr("FAIL ",why)
		failed+=1

func bed(p:Vector2,h:float)->Vector3:
	# For cross-build comparison, lock to the original survey, independent
	# of new local relief, and lower the lens to expose the silhouette.
	var floor_y:float=demo.g.sand.base(p.x,p.y) if profile else demo.g.sand.height(p.x,p.y)
	return Vector3(p.x,floor_y+h,p.y)

func place(p:Vector2,axis:Vector2,tag:String,near_ground:=true,drive:=0):
	var g=demo.g
	var dir:=axis.normalized()
	var side:=dir.orthogonal()
	var start:=p+dir*2.7-side*.41 if near_ground else p
	demo.film.spawn(start,atan2(dir.x,dir.y))
	for i in drive:
		g.advance(DT,[[1.,1. if i<104 else 0.,0.,0.,0.,false]])
		CopperRunApi.tick(demo.route, g, DT)
	var m=g.riders[0]
	var eye:=p-dir*1.54+side*.135
	var focus:=p+dir*.21
	if drive:
		var hub:Vector3=m.wheels.back().hit
		eye=Vector2(hub.x,hub.z)+side*1.72-dir*.94
		focus=Vector2(hub.x,hub.z)-dir*.33
	elif not near_ground:
		eye=p-dir*5.2+side*.45
		focus=p+dir*2.4
	var at:=bed(eye,(.58 if drive else .53) if near_ground else 2.46)
	var aim:=bed(focus,.095 if near_ground else .64)
	if profile and near_ground and not drive:
		at=bed(eye,.255)
		aim=bed(focus,.018)
	var floor_y:float=g.sand.height(p.x,p.y)
	for j in 5:
		demo.hud.visible=false
		g.update_scene(.016)
		demo.works.render_live(g,.016)
		demo.film.shot(at,aim,54. if near_ground else 57.)
		await process_frame
		RenderingServer.force_draw(false,1./30.)
	var photo:=root.get_texture().get_image()
	check(photo!=null and photo.get_width()>=1280,tag+" render")
	var field=g.fields[0]
	if tag=="14_wall" or tag=="08_salt":
		var count:int=field.material.get_shader_parameter("column_count")
		check(count==field.gravel.get_shader_parameter("column_count"),tag+" ground and stones use the same rock bases")
		check(count>0 if tag=="14_wall" else count==0,tag+" nearby outcrop streaming")
	if out:
		check(photo.save_png(out.path_join(tag+".png"))==OK,tag+" capture")
	check(is_finite(floor_y) and is_equal_approx(floor_y,g.sand.height(p.x,p.y)),tag+" view leaves contact height unchanged")
	captures+=1
	print(tag," view ",at,"   base ",g.sand.base(p.x,p.y),"   road ",demo.route.track(p.x,p.y),"   yard ",DistrictApi.ground(p.x,p.y))

func run():
	demo=load("res://src/dune_light.tscn").instantiate()
	root.add_child(demo)
	demo.set_physics_process(false)
	demo.set_process(false)
	demo.start(true)
	demo.pause_on_focus_loss=false
	demo.hud.visible=false
	demo.reduced="--balanced" in OS.get_cmdline_user_args()
	demo.quality()
	print("GROUND ready ",root.size," ",DisplayServer.window_get_mode())
	var north:=Vector2(0,1)
	await place(Vector2(-214,-259),north,"01_wells",false)
	await place(Vector2(-217.35,-252),Vector2(.62,1),"02_yard")
	await place(Vector2(-206.7,-170),Vector2(.49,1),"03_road")
	await place(Vector2(-211.8,-174),Vector2(.4,1),"04_verge")
	await place(Vector2(191,-180),north,"05_mx",false)
	await place(Vector2(192.1,-162),north,"06_mx_grit")
	await place(Vector2(335.8,344),Vector2(-.36,1),"07_ore")
	await place(Vector2(11471.,-600.),north,"08_salt")
	await place(Vector2(-137.,-86.),north,"09_dunes")
	await place(Vector2(2.,-35.),north,"10_rut",true,128)
	var site=demo.g.landscape.locate(Vector2i(0,-1000000),demo.g.sand)
	var along:=Vector2(sin(site.yaw),cos(site.yaw))
	await place(site.center-along*28.,along,"13_arch",false)
	await place(site.center+Vector2(cos(site.yaw),-sin(site.yaw))*15.-along*6.9,along,"14_wall")
	await place(Vector2(-214,-255),north,"15_depot_cut",true,146)
	demo.late=true
	demo.apply_light()
	await place(Vector2(191.,-162.),north,"11_track",true,128)
	await place(Vector2(-213.2,-181.),north,"12_twilight",false)
	check(captures==15,"rendered all 15 views")
	print("GROUND ","PASS" if failed==0 else "FAIL"," ",checks," checks, ",failed," failures")
	demo.ending=true
	demo.other_motor.stop()
	demo.g.garage()
	await create_timer(.3).timeout
	demo.free()
	await create_timer(.29).timeout
	quit(int(failed>0))
