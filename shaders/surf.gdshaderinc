// The sea along Kestrel Coast. Matches Surf, so crests, foam and tires share one
// level, while small cut channels change the instantaneous depth.
#include "res://shaders/swell.gdshaderinc"
uniform sampler2D reef_map : repeat_disable, filter_linear;

// Metres to the nearest rock, and the share of the swell that gets past it.
vec2 reef_exposure(vec2 p) {
	if (p.y<=-3072. || p.y>=-2306.) return vec2(95.,1.);
	float x = mod(p.x*.5+4092.,8184.);
	float strip = floor(x/2046.);
	vec2 uv = vec2(x-2046.*strip+1.5,(p.y+3072.)*.5+384.*strip+.5)/vec2(2048.,1536.);
	return textureLod(reef_map,uv,0.).rg*vec2(95.,1.);
}

float lee_at(vec2 p, float seconds) {
	float t = mod(seconds,720.)*(TAU/720.);
	return .009*sin(.61*p.x+1.18*p.y-328.*t)+.005*sin(-1.2*p.x+2.3*p.y-446.*t);
}

// Height of the sets, past the reefs and into the inlets.
float sets_at(vec2 p, float inland, float shelter) {
	vec2 u = (vec2(p.x)-vec2(60.,-1180.))/vec2(420.,480.);
	return (.8+dot(vec2(.8,1.4),exp(-u*u)))*shelter*(1.-smoothstep(5.,64.,inland));
}

// Metres to the shore along the path of the waves, and how it grows with x and z.
vec3 run_at(vec2 p) {
	vec4 n = vec4(5.,12.,24.,53.), a = n*(p.x*(TAU/16368.)), high = vec4(121.,-45.,18.,7.);
	float far = -2580.-p.y, u = max(0.,far)/600., bend = 1./(1.+u*u), bow = dot(high,sin(a));
	return vec3(far+bow*bend,dot(high*n,cos(a))*(TAU/16368.)*bend,-1.+bow*bend*bend*2.*u/600.);
}

// Slope comes back per metre of x and z.
Swell surf_at(vec2 p, float bed, float height, float seconds, float soft) {
	if (height<=.01) return Swell(lee_at(p,seconds),vec2(0.),0.,0.,0.);
	vec3 run = run_at(p);
	Swell s = swell_at(run.x,p.x,-bed,height,seconds,soft);
	s.level += lee_at(p,seconds);
	s.slope = s.slope.x*run.yz+vec2(s.slope.y,0.);
	return s;
}
