extends SceneTree

static var BasinMxApi = load("res://src/gameplay/BasinMx.cs")
static var ContactBedApi = load("res://src/simulation/terrain/ContactBed.cs")
static var CopperRunApi = load("res://src/delivery/CopperRun.cs")
static var DistrictApi = load("res://src/simulation/terrain/District.cs")

# Read the real shader back on a regular grid at full contact resolution.
# R and B store signed bed height in millimetres. G is the contact survey.
const Sand = preload("res://src/simulation/terrain/Sand.cs")
const Field=preload("res://src/simulation/terrain/TerrainField.cs")
const SIZE:=Vector2i(256,32)
const SITES:=[Vector2(-214,-242),Vector2(-206,-170),Vector2(191,-182),
	Vector2(171,-240),Vector2(337,337),Vector2(1330,-600),Vector2(1010,-560),Vector2(505,-520),Vector2(430,-1340),Vector2(150,-1920),Vector2(70,-2140),Vector2(-137,-86),
	Vector2(-344,642),Vector2(-127,576),Vector2(-910,-545),Vector2(-998,-642),
	Vector2(0,-2562),Vector2(216,-2350),Vector2(-828,-1950),Vector2(-4092,-2340),
	Vector2(4092,-2450),Vector2(-8184,-1973),Vector2(0,-1536),Vector2(-144,-2510)]
var failures:=0

func _initialize():
	root.unfocusable=true
	run.call_deferred()

func run():
	var world:=Sand.new()
	var job = CopperRunApi.create()
	world.haul=job
	var target:=SubViewport.new()
	target.size=SIZE
	target.disable_3d=true
	target.render_target_update_mode=SubViewport.UPDATE_ALWAYS
	root.add_child(target)
	var plane:=ColorRect.new()
	plane.size=SIZE
	target.add_child(plane)
	var mat:=ShaderMaterial.new()
	mat.shader=Shader.new()
	mat.shader.code="""
shader_type canvas_item;
render_mode unshaded;
#include "res://shaders/surface.gdshaderinc"
#include "res://shaders/grade.gdshaderinc"
uniform vec2 anchor;

void fragment(){
	vec2 p=anchor+(floor(FRAGCOORD.xy)-vec2(128.,16.))*.03125;
	float d=lane_distance(p);
	vec2 grade=road_grade(p,d);
	float top=rolling_bed(p,d,0.);
	float h=(sheet(p).x+grounded_sheet(p,0.))*grade.x-grade.y+top;
	float mm=floor(h*1000.+32768.5);
	COLOR=vec4(mod(mm,256.),top*1000.+128.,floor(mm/256.),255.)/255.;
}
"""
	plane.material=mat
	mat.set_shader_parameter("contact_bed",ContactBedApi.survey())
	mat.set_shader_parameter("haul_roads",true)
	mat.set_shader_parameter("region_layers",world.region_layers_texture())
	mat.set_shader_parameter("road_map",job.Texture())
	mat.set_shader_parameter("flow_tex",world.flow_texture())
	mat.set_shader_parameter("relief_tex",world.relief_texture())
	mat.set_shader_parameter("drift_tex",world.drift_texture())
	mat.set_shader_parameter("loam_tex",world.loam_texture())
	mat.set_shader_parameter("region_height",world.region_height_texture())
	var checks:=0
	for site:Vector2 in SITES:
		mat.set_shader_parameter("anchor",site)
		for i in 3:
			await process_frame
			RenderingServer.force_draw(false,1./30.)
		var photo:=target.get_texture().get_image()
		var error:=Vector2.ZERO
		var valid:=0
		for j in SIZE.y:
			for i in SIZE.x:
				var point:=site+Vector2(i-128,j-16)*.03125
				var x:=point.x
				var z:=point.y
				var h:=world.sheet(x,z).x
				var trail: Vector2=Field.Sundial(x,z)
				var d:=minf(8.*(1.-job.track(x,z)),12.*(1.-trail.y))
				var lift = ContactBedApi.lift(x,z,d,DistrictApi.ground(x,z),
					BasinMxApi.prepared(point),world.playa(x,z))
				var sample:=photo.get_pixel(i,j)
				var elevation:=roundf(sample.r*255.)+256.*roundf(sample.b*255.)-32768.
				var observed:=Vector2(elevation,sample.g*255.-128.)
				var expected:=Vector2(h,lift)*1000.
				var delta:=(expected-observed).abs()
				error=error.max(delta)
				valid+=1
		print("  ",site," ",valid," points    max error mm (bed, survey) ",error)
		checks+=1
		if valid!=SIZE.x*SIZE.y or error.x>2. or error.y>1.5:
			failures+=1
			printerr("FAIL survey mismatch at ",site)
	target.queue_free()
	await process_frame
	print("Bed match: ",checks," checks, ",failures," failures")
	quit(int(failures>0))
