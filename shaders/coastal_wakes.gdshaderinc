// Each texel represents the same 25 cm square in every camera. If two
// cells overlap, select exactly one so the energy never doubles.
uniform sampler2D wake_a : hint_default_black, repeat_disable, filter_linear;
uniform sampler2D wake_b : hint_default_black, repeat_disable, filter_linear;
uniform vec4 wake_centers;
uniform float wake_scale;
uniform int wake_mask = 0;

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
	return page.z>0.?textureLod(wake_a,uv,0.).rgb:textureLod(wake_b,uv,0.).rgb;
}

float crest_height(float wave){
	return .137*tanh(wave/.137);
}

float swell_height(vec3 page,vec2 offset){
	return crest_height(read_wake(page,offset).r)*abs(page.z);
}
