extends SceneTree
# Every machine clean, dusty, in fresh and in dried mud and rinsed by a deep
# crossing. Set GRIME_STILLS to a folder to keep the pictures.
# User arguments: machine=0 sky=0 site=28 state=mud ride
const Game = preload("res://src/main.tscn")
# Dust, then mud, dampness, rinsed share and wet height, then the tide line.
const LOOKS := {
	"clean": [0.,Vector4.ZERO,0.],
	"dusty": [.3,Vector4.ZERO,0.],
	"dustier": [.8,Vector4.ZERO,0.],
	"mud": [.15,Vector4(.85,1.,0.,0.),0.],
	"light": [.15,Vector4(.35,1.,0.,0.),0.],
	"dried": [.3,Vector4(.75,0.,0.,0.),0.],
	"flaked": [.3,Vector4(.4,0.,0.,0.),0.],
	"rinsed": [.5,Vector4(.8,.7,1.,.68),.68],
}
var g
var out := OS.get_environment("GRIME_STILLS")
var lens: Camera3D
var failed := 0


func _initialize():
	root.unfocusable=true
	run.call_deferred()


func option(name: String, fallback: String) -> String:
	for word in OS.get_cmdline_user_args():
		if word.begins_with(name+"="): return word.get_slice("=",1)
	return fallback


func shot(label: String, from: Vector3, at: Vector3, fov: float):
	var rig=g.rigs[0]
	lens.fov=fov
	lens.global_position=rig.global_transform*from
	var floor_level: float=g.sand.height(lens.global_position.x,lens.global_position.z)+.25
	lens.global_position.y=maxf(lens.global_position.y,floor_level)
	lens.look_at(rig.global_transform*at)
	for i in 4:
		g.ui.queue_redraw()
		await process_frame
	await RenderingServer.frame_post_draw
	var picture: Image=g.views[0].get_texture().get_image()
	if not out.is_empty() and picture.save_png(out.path_join(label+".png"))!=OK:
		failed+=1


func run():
	g=Game.instantiate()
	g.demo=true
	root.add_child(g)
	g.weather=int(option("sky","0"))
	g.site=int(option("site","23"))
	g.layout=0
	g.prefs.scale=1.
	for kind in option("machine","0,1,2,3,4,5").split(","):
		g.selection[0]=int(kind)
		g.resize()
		g.launch()
		g.set_process(false)
		for i in 420:
			g.advance(1./120.,[[.5 if i<90 else 0.,1. if i>110 else 0.,0.,0.,0.,false]])
			if i%4==3: g.update_scene(1./30.)
		var m=g.riders[0]
		var rig=g.rigs[0]
		var length: float=m.wheelbase
		lens=g.cameras[0]
		lens.cull_mask=1|2|8|16
		for look in option("state",",".join(LOOKS.keys())).split(","):
			var worn: Array=LOOKS[look]
			rig.dust(worn[0])
			rig.soil(worn[1],worn[2])
			var name := "%s_%s"%[kind,look]
			if "close" in OS.get_cmdline_user_args():
				await shot(name+"_wheel",Vector3(1.35+.5*length,.15,-.75*length-.3),Vector3(.2,-.2,-.38*length),34.)
				await shot(name+"_boot",Vector3(1.5+.35*length,.35,.75*length),Vector3(.1,-.05,.1),36.)
			else:
				await shot(name,Vector3(1.75*length,.75,-1.55*length),Vector3(0.,.1,0.),34.)
		g.garage()
	g.free()
	await create_timer(.3).timeout
	print("Grime view: ",failed," failures")
	quit(1 if failed else 0)
