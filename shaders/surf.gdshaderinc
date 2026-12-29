// Metres, radians, seconds. Match Surf.Elevation. The waves shoal on
// the surveyed shelf. Actual crests, foam and tire immersion use this
// same level while small cut channels change the instantaneous depth.
uniform sampler2D reef_map : repeat_disable, filter_linear;
vec2 reef_exposure(vec2 p){
	if(p.y<=-3072. || p.y>=-2306.)return vec2(95.,1.);
	float x=mod(p.x*.5+4092.,8184.);
	float strip=floor(x/2046.);
	vec2 uv=vec2(x-2046.*strip+1.5,(p.y+3072.)*.5+384.*strip+.5)/vec2(2048.,1536.);
	return textureLod(reef_map,uv,0.).rg*vec2(95.,1.);
}

vec3 wave_at(vec2 p, float bed, float inland, float seconds, vec2 exposure){
	float t=mod(seconds,720.)*(TAU/720.);
	float energy=exposure.y*(1.-smoothstep(5.,64.,inland));
	float lee=.009*sin(.61*p.x+1.18*p.y-328.*t)+.005*sin(-1.2*p.x+2.3*p.y-446.*t);
	if(energy<=0.)return vec3(lee,0.,0.);
	float bend=max(0.,inland+92.);
	float y=p.y+2580.+.00251*bend*bend;
	vec4 phases=vec4(-.034,.090,-.248,.387)*p.x+vec4(.127,.233,.388,.904)*y
	    -vec4(130.,181.,244.,356.)*t+vec4(0.,2.1,1.7,.4);
	vec4 wave=sin(phases);
	float level=dot(wave,vec4(.51,.275,.14,.066))+.165*(wave.x*wave.x-.5);
	level+=.167*(1.-smoothstep(.2,16.,exposure.x))*sin(phases.x+.39*exposure.x);
	float cap=min(1.,.154+.408*max(0.,-bed));
	float runup=(.029+.056*wave.y+.048*wave.x)*(1.-smoothstep(0.,.54,abs(bed)));
	float breaker=energy*smoothstep(.045,.49,-bed)*(1.-smoothstep(1.4,3.5,-bed));
	return vec3(mix(lee,level*cap+runup,energy),level,breaker);
}

vec3 surf_at(vec2 p, float bed, float inland, float seconds){
	return wave_at(p,bed,inland,seconds,reef_exposure(p));
}
