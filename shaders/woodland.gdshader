shader_type spatial;
render_mode cull_disabled;
uniform sampler2DArray sprays : repeat_disable,filter_linear_mipmap;
uniform sampler2DArray estuary_map : repeat_enable,filter_linear_mipmap_anisotropic;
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
	vec2 uv=UV;
	vec2 dx=dFdx(uv);
	vec2 dy=dFdy(uv);
	if(screen_door(FRAGCOORD.xy)<take)discard;
	int id=int(frame.x+.5);
	crown_gain=id>=13 && id<17?1.:crown_sun(id,inside,frame.zw,frame.y,key_ray);
	float cover=1.;
	float threshold=.43;
	if(UV2.x<0.){
		float layer=UV2.x< -1.5?8.:6.;
		vec4 wood=textureGrad(estuary_map,vec3(uv,layer),dx,dy);
		vec4 relief=textureGrad(estuary_map,vec3(uv,layer+1.),dx,dy);
		vec3 ratio=clamp(wood.rgb/.42,vec3(.35),vec3(1.96));
		ALBEDO=COLOR.rgb*ratio*ratio*(.54+.46*relief.a);
		ROUGHNESS=clamp(wood.a,.65,.97);
		SPECULAR=.20;
		vec3 up=mat3(VIEW_MATRIX)*vec3(0.,1.,0.);
		vec3 side=cross(up,NORMAL);
		NORMAL=normalize(NORMAL+1.52*(side*(relief.x-.5)-up*(relief.y-.5)));
	}else{
		// Bias towards the finer mip. Coverage is tested, not blended.
		vec4 leaf=textureGrad(sprays,vec3(uv,UV2.x),dx*.55,dy*.55);
		// Leaves scatter skylight through the crown. Lift the pigment so open
		// shade stays green rather than falling to a silhouette.
		vec3 colour=COLOR.rgb*(.34+1.72*leaf.r);
		colour+=vec3(.028,.026,.002)*leaf.g*leaf.r;
		ALBEDO=mix(colour,vec3(.207,.118,.046)*leaf.r,leaf.b);
		if(understory){
			float tip=1.-uv.y;
			vec3 straw=vec3(.327,.239,.081);
			ALBEDO=mix(ALBEDO,straw*leaf.r,clamp((COLOR.g-.044)*tip*.92,0.,.17));
			ALBEDO*=.48+.83*tip;
		}
		ROUGHNESS=.84;
		SPECULAR=.18;
		float span=768.*length(abs(dx)+abs(dy));
		threshold=mix(.50,.36,smoothstep(2.,18.,span));
		cover=leaf.a;
		// A spray seen from its edge is a streak. The ones around it fill the gap.
		vec3 flat_face=normalize(cross(dFdx(VERTEX),dFdy(VERTEX)));
		cover*=smoothstep(.10,.30,abs(dot(flat_face,VIEW)));
	}
	ALBEDO=understory ? mix(ALBEDO,weathered(ALBEDO),.30) : weathered(ALBEDO);
	ALPHA=cover;
	ALPHA_SCISSOR_THRESHOLD=threshold;
}
