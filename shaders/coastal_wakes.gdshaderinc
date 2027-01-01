#include "res://shaders/unit.gdshaderinc"
// Heights in metres, foam and silt around each camera. A texel is the same patch
// of water in every view. If two maps overlap, read exactly one.
uniform sampler2D wake_a : hint_default_black, repeat_disable, filter_linear;
uniform sampler2D wake_b : hint_default_black, repeat_disable, filter_linear;
uniform vec4 wake_centers;
uniform float wake_scale;
uniform int wake_mask = 0;

// Place on the map, then its share. Below zero is the second map, zero neither.
vec3 wake_address(vec2 p){
	vec2 a=(p-wake_centers.xy)*wake_scale;
	vec2 b=(p-wake_centers.zw)*wake_scale;
	float d1=(wake_mask&1)!=0?max(abs(a.x),abs(a.y)):2.;
	float d2=(wake_mask&2)!=0?max(abs(b.x),abs(b.y)):2.;
	float strength=1.-smoothstep(.40,.493,min(d1,d2));
	return d1<=d2?vec3(.5+a,strength):vec3(.5+b,-strength);
}

vec3 read_wake(vec3 page,vec2 offset){
	vec2 uv=page.xy+offset*wake_scale;
	return (page.z>0.?textureLod(wake_a,uv,0.).rgb:textureLod(wake_b,uv,0.).rgb)*abs(page.z);
}

// Waves that meet pile up only so far.
float swell_height(vec3 page,vec2 offset){
	return .5*tanh(read_wake(page,offset).r/.5);
}

// The same for a mesh, without crests too narrow for its triangles.
float swell_heave(vec3 page){
	return .25*(swell_height(page,vec2(.29,.12))+swell_height(page,vec2(-.12,.29))
		+swell_height(page,vec2(-.29,-.12))+swell_height(page,vec2(.12,-.29)));
}

// Light that leaves a steep crest downward meets the next wave and comes up again.
// Without this the back of a crest would mirror the ground under the sky.
vec3 face_sky(vec3 normal,vec3 view,vec3 up){
	vec3 ray=reflect(-view,normal);
	float rise=dot(ray,up);
	// Seen exactly from its edge nothing is left of the sum.
	return unit(ray+up*(abs(rise)-rise)+view,normal);
}

// Right behind a tire the bubbles close to a white cover. Later they open into lace.
float froth(float foam){ return 1.02*(1.-exp(-.85*foam)); }
// Fresh foam stands in heaps that shade each other. Lace is the net of bubbles.
float heaped(float foam,float lace){ return mix(1.,.62+.46*smoothstep(.30,1.25,lace),min(1.,froth(foam))); }

// Height, then its two slopes.
vec3 wake_relief(vec3 page,float reach){
	vec2 e=vec2(reach,0.);
	vec2 slope=vec2(swell_height(page,-e.xy)-swell_height(page,e.xy),swell_height(page,-e.yx)-swell_height(page,e.yx))/(2.*reach);
	return vec3(swell_height(page,vec2(0.)),slope/(1.+.9*length(slope)));
}
