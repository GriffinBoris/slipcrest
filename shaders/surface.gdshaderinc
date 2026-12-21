uniform sampler2D height_tex : repeat_enable, filter_linear;
uniform sampler2D weather : repeat_enable, filter_linear;
uniform sampler2D horizon_tex : repeat_enable, filter_linear;
uniform sampler2D cuts : repeat_disable, filter_linear;
uniform vec2 phase;
uniform vec2 corner;
uniform float cell_pitch;
vec3 weather_at(vec2 p){
	return textureLod(weather,(p+32.)/16384.,0.).xyz;
}
float base(vec2 p){
	vec3 delta=weather_at(p);
	return textureLod(height_tex,(p+delta.xy+2.)/16384.,0.).r*511.9921875-128.+delta.z;
}
float offset(vec2 p){
	vec2 uv=((p-corner)/cell_pitch+.5)/float(textureSize(cuts,0).x);
	float border=max(abs(uv.x-.5),abs(uv.y-.5));
	return textureLod(cuts,uv,0.).r*(1.-smoothstep(.33,.475,border));
}

// An integer hash stays stable across the many kilometres of moving clipmap.
float grain(vec2 i){
	uvec2 v=uvec2(ivec2(i));
	uint n=(v.x*2891336453u)^(v.y*747796405u);
	n=((n>>16u)^n)*2246822519u;
	n=((n>>13u)^n)*3266489917u;
	return float((n>>16u)^n)*2.3283064e-10;
}
float noise(vec2 p){
	vec2 i=floor(p);
	vec2 f=smoothstep(vec2(0.),vec2(1.),fract(p));
	return mix(mix(grain(i),grain(i+vec2(1.,0.)),f.x),
	           mix(grain(i+vec2(0.,1.)),grain(i+vec2(1.)),f.x),f.y);
}
const vec2 across=vec2(.934,.357);
const vec2 downwind=vec2(-.357,.934);
vec2 wind(vec2 p){
	return vec2(dot(p,across),dot(p,downwind))+phase;
}

// Match Sand.sheet in the contact solver. The high-frequency optical grain
// sits on this softer layer, which actually moves the hubs and suspension.
vec2 sheet(vec2 p){
	vec2 t=(p+phase)*(TAU/16384.);
	float fold=sin(812.*t.x+351.*t.y+1.53*sin(222.*t.y-173.*t.x));
	float pocket=cos(533.*t.y-229.*t.x+1.21*fold);
	float softness=clamp(.58+.23*fold+.29*pocket,.10,.99);
	float swell=sin(1753.*t.y-732.*t.x+1.61*fold+.76*pocket);
	float curl=cos(2743.*t.x+2292.*t.y+1.47*swell);
	float chop=sin(6113.*t.y-1032.*t.x+1.87*curl+fold);
	return vec2((.038*swell+.017*curl+.008*chop)*(.33+.79*softness),softness);
}
