extends SceneTree
# The sea in the shaders against the sea under the tires, in the same places at the
# same time. Needs a window. No number of the survey may differ either.
const Lab = preload("res://tests/IslandFixture.cs")
const SIZE := Vector2i(192,48)
const PITCH := .3125
const CODE := """
shader_type canvas_item;
#include "res://shaders/island.gdshaderinc"
#include "res://shaders/surf.gdshaderinc"
uniform vec2 at;
uniform float now;
void fragment(){
	vec2 p=at+floor(FRAGCOORD.xy*vec2(.3333334,1.))*.3125;
	float h=base(p),part=mod(floor(FRAGCOORD.x),3.);
	Swell s=sea_at(p,h,shore_at(p),now,0.);
	float n=floor((part<.5?10000.*(h+64.):part<1.5?50000.*(s.level+4.):100000.*s.spill)+.5);
	COLOR=vec4(mod(n,256.),mod(floor(n/256.),256.),floor(n/65536.),255.)/255.;
}"""


func _initialize():
	root.unfocusable = true
	run.call_deferred()


func run():
	Lab.Survey()
	var lab := Lab.new()
	var view := SubViewport.new()
	view.disable_3d = true
	view.size = Vector2i(SIZE.x*3,SIZE.y)
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	var canvas := ColorRect.new()
	canvas.size = view.size
	view.add_child(canvas)
	var mat := ShaderMaterial.new()
	mat.shader = Shader.new()
	mat.shader.code = CODE
	canvas.material = mat
	var spots := []
	# The open coasts from the sand out to deep water, then the lagoon, the flats, the
	# mouth of the river and the open sea.
	for near in [Vector2(2340.,910.),Vector2(2420.,-60.),Vector2(-2280.,1560.),Vector2(-2520.,-640.),Vector2(200.,2230.)]:
		for off in [3.,-20.,-70.,-220.]: spots.append(lab.Offing(near,off))
	spots.append_array([Vector2(-1500.,300.),Vector2(-120.,-1140.),Vector2(-700.,-1080.),Vector2(3300.,0.),Vector2(-3900.,3900.)])
	var count := 0
	var failures := 0
	for k in spots.size():
		var from: Vector2 = spots[k]-Vector2(SIZE)*PITCH*.5
		var now := k*29.5
		mat.set_shader_parameter("at",from)
		mat.set_shader_parameter("now",now)
		for i in 3:
			await process_frame
			RenderingServer.force_draw(false,1./30.)
		var pixels := view.get_texture().get_image()
		var worst := Vector3.ZERO
		for j in SIZE.y:
			for i in SIZE.x:
				var p := from+Vector2(i,j)*PITCH
				var read := []
				for part in 3:
					var c := pixels.get_pixel(3*i+part,j)
					read.append(c.r8+c.g8*256+c.b8*65536)
				# Bilinear filters on the card keep eight bits between two samples of the
				# survey, which moves a steep front by two centimetres.
				var level: float = lab.SeaLevel(p,now)
				var white: float = lab.Spill(p,now)
				var off := Vector2(read[1]*.00002-4.-level,read[2]*.00001-white).abs()
				if off.x>.01 or off.y>.02:
					for d in [Vector2(.02,0.),Vector2(-.02,0.),Vector2(0.,.02),Vector2(0.,-.02)]:
						off.x = maxf(0.,off.x-absf(lab.SeaLevel(p+d,now)-level))
						off.y = maxf(0.,off.y-absf(lab.Spill(p+d,now)-white))
				worst = worst.max(Vector3(absf(read[0]*.0001-64.-lab.Height(p)),off.x,off.y))
				count += 1
		print("  %s bed %.1f mm, level %.1f mm, white water %.3f"%[spots[k].round(),worst.x*1000.,worst.y*1000.,worst.z])
		if worst.x>.02 or worst.y>.015 or worst.z>.03: failures += 1
	view.queue_free()
	await process_frame
	print("Sea match: %d checks, %d failures"%[count,failures])
	quit(int(failures>0))
