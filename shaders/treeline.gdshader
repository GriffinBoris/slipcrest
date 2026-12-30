shader_type spatial;
render_mode cull_disabled,world_vertex_coords;
uniform sampler2DArray crowns : source_color,repeat_disable,filter_linear_mipmap;
uniform vec2 transition;
uniform bool shadow_card=false;
global uniform vec3 key_ray;
#define THIN_LEAVES
// One smooth normal spans the whole crown. A sheen on it draws a pale stripe.
#define CROWN_CARD
#include "res://shaders/ridge_light.gdshaderinc"
varying vec3 pick;
varying vec4 weights;
varying vec2 above;
varying float exposure;

void vertex(){
	vec3 origin=MODEL_MATRIX[3].xyz;
	vec3 dx=MODEL_MATRIX[0].xyz;
	vec3 dz=MODEL_MATRIX[2].xyz;
	float width=length(dx);
	float height=length(MODEL_MATRIX[1].xyz);
	vec3 center=origin+vec3(0.,height*9.75,0.);
	vec3 toward=normalize(CAMERA_POSITION_WORLD-center);
	if(shadow_card){
		toward=normalize(vec3(key_ray.x,0.,key_ray.z));
		// Slide down the ray: the ground shadow stays put, and the card no
		// longer cuts a bright seam through the crown it belongs to.
		center-=key_ray*(4.3*width);
	}
	vec3 up=vec3(0.,1.,0.);
	vec3 side=normalize(cross(up,toward)+vec3(.00001,0.,0.));
	vec3 front=cross(side,up);
	float azimuth=atan(dot(front,dx),dot(front,dz))*(8./TAU);
	float layer=floor(INSTANCE_CUSTOM.y+.5)*9.;
	float angle=floor(azimuth);
	float top=smoothstep(.46,.93,toward.y);
	// Fit the card around the crown. At a high viewing angle the
	// horizontal slice rotates with the actual heading of this tree.
	vec2 local=vec2(11.72,20.)*(UV-.5);
	vec3 right=side*(local.x*width);
	vec3 rise=normalize(cross(toward,side));
	vec3 offset=right-rise*(local.y*mix(height,width,top));
	vec3 top_pos=side*local.x+front*local.y;
	above=.5+vec2(dot(top_pos,dx),dot(top_pos,dz))/(width*vec2(16.66667,20.));
	UV.x=.5+.7032*(UV.x-.5);
	vec3 at=center+offset;
	VERTEX=at;
	// Round the crown so its sunward flank and top separate from the shade.
	vec3 n=normalize(.50*front+side*(local.x*.36)+up*(.34-local.y*.050));
	NORMAL=n;
	float d=distance(origin.xz,CAMERA_POSITION_WORLD.xz);
	float fade=smoothstep(transition.x,transition.y,d);
	float far_limit=1.-smoothstep(649.,760.,d);
	pick=vec3(layer+mod(angle,8.),layer+mod(angle+1.,8.),layer+8.);
	weights=vec4(smoothstep(.16,.84,fract(azimuth)),top,fade,far_limit);
	if(shadow_card)weights=vec4(step(.5,fract(azimuth)),0.,1.,1.);
	exposure=INSTANCE_CUSTOM.x;
	rim_visibility=ridge_visibility(at,max(0.,at.y-origin.y));
}

void fragment(){
	vec4 col=texture(crowns,vec3(UV,pick.x));
	if(weights.x>.001)col=mix(col,texture(crowns,vec3(UV,pick.y)),weights.x);
	if(weights.y>.001)col=mix(col,texture(crowns,vec3(above,pick.z)),weights.y);
	// The small picture of a crown has lost the dark gaps between its boughs.
	float bough=dot(col.rgb,vec3(.27,.62,.11));
	ALBEDO=weathered(col.rgb)*(exposure*mix(.50,1.12,smoothstep(.018,.110,bough)));
	ROUGHNESS=.89;
	SPECULAR=.03;
	float cover=weights.z*weights.w;
	ALPHA=col.a*cover;
	ALPHA_SCISSOR_THRESHOLD=.365;
}
