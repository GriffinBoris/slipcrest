// The sea around the island. Matches Sea.Elevation, so crests, foam and tires
// share one level. Metres, radians, seconds. Needs island.gdshaderinc.
#include "res://shaders/swell.gdshaderinc"
// The way along the crests, on the average coast.
const vec2 ALONG=vec2(.6,.8);
// The height of the sets from the share of the swell that arrives.
float sets_at(vec2 shore){
	return 2.2*shore.y*sqrt(sqrt(shore.y))*(1.-smoothstep(20.,110.,shore.x));
}
// The slope comes back along the way to the shore and along the crests.
Swell sea_at(vec2 p,float bed,vec2 shore,float seconds,float soft){
	float t=mod(seconds,720.)*(TAU/720.),tide=sea_tide(seconds),height=sets_at(shore);
	Swell s=Swell(0.,vec2(0.),0.,0.,0.);
	if(height>.01)s=swell_at(-shore.x,dot(p,ALONG),tide-bed,height,seconds,soft);
	s.level+=tide+.009*sin(.61*p.x+1.18*p.y-328.*t)+.005*sin(-1.2*p.x+2.3*p.y-446.*t);
	return s;
}
