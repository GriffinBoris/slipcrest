extends SceneTree

static var CopperRunApi = load("res://src/delivery/CopperRun.cs")

# Sample the production height functions at scattered world coordinates.
# At each of the original tile periods a repeated bed would score +1.
const Sand = preload("res://src/simulation/terrain/Sand.cs")
const SIZE := Vector2i(160,128)
var failures:=0

func _initialize():
	root.unfocusable=true
	run.call_deferred()

func correlation(a:PackedFloat32Array,b:PackedFloat32Array) -> Vector2:
	var x:=0.
	var y:=0.
	var xx:=0.
	var yy:=0.
	var xy:=0.
	for i in a.size():
		x+=a[i]
		y+=b[i]
		xx+=a[i]*a[i]
		yy+=b[i]*b[i]
		xy+=a[i]*b[i]
	var n:=float(a.size())
	var vx:=maxf(0.,xx-x*x/n)
	var vy:=maxf(0.,yy-y*y/n)
	return Vector2((xy-x*y/n)/sqrt(maxf(1.e-12,vx*vy)),sqrt(vx/n))

func bed_profile(world:Sand,points:PackedVector2Array,shift:Vector2)->PackedFloat32Array:
	var h:=PackedFloat32Array()
	for p in points:
		h.append(world.wind_bed(p.x+shift.x,p.y+shift.y))
	return h

func physical():
	var world:=Sand.new()
	world.haul=CopperRunApi.create()
	var rng:=RandomNumberGenerator.new()
	rng.seed=987118
	var points:=PackedVector2Array()
	for i in 6144:
		points.append(Vector2(rng.randf_range(93.,700.),rng.randf_range(-700.,700.)))
	var base:=bed_profile(world,points,Vector2.ZERO)
	for axis:Vector2 in [Vector2(479,181),Vector2(-181,479),Vector2(211,-117),Vector2(117,211)]:
		var step:=axis*16384./axis.length_squared()
		var stats:=correlation(base,bed_profile(world,points,step))
		print("bed ",step,"  r %.4f   deviation %.3f mm"%[stats.x,1000.*stats.y])
		if stats.y<.014 or absf(stats.x)>.16: failures+=1

func run():
	physical()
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
	var code:=FileAccess.get_file_as_string("res://shaders/sand.gdshader")
	mat.shader.code="shader_type canvas_item;\nrender_mode unshaded;\n"+code.get_slice("void vertex()",0).split("\n",true,2)[2]+"""
uniform vec2 study_shift;
void fragment(){
	vec2 id=floor(FRAGCOORD.xy);
	vec2 q=vec2(grain(id),grain(id+311.))*174.+vec2(-93.4,128.)+study_shift;
	vec4 form=ripple_field(q,0.);
	COLOR=vec4(.5+irregular(q,2.6)*36.,.5+form.z*28.,0.,1.);
}
"""
	plane.material=mat
	mat.set_shader_parameter("sand_table",preload("res://src/rendering/terrain/SandDetail.cs").CreateTable())
	mat.set_shader_parameter("silt_h",preload("res://assets/study/silt_h.jpg"))
	mat.set_shader_parameter("shoal_h",preload("res://assets/study/shoal_h.jpg"))
	mat.set_shader_parameter("wind_forms",preload("res://assets/sand/ripples.png"))
	var base:=[]
	var periods:=[Vector2(1./.67,0.),Vector2(.81,.586)/.483,Vector2(1./.0878,0.),Vector2(.801,.598)/.1167]
	for shift:Vector2 in [Vector2.ZERO]+periods:
		mat.set_shader_parameter("study_shift",shift)
		for frame in 2:
			await process_frame
			RenderingServer.force_draw(false,1./30.)
		var image:=target.get_texture().get_image()
		var h:=[PackedFloat32Array(),PackedFloat32Array()]
		for y in SIZE.y:
			for x in SIZE.x:
				var c:=image.get_pixel(x,y)
				h[0].append((c.r-.5)/36.)
				h[1].append((c.g-.5)/28.)
		if base.is_empty():
			base=h
			continue
		var i:=int(periods.find(shift)>=2)
		var stats:=correlation(base[i],h[i])
		print(["scan","ripple"][i]," ",shift,"  r %.4f   deviation %.3f mm"%[stats.x,1000.*stats.y])
		if absf(stats.x)>.06 or stats.y<.0005: failures+=1
	target.queue_free()
	await process_frame
	print("Sand periods: 8 checks, ",failures," failures")
	quit(int(failures>0))
