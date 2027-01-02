shader_type spatial;
render_mode cull_disabled;
uniform vec4 riders[12];
uniform int vehicles;
uniform bool understory=false;
uniform float nearness=1.;
#define THIN_LEAVES
#define SUN_GAIN clamp(crown_gain/max(.02,ATTENUATION),0.,1.)
varying float crown_gain;
#include "res://shaders/ridge_light.gdshaderinc"
#include "res://shaders/breeze.gdshaderinc"
#include "res://shaders/crown.gdshaderinc"
#include "res://shaders/crossfade.gdshaderinc"
#include "res://shaders/spray.gdshaderinc"
#include "res://shaders/bark.gdshaderinc"
#include "res://shaders/tracks.gdshaderinc"
// The instance names the plant, the density of its neighbours and the distance
// where the far form takes over. Its colour multiplies the one of the mesh.
// Behind the point of the name is the height where the trunk broke, as a tenth of it in
// metres. Below zero, the distance is where the light form of a broken tree begins.
varying flat vec4 frame;
varying flat vec3 take;    // The pixels from and up to which it is drawn, and where it broke
varying flat vec3 sun;     // In the axes of the plant, which may lie on its side
varying vec3 inside;
// Loose wood: bark of a pine, bark of an alder, and none.
const int SPLIT=25,BARE=27;

void vertex(){
	vec3 root=MODEL_MATRIX[3].xyz;
	if(understory){
		// What a tire has gone over stays down.
		VERTEX*=flattened(ridden_down(root.xz,.3*length(MODEL_MATRIX[0].xyz))).xyx;
		for(int i=0; i<vehicles; ++i){
			vec4 body=riders[i*6];
			vec4 axis=riders[i*6+1];
			vec2 delta=root.xz-body.xz;
			float lay=1.-smoothstep(.08,.64,abs(body.y-root.y-axis.w));
			delta-=axis.xy*clamp(dot(axis.xy,delta),-axis.z,axis.z);
			float r=length(delta);
			float force=lay*(1.-smoothstep(.71*body.w,body.w+.44,r));
			VERTEX.y*=1.-.93*force;
			VERTEX.xz+=transpose(mat2(MODEL_MATRIX[0].xz,MODEL_MATRIX[2].xz))
				*delta*(.52*force*UV2.y/max(.01,r));
		}
	}
	vec3 at=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	vec3 size=vec3(length(MODEL_MATRIX[0].xyz),length(MODEL_MATRIX[1].xyz),length(MODEL_MATRIX[2].xyz));
	int id=int(INSTANCE_CUSTOM.x+.5);
	frame=vec4(float(id),INSTANCE_CUSTOM.y,size.xy);
	inside=VERTEX*size;
	sun=transpose(mat3(MODEL_MATRIX))*key_ray/size;
	if(id<SPLIT)VERTEX+=to_plant(MODEL_MATRIX,plant_sway(id,root,at-root)+leaf_flutter(at,UV2.y));
	rim_visibility=ridge_visibility(at,at.y-root.y);
	float far=distance(root.xz,MAIN_CAM_INV_VIEW_MATRIX[3].xz);
	float over=handover(far,abs(INSTANCE_CUSTOM.z)*nearness*(IN_SHADOW_PASS && !understory?SHADOW_SHARE:1.));
	take=vec3(over,2.,10.*(INSTANCE_CUSTOM.x-float(id)));
	if(INSTANCE_CUSTOM.z<0.)take.xy=vec2(0.,(IN_SHADOW_PASS?1.:over)*(1.-smoothstep(.8*INSTANCE_CUSTOM.w,INSTANCE_CUSTOM.w,far)));
	if(take.x>=1. || take.y<=0.)VERTEX=vec3(0.);
}

void fragment(){
	vec2 dx=dFdx(UV),dy=dFdy(UV);
	vec3 px=dFdx(VERTEX),py=dFdy(VERTEX);
	float door=screen_door(FRAGCOORD.xy);
	if(door<take.x || door>=take.y)discard;
	int id=int(frame.x+.5);
	// Bark tears in tongues, and nothing is left below them.
	if(take.z>0. && inside.y<take.z+(UV2.x<0.?.16*abs(fract(UV.x*7.)*2.-1.)+.10*abs(fract(UV.x*17.+.3)*2.-1.)-.08:0.))discard;
	crown_gain=id>=SPLIT || id>=13 && id<17?1.:crown_sun(id,inside,frame.zw,frame.y,sun);
	float cover=1.;
	float threshold=.43;
	// Leaves have a layer of the artwork. Below zero are the two barks, then grass and split wood.
	if(UV2.x< -3.5 || id==BARE){
		// Its fibres run along it, and every side has a tone of its own.
		float q=UV.x*420.+2.*sin(UV.y*5.+UV.x*60.)+19.*UV2.y;
		vec3 thread=vec3(.34,1.,2.3)*q;
		vec3 fine=1.-smoothstep(vec3(.7),vec3(2.6),vec3(.34,1.,2.3)*420.*length(vec2(dx.x,dy.x)));
		float fibre=dot(sin(thread+vec3(0.,1.7,.4)+1.5*sin(UV.y*vec3(7.,11.,17.))),fine*vec3(.24,.20,.14));
		ALBEDO=mix(vec3(.140,.078,.038),vec3(.40,.262,.140),UV2.y)*(.92+fibre);
		ROUGHNESS=.80;
		SPECULAR=.25;
	}else if(UV2.x< -2.5){
		ALBEDO=COLOR.rgb;
		ROUGHNESS=.72;
		SPECULAR=.20;
	}else if(UV2.x<0.){
		float layer=UV2.x< -1.5 && id!=SPLIT+1?8.:6.;
		Bark bark=bark_at(UV,layer,dx,dy,VERTEX,px,py,NORMAL,VIEW,mat3(VIEW_MATRIX)*key_ray,layer>7.?.040:.026);
		vec4 wood=textureGrad(estuary_map,vec3(bark.uv,layer),dx,dy);
		ALBEDO=bark_pigment(wood,COLOR.rgb,bark.open);
		crown_gain*=bark.sun;
		NORMAL=bark.normal;
		AO=bark.open;
		ROUGHNESS=clamp(wood.a,.65,.97);
		SPECULAR=.20;
	}else{
		// Bias towards the finer mip. Coverage is tested, not blended.
		vec3 uv=vec3(UV,UV2.x);
		vec4 leaf=textureGrad(sprays,uv,dx*.55,dy*.55);
		ALBEDO=spray_pigment(leaf,COLOR.rgb,spray_second(UV2.x));
		if(UV2.x>3.5)ALBEDO*=.48+.83*(1.-UV.y);
		NORMAL=spray_normal(uv,dx*.55,dy*.55,px,py,FRONT_FACING?NORMAL:-NORMAL,VIEW);
		ROUGHNESS=.70;
		SPECULAR=.22;
		float span=768.*length(abs(dx)+abs(dy));
		threshold=mix(.50,.30,smoothstep(2.,16.,span));
		cover=spray_cover(leaf.a,px,py,VIEW);
	}
	ALBEDO=bounded(understory ? mix(ALBEDO,weathered(ALBEDO),.30) : weathered(ALBEDO));
	ALPHA=cover;
	ALPHA_SCISSOR_THRESHOLD=threshold;
}
