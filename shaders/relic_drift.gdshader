shader_type spatial;
render_mode depth_draw_never;
#include "res://shaders/clouds.gdshaderinc"
#define SUNLIT_GROUND vec3(.365,.385,.40)
#define LAID_SOIL 1.
#include "res://shaders/ridge_light.gdshaderinc"
#include "res://shaders/foothold.gdshaderinc"
// Loose ground banked against a landmark. The wear in UV2 is how much of it is
// left, so its last grains lie scattered over whatever ground is there. Vertex colour
// is the ground's own.
uniform float bright=.95;
varying vec3 world;
varying vec3 cloudy;

void vertex(){
	world=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	FIND_FOOT(world)
	cloudy=under_clouds(world);
	rim_visibility=ridge_visibility(world,VERTEX.y);
}

void fragment(){
	vec3 rag=ragged(world);
	ALPHA=smoothstep(0.,.5,UV2.y*1.5-rag.y)*smoothstep(0.,.12,UV2.y)*mix(.6,1.,smoothstep(.2,.7,UV2.y));
	ALBEDO=bounded(bright*strewn_soil(COLOR.rgb,rag)*mix(.75,1.,COLOR.a)*cloudy);
	vec3 face=unit(mat3(INV_VIEW_MATRIX)*NORMAL,vec3(0.,1.,0.));
	NORMAL=mat3(VIEW_MATRIX)*run_out(face,world,1.-smoothstep(.05,.45,over));
	AO=clamp(COLOR.a,0.,1.)*sky_over(world);
	ROUGHNESS=mix(.96,.6,soak.x);
	SPECULAR=.228;
}
