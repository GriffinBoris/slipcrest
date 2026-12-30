extends SceneTree

# Draw every plant that has a far form from eight sides and from above. One
# pass stores the pigment and a second the normal, the depth and the leaf mask.
# tools/stands.py packs the views into the two atlases and writes the table of
# sizes. Run with a window: tools/godot -s tools/stand_bake.gd
const Fixture = preload("res://tests/ForestFixture.cs")
const Plants = preload("res://src/world/DesertPlants.cs")
const Clumps = preload("res://src/world/Undergrowth.cs")
const SIDES := 8
const LONG := 1280.
const OUT := "res://build/stands"
enum {TREE,COVER,DESERT,GRASS,YUCCA}

const PAINT := """
shader_type spatial;
render_mode unshaded,cull_disabled;
uniform sampler2DArray sprigs : repeat_disable,filter_linear_mipmap;
uniform sampler2D sprays : repeat_disable,filter_linear_mipmap;
uniform sampler2DArray estuary_map : repeat_enable,filter_linear_mipmap;
uniform int kind;
uniform bool wood;
uniform bool form;
uniform float middle;
uniform float extent;
#include "res://shaders/ridge_light.gdshaderinc"
varying float hue;
varying float part;
varying vec3 grown;

void vertex(){
	rim_visibility=1.;
	hue=COLOR.g;
	part=COLOR.b;
	grown=vec3(0.);
	if(kind>=3){
		float rise=VERTEX.y*(kind==4?.39:1.);
		grown=vec3(VERTEX.x,.16+.29*max(0.,rise),VERTEX.z);
		NORMAL=normalize(grown);
	}
}
vec3 encoded(vec3 c){return mix(c/12.92,pow((c+.055)/1.055,vec3(2.4)),step(.04045,c));}
void fragment(){
	vec3 colour=COLOR.rgb;
	float alpha=1.,leaf=1.;
	vec3 n=NORMAL;
	if(kind<=1){
		if(UV2.x<0.){
			vec4 bark=texture(estuary_map,vec3(UV,UV2.x< -1.5?8.:6.));
			vec4 relief=texture(estuary_map,vec3(UV,UV2.x< -1.5?9.:7.));
			vec3 ratio=clamp(bark.rgb/.42,vec3(.35),vec3(1.96));
			colour*=ratio*ratio*(.54+.46*relief.a);
			leaf=0.;
		}else{
			vec4 grain=texture(sprigs,vec3(UV,UV2.x));
			colour=COLOR.rgb*(.34+1.72*grain.r)+vec3(.028,.026,.002)*grain.g*grain.r;
			colour=mix(colour,vec3(.207,.118,.046)*grain.r,grain.b);
			alpha=grain.a;
			if(kind==1){
				float tip=1.-UV.y;
				colour=mix(colour,vec3(.327,.239,.081)*grain.r,clamp((COLOR.g-.044)*tip*.92,0.,.17));
				colour*=.48+.83*tip;
			}
		}
		colour=kind==1?mix(colour,weathered(colour),.30):weathered(colour);
	}else if(kind==2 && wood){
		vec4 bark=texture(estuary_map,vec3(UV,8.));
		vec4 relief=texture(estuary_map,vec3(UV,9.));
		vec4 fibre=texture(estuary_map,vec3(UV*vec2(2.3,.31),6.));
		vec3 ratio=clamp(mix(bark.rgb,fibre.rgb,COLOR.a*.6)/.42,vec3(.35),vec3(1.96));
		colour*=ratio*ratio*(.5+.5*relief.a);
		leaf=0.;
	}else if(kind==2){
		vec4 grain=texture(sprays,UV);
		alpha=grain.a;
		vec3 blade=COLOR.rgb*(.30+1.62*grain.r*grain.r+.22*grain.g);
		colour=mix(blade,vec3(.236,.150,.083)*grain.r,grain.b);
		n=normalize(FRONT_FACING?NORMAL:-NORMAL);
	}else{
		// Half dry. The far form tints each plant from here.
		float dry=clamp(.32+.36*hue,0.,1.);
		colour=mix(vec3(.096,.095,.027),vec3(.54,.329,.108),dry)*COLOR.r;
		if(kind==4){
			vec3 green=part<.3?vec3(.079,.125,.045):vec3(.18,.196,.098);
			if(part>.46 && part<.68)green=vec3(.145,.082,.036);
			colour=mix(green,vec3(.39,.27,.094),dry*.58)*COLOR.r;
			if(part>.9)discard;
		}
	}
	// Alpha marks what was drawn. The colour keeps its gamma curve.
	float depth=.5+.5*(VERTEX.z+middle)/extent;
	ALBEDO=form?encoded(clamp(vec3(.5+.5*n.x,.5+.5*n.y,depth),0.,1.)):colour;
	if(form && leaf<.5)alpha=1.;
	ALPHA=alpha;
	ALPHA_SCISSOR_THRESHOLD=.43;
}
"""

func _initialize():
	root.unfocusable=true
	bake.call_deferred()

# Three tufts of one ground cover, in the size of a single one.
func patch(library:MeshLibrary,kind:int)->ArrayMesh:
	var st:=SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 3:
		var a:=i*2.4
		var basis:=Basis(Vector3.UP,a*3.).scaled_local(Vector3.ONE*(1.-.17*i))
		st.append_from(library.get_item_mesh(6+kind),0,Transform3D(basis,Vector3(cos(a),0.,sin(a))*.21*i))
	return st.commit()

func bake():
	var library:MeshLibrary=Fixture.Forms()
	var args:=OS.get_cmdline_user_args()
	var saved:=OK
	if "--forms" in args or not "--views" in args:
		saved=ResourceSaver.save(library,"res://assets/ground/woodland.res",ResourceSaver.FLAG_COMPRESS)
	if saved!=OK or "--forms" in args:
		quit(int(saved!=OK))
		return
	# Order of the table in stand_forms.gdshaderinc.
	var models:=[]
	for i in 6:models.append([library.get_item_mesh(i),TREE])
	for kind in ["palm","tree"]:models.append([Plants.plant(kind),DESERT])
	models.append([Clumps.foliage(),GRASS])
	models.append([Clumps.brush(),YUCCA])
	for kind in ["bush","creosote","snag"]:models.append([Plants.plant(kind),DESERT])
	for kind in 4:models.append([patch(library,kind),COVER])
	for kind in 2:models.append([library.get_item_mesh(10+kind),COVER])
	models.append([Plants.plant("tamarisk"),DESERT])
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var scene:=SubViewport.new()
	scene.transparent_bg=true
	scene.own_world_3d=true
	scene.render_target_update_mode=SubViewport.UPDATE_ALWAYS
	root.add_child(scene)
	var model:=MeshInstance3D.new()
	scene.add_child(model)
	var camera:=Camera3D.new()
	scene.add_child(camera)
	camera.projection=Camera3D.PROJECTION_ORTHOGONAL
	camera.current=true
	var shader:=Shader.new()
	shader.code=PAINT
	var table:=[]
	for id in models.size():
		var mesh:Mesh=models[id][0]
		model.mesh=mesh
		var coats:=[]
		var wide:=.0
		var top:=.0
		for s in mesh.get_surface_count():
			var coat:=ShaderMaterial.new()
			coat.shader=shader
			coat.set_shader_parameter("kind",models[id][1])
			coat.set_shader_parameter("wood",mesh.get_surface_count()>1 and s==0 or id==12)
			coat.set_shader_parameter("sprigs",load("res://assets/ground/sprigs.png"))
			coat.set_shader_parameter("sprays",load("res://assets/ground/foliage.png"))
			coat.set_shader_parameter("estuary_map",load("res://assets/ground/coast.png"))
			model.set_surface_override_material(s,coat)
			coats.append(coat)
			for v in mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]:
				wide=maxf(wide,Vector2(v.x,v.z).length())
				top=maxf(top,v.y)
		wide*=1.02
		var foot:=-.12 if id<8 else -.04
		var middle:=.5*(top*1.01+foot)
		var half:=.5*(top*1.01-foot)
		table.append({"wide":wide,"middle":middle,"half":half})
		for d in SIDES+1:
			var above:=d==SIDES
			var tall:=wide if above else half
			var unit:=LONG/(2.*maxf(wide,tall))
			scene.size=Vector2i(maxi(16,roundi(2.*wide*unit)),maxi(16,roundi(2.*tall*unit)))
			camera.size=2.*tall
			var face:=Vector3.UP if above else Vector3.BACK.rotated(Vector3.UP,d*TAU/SIDES)
			var center:=Vector3(0.,middle,0.)
			camera.look_at_from_position(center+face*40.,center,Vector3.FORWARD if above else Vector3.UP)
			for form in 2:
				for coat in coats:
					coat.set_shader_parameter("form",form==1)
					coat.set_shader_parameter("middle",40.)
					coat.set_shader_parameter("extent",half if above else wide)
				for f in 2:
					await process_frame
					RenderingServer.force_draw(false,1./30.)
				RenderingServer.force_sync()
				var image:=scene.get_texture().get_image()
				image.convert(Image.FORMAT_RGBA8)
				image.save_png(OUT+"/%d_%d_%d.png"%[id,d,form])
	var file:=FileAccess.open(OUT+"/frames.json",FileAccess.WRITE)
	file.store_string(JSON.stringify(table))
	file.close()
	print("Baked ",table.size()," forms")
	scene.free()
	await process_frame
	quit()
