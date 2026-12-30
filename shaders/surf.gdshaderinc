// Metres, radians, seconds. Match Sea.Elevation: crests, foam and tires share
// one level. X is the level, Y the shape of the wave and Z how much it breaks.
vec4 wave_train(float side,vec4 y,float t){
	vec2 long_waves=sin(vec2(y.x+.4*side-130.*t,y.y+1.7*side-181.*t+2.1));
	vec2 chop=sin(vec2(y.z-3.1*side-244.*t+1.7,y.w+5.3*side-356.*t+.4));
	return vec4(.51*long_waves.x+.275*long_waves.y+.14*chop.x+.066*chop.y+.165*(long_waves.x*long_waves.x-.5),long_waves,0.);
}
// The open sea carries a swell from the east.
const vec2 SWELL=vec2(-.949,-.315);
vec3 sea_at(vec2 p,float bed,vec2 shore,float seconds){
	float t=mod(seconds,720.)*(TAU/720.);
	float level=.9*sin(t);
	float depth=level-bed;
	level+=.009*sin(.61*p.x+1.18*p.y-328.*t)+.005*sin(-1.2*p.x+2.3*p.y-446.*t);
	float inland=shore.x;
	float energy=shore.y*(1.-smoothstep(60.,330.,inland));
	if(energy<=.002)return vec3(level,0.,0.);
	float near=smoothstep(-470.,-300.,inland);
	vec4 wave=vec4(0.);
	if(near>0.){
		float bend=max(0.,inland+92.);
		float y=inland+.00251*bend*bend;
		float bow=1.3*sin(.0113*p.x+.0071*p.y)+.9*sin(.0191*p.y-.0127*p.x);
		wave=near*wave_train(.034*p.x-.021*p.y,vec4(.127*y+bow,.233*y+1.6*bow,.388*y,.904*y),t);
	}
	if(near<1.){
		float y=dot(p,SWELL);
		wave+=(1.-near)*wave_train(.034*p.y,vec4(.127,.233,.388,.904)*y,t);
	}
	float height=min(1.7*energy,.154+.408*max(0.,depth));
	float runup=(.029+.056*wave.z+.048*wave.y)*(1.-smoothstep(0.,.54,abs(depth)))*min(1.,2.*energy);
	return vec3(level+wave.x*height+runup,wave.x,energy*smoothstep(.045,.49,depth)*(1.-smoothstep(1.4,3.5,depth)));
}
