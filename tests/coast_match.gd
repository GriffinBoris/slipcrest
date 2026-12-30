extends SceneTree

const Sand = preload("res://src/simulation/terrain/Sand.cs")
const Lab = preload("res://tests/CoastalFixture.cs")
const SIZE := Vector2i(192, 48)
const BANKS := [Vector2(-8184,-2290),Vector2(-4092,-2056),Vector2.ZERO,
	Vector2(4092,-2564),Vector2(8184,-2494),Vector2(216,-2350),Vector2(0,-2580),
	Vector2(-520,-2747),Vector2(-146,-2512),Vector2(-828,-1749),Vector2(5,-1536),
	Vector2(689,-3072),Vector2(1454,-3016),Vector2(-532,-2500),Vector2(0,-2609),
	Vector2(-542,-2650),Vector2(792,-2470),Vector2(-579,-2835),Vector2(-657,-2728),
	Vector2(512,-2500),Vector2(-2187,-2677),Vector2(1480,-2504),Vector2(716,-2607),Vector2(215,-1760),Vector2(95,-2080),
	Vector2(60,-2600),Vector2(60,-2650),Vector2(-1180,-2700),Vector2(-1180,-2760)]


func _initialize():
	root.unfocusable = true
	run.call_deferred()


func run():
	var world := Sand.new()
	var lab := Lab.new()
	var view := SubViewport.new()
	view.disable_3d = true
	view.size = Vector2i(SIZE.x * 2, SIZE.y)
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	var canvas := ColorRect.new()
	canvas.size = view.size
	view.add_child(canvas)
	var mat := ShaderMaterial.new()
	mat.shader = Shader.new()
	mat.shader.code = """
shader_type canvas_item;
#include "res://shaders/surface.gdshaderinc"
#include "res://shaders/surf.gdshaderinc"
uniform vec2 at;
uniform float seconds;
void fragment(){
	vec2 p=at+floor(FRAGCOORD.xy*vec2(.5,1.))*.3125;
	float h=base(p);
	float inland=coast_material(textureLod(region_layers,coast_uv(p),0.)).y;
	float wave=surf_at(p,h,sets_at(p,inland,reef_exposure(p).y),seconds,0.).level;
	float mm=floor((mod(floor(FRAGCOORD.x),2.)<.5?10000.*(h+32.):50000.*(wave+4.))+.5);
	COLOR=vec4(mod(mm,256.),mod(floor(mm/256.),256.),floor(mm/65536.),255.)/255.;
}"""
	canvas.material = mat
	mat.set_shader_parameter("region_height", world.region_height_texture())
	mat.set_shader_parameter("region_layers", world.region_layers_texture())
	mat.set_shader_parameter("reef_map", world.reef_texture())
	mat.set_shader_parameter("height_tex", world.texture())
	var count := 0
	var failures := 0
	for k in BANKS.size():
		var location: Vector2 = BANKS[k] - Vector2(SIZE) * .15625
		var time := float(k) * 39.5
		mat.set_shader_parameter("at", location)
		mat.set_shader_parameter("seconds", time)
		for i in 3:
			await process_frame
			RenderingServer.force_draw(false, 1./30.)
		var pixels := view.get_texture().get_image()
		var err := Vector2.ZERO
		for j in SIZE.y:
			for i in SIZE.x:
				var point := location + Vector2(i,j) * .3125
				var pixel := pixels.get_pixel(2*i,j)
				var bed := (pixel.r8 + pixel.g8*256 + pixel.b8*65536) * .0001 - 32.
				err.x = maxf(err.x, absf(bed - world.base(point.x,point.y)))
				if point.y < -2080. and point.y > -3072.:
					pixel = pixels.get_pixel(2*i+1, j)
					var wave := (pixel.r8 + pixel.g8*256 + pixel.b8*65536) * .00002 - 4.
					err.y = maxf(err.y,absf(wave - lab.Level(point,time)))
				count += 1
		print("  ", BANKS[k], " worst error (bed, wave) mm ", err * 1000.)
		if err.x > .005 or err.y > .003:
			failures += 1
	view.queue_free()
	await process_frame
	print("Coast match: %d checks, %d failures" % [count, failures])
	quit(int(failures > 0))
