shader_type spatial;
// Scanned bark wraps the trunk in whole repeats, so it closes without a seam.
// Alpha marks the cut leaf bases of a palm, which are fibre instead of bark.
// The far form that continues this plant, and where. Zero keeps the mesh.
uniform int plant=0;
instance uniform float limit=0.;
#define SUN_GAIN clamp(crown_gain/max(.02,ATTENUATION),0.,1.)
varying float crown_gain;
#include "res://shaders/ridge_light.gdshaderinc"
#include "res://shaders/breeze.gdshaderinc"
#include "res://shaders/crown.gdshaderinc"
#include "res://shaders/crossfade.gdshaderinc"
#include "res://shaders/bark.gdshaderinc"
#include "res://shaders/tracks.gdshaderinc"
#include "res://shaders/rain.gdshaderinc"
uniform bool trampled=false;   // As in foliage.gdshader
varying flat vec3 frame;
varying vec3 inside;
// How high up a trunk broke, as in woodland.gdshader, and how far up it a point is.
varying flat float cut;
varying float along;
varying flat float rained;

void vertex(){
	if(trampled)VERTEX*=flattened(ridden_down(MODEL_MATRIX[3].xz,.3*length(MODEL_MATRIX[0].xyz))).xyx;
	vec3 at=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	vec3 root=MODEL_MATRIX[3].xyz;
	rim_visibility=ridge_visibility(at,at.y-root.y);
	rained=drenched(root.xz,200.);
	frame=vec3(length(MODEL_MATRIX[0].xyz),length(MODEL_MATRIX[1].xyz),0.);
	if(limit>0.)frame.z=handover(distance(root.xz,MAIN_CAM_INV_VIEW_MATRIX[3].xz),limit*(IN_SHADOW_PASS && plant<8?SHADOW_SHARE:1.));
	inside=at-root;
	cut=10.*(INSTANCE_CUSTOM.x-floor(INSTANCE_CUSTOM.x+.5));
	along=VERTEX.y*frame.y;
	// The leaves on it lean the same way.
	VERTEX+=to_plant(MODEL_MATRIX,plant_sway(plant,root,inside));
	if(frame.z>=1.)VERTEX=vec3(0.);
}
void fragment(){
	if(screen_door(FRAGCOORD.xy)<frame.z)discard;
	if(cut>0. && along<cut+.16*abs(fract(UV.x*7.)*2.-1.)+.10*abs(fract(UV.x*17.+.3)*2.-1.)-.08)discard;
	crown_gain=plant==0?1.:crown_sun(plant,inside,frame.xy,0.,key_ray);
	vec2 dx=dFdx(UV),dy=dFdy(UV);
	Bark bark=bark_at(UV,8.,dx,dy,VERTEX,dFdx(VERTEX),dFdy(VERTEX),NORMAL,VIEW,mat3(VIEW_MATRIX)*key_ray,.030*(1.-COLOR.a));
	vec4 wood=textureGrad(estuary_map,vec3(bark.uv,8.),dx,dy);
	vec4 fibre=texture(estuary_map,vec3(UV*vec2(2.3,.31),6.));
	ALBEDO=bounded(bark_pigment(mix(wood,fibre,COLOR.a*.6),COLOR.rgb,bark.open));
	crown_gain*=bark.sun;
	NORMAL=unit(mix(bark.normal,NORMAL,COLOR.a*.5),bark.normal);
	AO=bark.open;
	ROUGHNESS=clamp(wood.a,.68,.97);
	SPECULAR=.2;
	DRENCH(rained,.6,.5)
}
