extends SceneTree
# Matched open-sand views, locked to the four-metre terrain survey.
var demo
var folder:=OS.get_environment("GROUND_STILLS")
var ok:=true

func _initialize():
	root.unfocusable=true
	run.call_deferred()

func shot(site:Vector2,axis:Vector2,tag:String,h:float,distance:float):
	var dir:=axis.normalized()
	var game=demo.g
	var pos:=site-dir*distance
	var eye:=Vector3(pos.x,game.sand.base(pos.x,pos.y)+h,pos.y)
	var aim:=Vector3(site.x,game.sand.base(site.x,site.y)+(.45 if h>1. else .065),site.y)
	var m:=site+dir*3.4 if h<1. else site
	demo.film.spawn(m,atan2(dir.x,dir.y))
	for k in 6:
		game.update_scene(.016)
		demo.works.render_live(game,.016)
		demo.film.shot(eye,aim,57.)
		await process_frame
		RenderingServer.force_draw(false,1./30.)
	var frame:=root.get_texture().get_image()
	ok=ok and frame.get_width()>=1280
	if folder:ok=ok and frame.save_png(folder.path_join(tag+".png"))==OK
	print(tag," ",site," eye clearance ",eye.y-game.sand.height(pos.x,pos.y))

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
	await shot(Vector2(0.,0.),Vector2.UP,"01_start",2.06,5.)
	await shot(Vector2(-137.,-86.),Vector2.DOWN,"02_edge",.48,1.9)
	await shot(Vector2(96.,184.),Vector2(-.39,1.),"03_bowl",2.41,6.5)
	await shot(Vector2(-337.,225.),Vector2(.31,1.),"04_basin",23.,18.)
	await shot(Vector2(1130.,953.),Vector2(.65,-.47),"05_high",1.85,5.)
	await shot(Vector2(288.,-19.),Vector2(.85,.33),"06_close",.47,1.72)
	await shot(Vector2(225.,223.),Vector2(.32,.88),"07_crest",.53,2.2)
	await shot(Vector2(631.,-435.),Vector2(.64,-.52),"08_wind",4.27,7.)
	demo.late=true
	demo.apply_light()
	await shot(Vector2(-188.,155.),Vector2(.34,.83),"09_sunset",1.53,4.6)
	print("REGIONS ","PASS" if ok else "FAIL")
	demo.ending=true
	demo.other_motor.stop()
	demo.g.garage()
	await create_timer(.32).timeout
	demo.free()
	await create_timer(.32).timeout
	quit(int(not ok))
