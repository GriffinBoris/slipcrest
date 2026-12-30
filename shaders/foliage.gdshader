shader_type spatial;
render_mode cull_disabled;
uniform sampler2D sprays : filter_linear_mipmap_anisotropic, repeat_disable;
global uniform vec4 air_mass;
#define THIN_LEAVES
global uniform vec3 key_ray;
// The far form that continues this plant, and where. Zero keeps the mesh.
uniform int plant=0;
instance uniform float limit=0.;
#define SUN_GAIN min(1.,crown_gain/max(.02,ATTENUATION))
varying float crown_gain;
#include "res://shaders/ridge_light.gdshaderinc"
#include "res://shaders/crown.gdshaderinc"
#include "res://shaders/crossfade.gdshaderinc"
varying flat vec3 frame;
varying vec3 inside;

void vertex(){
	vec3 at=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	vec3 root=MODEL_MATRIX[3].xyz;
	rim_visibility=ridge_visibility(at,at.y-root.y);
	frame=vec3(length(MODEL_MATRIX[0].xyz),length(MODEL_MATRIX[1].xyz),0.);
	if(limit>0.)frame.z=handover(distance(root.xz,MAIN_CAM_INV_VIEW_MATRIX[3].xz),limit*(IN_SHADOW_PASS && plant<8?SHADOW_SHARE:1.));
	if(frame.z>=1.)VERTEX=vec3(0.);
	inside=at-root;
	float gust=sin(dot(at.xz,vec2(.39,.61))+TIME*1.29);
	float flutter=sin(dot(at,vec3(.97,1.16,.45))+TIME*2.76);
	float sway=COLOR.a;
	vec2 offset=vec2(.79,.61)*(.064*gust+.023*flutter)*sway*(.5+length(air_mass.zw));
	VERTEX+=transpose(mat3(MODEL_MATRIX))*vec3(offset.x,.012*flutter*sway,offset.y);
}

void fragment(){
	if(screen_door(FRAGCOORD.xy)<frame.z)discard;
	crown_gain=plant==0?1.:crown_sun(plant,inside,frame.xy,0.,key_ray);
	// Bias towards the finer mip. Coverage is tested, not blended, and a lower
	// threshold in the mip tail keeps distant crowns from thinning out.
	vec2 dx=dFdx(UV),dy=dFdy(UV);
	vec4 leaf=textureGrad(sprays,UV,dx*.6,dy*.6);
	float span=length(abs(dx)+abs(dy))*2048.;
	ALPHA=leaf.a;
	ALPHA_SCISSOR_THRESHOLD=mix(.5,.3,smoothstep(1.5,14.,span));
	vec3 blade=COLOR.rgb*(.30+1.62*leaf.r*leaf.r+.22*leaf.g);
	ALBEDO=mix(blade,vec3(.236,.150,.083)*leaf.r,leaf.b);
	// The crown supplies the normal. Keep it on the lit side of either face.
	NORMAL=normalize(FRONT_FACING?NORMAL:-NORMAL);
	ROUGHNESS=.74;
	SPECULAR=.22;
}
