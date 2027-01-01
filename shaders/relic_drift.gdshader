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
// Close pictures of what grows and rots on the ground, in the sizes ground.gdshader lays them.
uniform sampler2DArray estuary_map:repeat_enable,filter_linear_mipmap;
varying vec3 cover;        // Turf, litter and mud
varying vec3 world;
varying vec3 cloudy;

void vertex(){
	world=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	FIND_FOOT(world)
	cover=textureLod(island_cover,coarse_uv(world.xz),0.).yzw;
	cloudy=under_clouds(world);
	rim_visibility=ridge_visibility(world,VERTEX.y);
}

void lay(float share,float layer,float size,vec2 dx,vec2 dy,inout vec3 tint,inout vec2 lean){
	if(share<.02)return;
	vec3 uv=vec3(world.xz/size,layer);
	vec3 scan=textureGrad(estuary_map,uv,dx/size,dy/size).rgb/.42;
	vec4 form=textureGrad(estuary_map,uv+vec3(0.,0.,1.),dx/size,dy/size);
	tint+=share*(clamp(mix(scan,scan*scan,.73),.13,3.)*(1.+.5*(form.b-.49))-1.);
	lean+=share*1.72*(form.xy-.5);
}

void fragment(){
	vec3 rag=ragged(world),tint=vec3(1.);
	vec2 dx=dFdx(world.xz),dy=dFdy(world.xz),lean=vec2(0.);
	lay(cover.x,4.,2.,dx,dy,tint,lean);
	lay(cover.y,2.,2.35,dx,dy,tint,lean);
	lay(cover.z,0.,1.3,dx,dy,tint,lean);
	ALPHA=smoothstep(0.,.5,UV2.y*1.5-rag.y)*smoothstep(0.,.12,UV2.y)*mix(.6,1.,smoothstep(.2,.7,UV2.y));
	ALBEDO=bounded(bright*strewn_soil(mix(COLOR.rgb,WOOD_FLOOR,cover.y),rag)*tint*mix(.75,1.,COLOR.a)*cloudy);
	vec3 face=unit(mat3(INV_VIEW_MATRIX)*NORMAL+vec3(lean.x,0.,lean.y),vec3(0.,1.,0.));
	NORMAL=mat3(VIEW_MATRIX)*run_out(face,world,1.-smoothstep(.05,.45,over));
	AO=clamp(COLOR.a,0.,1.)*sky_over(world);
	ROUGHNESS=mix(.96,.6,soak.x);
	SPECULAR=.228;
}
