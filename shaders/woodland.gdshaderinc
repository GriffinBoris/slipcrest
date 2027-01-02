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
#include "res://shaders/rain.gdshaderinc"
// The instance names the plant, the density of its neighbours and the distance
// where the far form takes over. Its colour multiplies the one of the mesh.
varying flat vec4 frame;
varying flat float take;
varying vec3 inside;
#ifdef FELLED
// Behind the point of the name is the height where the trunk broke, as a tenth of it in
// metres. Below zero, the distance is where the light form of a broken tree begins.
varying flat vec3 rest;    // The pixels up to which it is drawn, where it broke and how wet it is
varying flat vec3 sun;     // In the axes of the plant, which may lie on its side
#define SUN sun
// Loose wood: bark of a pine, bark of an alder, none, and the husk of a palm.
const int SPLIT=25,BARE=27,HUSK=28;

// From -1 to 1, and different at every whole number.
float streak(float x){
	vec2 at=fract(sin(vec2(floor(x),floor(x)+1.)*12.9898)*43758.5453);
	return 2.*mix(at.x,at.y,smoothstep(0.,1.,fract(x)))-1.;
}
#else
#define SUN key_ray
#endif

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
	int id=int(INSTANCE_CUSTOM.x+.5);
	vec3 sway=to_plant(MODEL_MATRIX,plant_sway(id,root,at-root)+leaf_flutter(at,UV2.y));
	rim_visibility=ridge_visibility(at,at.y-root.y);
	float wet=drenched(root.xz,150.);
	COLOR.rgb*=mix(1.,.72,wet);
	float far=distance(root.xz,MAIN_CAM_INV_VIEW_MATRIX[3].xz);
	float limit=nearness*(IN_SHADOW_PASS && !understory?SHADOW_SHARE:1.);
#ifdef FELLED
	vec3 size=vec3(length(MODEL_MATRIX[0].xyz),length(MODEL_MATRIX[1].xyz),length(MODEL_MATRIX[2].xyz));
	frame=vec4(float(id),INSTANCE_CUSTOM.y,size.xy);
	inside=VERTEX*size;
	sun=transpose(mat3(MODEL_MATRIX))*key_ray/size;
	take=handover(far,abs(INSTANCE_CUSTOM.z)*limit);
	rest=vec3(2.,10.*(INSTANCE_CUSTOM.x-float(id)),wet);
	if(INSTANCE_CUSTOM.z<0.){
		rest.x=(IN_SHADOW_PASS?1.:take)*(1.-smoothstep(.8*INSTANCE_CUSTOM.w,INSTANCE_CUSTOM.w,far));
		take=rest.x>0.?0.:1.;
	}
	if(id>=SPLIT)sway=vec3(0.);
	// The meshes of loose wood have the bark of a pine.
	if(id==SPLIT+1 && UV2.x> -2.5 && UV2.x< -1.5)UV2.x=-1.;
#else
	take=handover(far,INSTANCE_CUSTOM.z*limit);
	frame=vec4(INSTANCE_CUSTOM.xy,length(MODEL_MATRIX[0].xyz),MODEL_MATRIX[1].y);
	inside=at-root;
#endif
	VERTEX+=sway;
	if(take>=1.)VERTEX=vec3(0.);
}

void fragment(){
	vec2 dx=dFdx(UV),dy=dFdy(UV);
	vec3 px=dFdx(VERTEX),py=dFdy(VERTEX);
	float door=screen_door(FRAGCOORD.xy);
	if(door<take)discard;
	int id=int(frame.x+.5);
	crown_gain=id>=13 && id<17?1.:crown_sun(id,inside,frame.zw,frame.y,SUN);
	float cover=1.;
	float threshold=.43;
#ifdef FELLED
	// Bark tears in tongues, and nothing is left below them.
	if(door>=rest.x || rest.y>0. && inside.y<rest.y+(UV2.x<0.?.16*abs(fract(UV.x*7.)*2.-1.)+.10*abs(fract(UV.x*17.+.3)*2.-1.)-.08:0.))discard;
	if(id>=SPLIT)crown_gain=1.;
	bool inner=rest.y>0. && UV2.x<0. && !FRONT_FACING;    // Of a trunk that broke
	if(UV2.x< -3.5 || id>=BARE || inner){
		float tone=inner?.55:UV2.y;
		// Fibres of four widths run along it, the darkest of them cracks, and every side has a tone of its own.
		float x=UV.x+.003*sin(UV.y*9.+UV.x*50.);
		vec4 often=id==HUSK?vec4(9.,25.,70.,190.):vec4(17.,45.,130.,390.);
		vec4 clear=1.-smoothstep(vec4(.25),vec4(.9),often*length(vec2(dx.x,dy.x)));
		vec4 thread=vec4(streak(x*often.x),streak(x*often.y),streak(x*often.z),streak(x*often.w));
		float fibre=dot(clear,thread*vec4(.10,.14,.18,.16)-vec4(0.,.34,.26,0.)*smoothstep(.5,1.,-thread));
		ALBEDO=id==HUSK?mix(vec3(.050,.030,.017),vec3(.200,.126,.070),tone)*(1.+1.5*fibre):mix(vec3(.140,.080,.040),vec3(.42,.288,.156),tone)*(1.+fibre);
		ALBEDO*=mix(1.,.6,rest.z);
		ROUGHNESS=.80;
		SPECULAR=.25;
	}else
#endif
	// Leaves have a layer of the artwork. Below zero are the two barks, then grass.
	if(UV2.x< -2.5){
		ALBEDO=COLOR.rgb;
		ROUGHNESS=.72;
		SPECULAR=.20;
	}else if(UV2.x<0.){
		float layer=UV2.x< -1.5?8.:6.;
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
