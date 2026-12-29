extends SceneTree

# Project the original tree forms from eight directions and from above.
# The far pass can share the same silhouette, shape variation and colours.
const Fixture = preload("res://tests/ForestFixture.cs")
# Each view covers 5:6 of the scene and is stored in a square array layer.
const VIEW := Vector2i(1280,1536)
const TILE := Vector2i(512,512)
const DIRECTION := 8
const MODELS := 6
const HEIGHT := 20.
const CENTER := Vector3(0,9.75,0)

func _initialize():
	root.unfocusable=true
	bake.call_deferred()

func bake():
	var library:MeshLibrary = Fixture.Forms()
	var meshes:=ResourceSaver.save(library,"res://assets/ground/woodland.res",ResourceSaver.FLAG_COMPRESS)
	if meshes!=OK or "--forms" in OS.get_cmdline_user_args():
		quit(0 if meshes==OK else 1)
		return
	var scene := SubViewport.new()
	scene.size=VIEW
	scene.transparent_bg=true
	scene.render_target_update_mode=SubViewport.UPDATE_ALWAYS
	root.add_child(scene)
	var model := MeshInstance3D.new()
	scene.add_child(model)
	var material := ShaderMaterial.new()
	var shader := Shader.new()
	shader.code="""
shader_type spatial;
render_mode unshaded,cull_disabled;
uniform sampler2DArray sprays : repeat_disable,filter_linear_mipmap;

void fragment(){
	vec3 albedo=COLOR.rgb;
	float alpha=1.;
	if(UV2.x>=0.){
		vec4 grain=texture(sprays,vec3(UV,UV2.x));
		albedo=COLOR.rgb*(.34+1.72*grain.r)+vec3(.028,.026,.002)*grain.g*grain.r;
		albedo=mix(albedo,vec3(.207,.118,.046)*grain.r,grain.b);
		alpha=grain.a;
	}
	vec3 n=mat3(INV_VIEW_MATRIX)*NORMAL;
	float depth=abs(dot(n,vec3(0.,1.,0.)));
	ALBEDO=albedo*(.70+.34*depth);
	ALPHA=alpha;
	ALPHA_SCISSOR_THRESHOLD=.43;
}
"""
	material.shader=shader
	material.set_shader_parameter("sprays",load("res://assets/ground/sprigs.png"))
	model.material_override=material
	var camera := Camera3D.new()
	scene.add_child(camera)
	camera.projection=Camera3D.PROJECTION_ORTHOGONAL
	camera.size=HEIGHT
	camera.current=true
	var atlas := Image.create(TILE.x*(DIRECTION+1),TILE.y*MODELS,false,Image.FORMAT_RGBA8)
	for variant in MODELS:
		model.mesh=library.get_item_mesh(variant)
		print("Tree ",variant," bounds ",model.mesh.get_aabb()," triangles ",model.mesh.surface_get_array_index_len(0)/3)
		for d in DIRECTION+1:
			var face:=Vector3.BACK.rotated(Vector3.UP,d*TAU/DIRECTION)
			if d==DIRECTION: face=Vector3.UP
			camera.look_at_from_position(CENTER+face*48.,CENTER,Vector3.FORWARD if d==DIRECTION else Vector3.UP)
			for f in 2:
				await process_frame
				RenderingServer.force_draw(false,1./30.)
			RenderingServer.force_sync()
			var image := scene.get_texture().get_image()
			image.convert(Image.FORMAT_RGBA8)
			image.fix_alpha_edges()
			image.resize(TILE.x,TILE.y,Image.INTERPOLATE_LANCZOS)
			atlas.blit_rect(image,Rect2i(Vector2i.ZERO,TILE),Vector2i(d,variant)*TILE)
	var result := atlas.save_png("res://assets/ground/stands.png")
	scene.free()
	await process_frame
	quit(0 if result==OK else 1)
