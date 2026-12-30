shader_type spatial;
render_mode cull_disabled;
uniform vec4 flow;
uniform vec4 riders[12];
uniform int vehicles;
uniform bool understory=false;
uniform float nearness=1.;
global uniform vec3 key_ray;
#define THIN_LEAVES
#define SUN_GAIN min(1.,crown_gain/max(.02,ATTENUATION))
varying float crown_gain;
#include "res://shaders/ridge_light.gdshaderinc"
#include "res://shaders/crown.gdshaderinc"
#include "res://shaders/crossfade.gdshaderinc"
#include "res://shaders/spray.gdshaderinc"
#include "res://shaders/bark.gdshaderinc"
// The instance names the plant, the density of its neighbours and the distance
// where the far form takes over. Its colour multiplies the one of the mesh.
varying flat vec4 frame;
varying flat float take;
varying vec3 inside;

void vertex(){
	vec3 root=MODEL_MATRIX[3].xyz;
	vec3 at=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	if(understory){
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
	float top=max(0.,VERTEX.y);
	float stiffness=understory ? .0 : top*top*.00063;
	float tip=UV2.y;
	float time=flow.x*.31;
	float gust=sin(.13*root.x+.21*root.z-time);
	float flutter=sin(.91*at.x+1.3*at.y+.63*at.z-2.7*time);
	float wind=.5+.14*flow.z;
	float bend=(.061*tip*flutter+gust*(stiffness+.052*tip))*wind;
	VERTEX+=transpose(mat3(MODEL_MATRIX))*vec3(-.357*bend,.013*flutter*tip,.934*bend);
	rim_visibility=ridge_visibility(at,at.y-root.y);
	take=handover(distance(root.xz,MAIN_CAM_INV_VIEW_MATRIX[3].xz),INSTANCE_CUSTOM.z*nearness*(IN_SHADOW_PASS && !understory?SHADOW_SHARE:1.));
	if(take>=1.)VERTEX=vec3(0.);
	frame=vec4(INSTANCE_CUSTOM.xy,length(MODEL_MATRIX[0].xyz),MODEL_MATRIX[1].y);
	inside=at-root;
}

void fragment(){
	vec2 dx=dFdx(UV),dy=dFdy(UV);
	vec3 px=dFdx(VERTEX),py=dFdy(VERTEX);
	if(screen_door(FRAGCOORD.xy)<take)discard;
	int id=int(frame.x+.5);
	crown_gain=id>=13 && id<17?1.:crown_sun(id,inside,frame.zw,frame.y,key_ray);
	float cover=1.;
	float threshold=.43;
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
	ALBEDO=understory ? mix(ALBEDO,weathered(ALBEDO),.30) : weathered(ALBEDO);
	ALPHA=cover;
	ALPHA_SCISSOR_THRESHOLD=threshold;
}
