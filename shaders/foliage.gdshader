shader_type spatial;
render_mode cull_disabled;
#define THIN_LEAVES
// The far form that continues this plant, and where. Zero keeps the mesh.
uniform int plant=0;
instance uniform float limit=0.;
#define SUN_GAIN clamp(crown_gain/max(.02,ATTENUATION),0.,1.)
varying float crown_gain;
#include "res://shaders/ridge_light.gdshaderinc"
#include "res://shaders/breeze.gdshaderinc"
#include "res://shaders/crown.gdshaderinc"
#include "res://shaders/crossfade.gdshaderinc"
#include "res://shaders/spray.gdshaderinc"
#include "res://shaders/tracks.gdshaderinc"
#include "res://shaders/rain.gdshaderinc"
uniform bool trampled=false;   // Only the copy of a plant that belongs to one camera knows its tracks
varying flat vec3 frame;
varying vec3 inside;

void vertex(){
	if(trampled)VERTEX*=flattened(ridden_down(MODEL_MATRIX[3].xz,.3*length(MODEL_MATRIX[0].xyz))).xyx;
	vec3 at=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	vec3 root=MODEL_MATRIX[3].xyz;
	rim_visibility=ridge_visibility(at,at.y-root.y);
	COLOR.rgb*=mix(1.,.76,drenched(root.xz,150.));
	frame=vec3(length(MODEL_MATRIX[0].xyz),length(MODEL_MATRIX[1].xyz),0.);
	if(limit>0.)frame.z=handover(distance(root.xz,MAIN_CAM_INV_VIEW_MATRIX[3].xz),limit*(IN_SHADOW_PASS && plant<8?SHADOW_SHARE:1.));
	inside=at-root;
	VERTEX+=to_plant(MODEL_MATRIX,plant_sway(plant,root,inside)+leaf_flutter(at,UV2.y*UV2.y));
	if(frame.z>=1.)VERTEX=vec3(0.);
}

void fragment(){
	if(screen_door(FRAGCOORD.xy)<frame.z)discard;
	crown_gain=plant==0?1.:crown_sun(plant,inside,frame.xy,0.,key_ray);
	// Bias towards the finer mip. Coverage is tested, not blended, and a lower
	// threshold in the mip tail keeps distant crowns from thinning out.
	vec3 uv=vec3(UV,UV2.x);
	vec2 dx=dFdx(UV)*.6,dy=dFdy(UV)*.6;
	vec3 px=dFdx(VERTEX),py=dFdy(VERTEX);
	vec4 leaf=textureGrad(sprays,uv,dx,dy);
	float span=length(abs(dx)+abs(dy))*1280.;
	ALPHA=spray_cover(leaf.a,px,py,VIEW);
	ALPHA_SCISSOR_THRESHOLD=mix(.5,.28,smoothstep(1.5,14.,span));
	ALBEDO=spray_pigment(leaf,bounded(COLOR.rgb),vec3(.236,.165,.100));
	// The crown supplies the broad normal. Keep it outside for either face.
	NORMAL=spray_normal(uv,dx,dy,px,py,FRONT_FACING?NORMAL:-NORMAL,VIEW);
	ROUGHNESS=.72;
	SPECULAR=.22;
}
