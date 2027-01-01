// The sea around the island. Matches Sea.At, so crests, foam and tires share one
// level. Metres, radians, seconds. Needs island.gdshaderinc.
#include "res://shaders/swell.gdshaderinc"
// The way along the crests, on the average coast.
const vec2 ALONG=vec2(.6,.8);
// What a storm adds to the swell, from 0 to 1. Matches Sea.Storm.
float sea_storm(float seconds){return 0.;}
// The height of the sets from the share of the swell that arrives.
float sets_at(Shore shore,float storm){
	return 6.*shore.share*shore.share*(1.+storm/3.)*(1.-smoothstep(20.,110.,shore.inland));
}
// Still water over a bed and over what the waves have passed.
Shoal shoal_at(Shore shore,float bed,float tide){return Shoal(tide-bed,tide-shore.sill,tide-shore.pass,shore.shelf);}
// The slope comes back along the way to the shore and along the crests.
Swell sea_at(vec2 p,float bed,Shore shore,float seconds,float grain){
	float t=mod(seconds,720.)*(TAU/720.),tide=sea_tide(seconds),height=sets_at(shore,sea_storm(seconds));
	Swell s=Swell(0.,vec2(0.),0.,0.,0.,Crest(0.,0.,0.,0.),Roll(0.,1.,0.,0.));
	if(height>.01)s=swell_at(-shore.inland,dot(p,ALONG),shoal_at(shore,bed,tide),height,seconds,grain);
	s.level+=tide+.009*sin(.61*p.x+1.18*p.y-328.*t)+.005*sin(-1.2*p.x+2.3*p.y-446.*t);
	return s;
}
// How far the sea sinks out of the way of the mesh that draws a curling crest. That happens well
// before the throw: the cells of the sea are wider than a steep front and would lie before it
// as a pale ramp.
float sunk(Swell s,float seconds){
	Crest c=s.crest;
	float gone=smoothstep(.08,.2,c.curl)*smoothstep(.76,.88,c.over)*(1.-smoothstep(1.6,1.65,c.over));
	if(gone<=0.)return 0.;
	float x=-(s.roll.phase-TAU*round(s.roll.phase/TAU))/(s.roll.pace*c.high),room=4./c.high;
	float end=max(1.15,2.4*s.lap);
	gone*=smoothstep(-2.-room,-1.2,x)*(1.-smoothstep(end+.2,end+.2+room,x));
	return gone*mix(.4,max(.3,s.level-sea_tide(seconds)+.4*c.high),smoothstep(-1.1,-.5,x));
}
