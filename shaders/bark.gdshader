shader_type spatial;
// Scanned bark wraps the trunk in whole repeats, so it closes without a seam.
// Alpha marks the cut leaf bases of a palm, which are fibre instead of bark.
uniform sampler2DArray estuary_map : repeat_enable,filter_linear_mipmap_anisotropic;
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
}
void fragment(){
	if(screen_door(FRAGCOORD.xy)<frame.z)discard;
	crown_gain=plant==0?1.:crown_sun(plant,inside,frame.xy,0.,key_ray);
	vec4 wood=texture(estuary_map,vec3(UV,8.));
	vec4 relief=texture(estuary_map,vec3(UV,9.));
	vec4 fibre=texture(estuary_map,vec3(UV*vec2(2.3,.31),6.));
	vec3 ratio=clamp(mix(wood.rgb,fibre.rgb,COLOR.a*.6)/.42,vec3(.35),vec3(1.96));
	ALBEDO=COLOR.rgb*ratio*ratio*(.5+.5*relief.a);
	ROUGHNESS=clamp(wood.a,.68,.97);
	SPECULAR=.2;
	vec3 up=mat3(VIEW_MATRIX)*vec3(0.,1.,0.);
	vec3 side=cross(up,NORMAL);
	NORMAL=normalize(NORMAL+(1.7-.9*COLOR.a)*(side*(relief.x-.5)-up*(relief.y-.5)));
	AO=.55+.45*relief.a;
}
