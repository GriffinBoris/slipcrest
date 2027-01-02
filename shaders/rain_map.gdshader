shader_type canvas_item;
render_mode unshaded, blend_disabled;
// Draws the picture that rain.gdshaderinc reads, with the rings of the drops above and the island below.
#include "res://shaders/showers.gdshaderinc"
#include "res://shaders/unit.gdshaderinc"
global uniform sampler2D island_height : repeat_disable, filter_linear_mipmap;
global uniform vec3 key_ray;
global uniform float shower_gloom;  // How far the cloud over the riders has shut out the one sun that all share.
uniform float falling;              // Millimetres an hour on the rider who gets the most.
// The share of the sun that the cloud of a shower shuts out.
const float RAIN_SHUT=.97;

// Each ring has a place of its own in a loose grid, and comes back somewhere else.
vec2 rings(vec2 at){
	vec2 sum=vec2(0.);
	for(int i=0;i<3;i++){
		vec2 q=at*(i==0?12.:i==1?18.:23.),cell=floor(q);
		uvec3 v=uvec3(ivec3(ivec2(cell),i))*uvec3(1597334673u,3812015801u,2798796415u);
		uint n=v.x^v.y^v.z;
		float turn=1.7*shower_ages.x+float(n>>16u)/65536.;
		n=(n^uint(int(floor(turn))))*2654435769u;
		n=(n^(n>>15u))*2246822519u;
		vec3 seat=vec3(uvec3(n&1023u,n>>10u&1023u,n>>20u&1023u))/1023.;
		if(seat.z>1.-exp(-.03*falling))continue;
		vec2 off=q-cell-.3-.4*seat.xy;
		float old=fract(turn),far=length(off),front=(far-.30*old)/.045;
		sum+=off/max(far,1e-3)*front*exp(-front*front)*(1.-old)*(1.-old);
	}
	return .55*sum;
}

// The one sun of the scene is already dimmed by the cloud over the riders, so this comes on top of it.
float cast(vec2 p){
	float ground=textureLod(island_height,(p+4098.)/8192.,0.).r*511.9921875-64.;
	float over=max(showers_cloud(p),showers_cloud(p+unit(key_ray.xz,vec2(0.))*min(2500.,(1100.-ground)*length(key_ray.xz)/max(.05,key_ray.y))));
	return clamp(1.-(1.-RAIN_SHUT*over)/(1.-RAIN_SHUT*shower_gloom),0.,1.);
}

void fragment(){
	vec2 at=FRAGCOORD.xy/vec2(512.,512.);
	COLOR=vec4(0.);
	if(at.y<1.){
		if(falling>.2)COLOR.rg=rings(at);
	}
	else{
		at=vec2(at.x,at.y-1.)*4.;
		vec2 p=(fract(at)-.5)*8192.;
		if(at.x<1.)COLOR=sqrt(max(vec4(0.),vec4(showers_kept(p,140.),showers_kept(p,200.),showers_kept(p,300.),showers_kept(p,420.))));
		else if(at.x<2.){
			vec2 rate=showers_rate(p);
			COLOR=vec4(rate.x,cast(p),rate.y,showers_cloud(p));
		}
	}
}
