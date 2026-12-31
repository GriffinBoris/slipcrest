// What the gale carries past the eye: single grains and whole clouds of dust. Each has its
// place in a room that goes with the camera and repeats, so there are always as many
// around it, but they stand in the world and only the wind moves them, by the clock of
// the ride.
#include "res://shaders/clouds.gdshaderinc"
#include "res://shaders/island.gdshaderinc"
global uniform vec2 breeze;
uniform int climate;
// The way across the trade wind.
const vec2 ACROSS=vec2(.958,.287);

vec4 lot(int n){
	uvec4 v=uvec4(uint(n))*uvec4(747796405u,2891336453u,3266489917u,2246822519u)+uvec4(1u,7u,13u,29u);
	v=((v>>((v>>28u)+4u))^v)*277803737u;
	return vec4((v>>22u)^v)*2.3283064e-10;
}
// How far along the trade wind and across it the air has come, in a room of this size.
// The clock turns over after 720 seconds, so it makes a whole number of rounds.
vec2 come(float room,float quick,out vec2 drift){
	float trade=floor((climate==3?13.8:4.1)*720.*quick/room+.5);
	vec2 storm=vec2(0.);
	drift=TRADE_WIND*(trade*room/720.);
	if(dust_front.y!=0.){
		storm=dust_path.xy*(dust_front.x*quick*STORM_FORCE/STORM_SPEED);
		drift+=dust_path.xy*(quick*STORM_FORCE);
	}
	return vec2(dot(storm,TRADE_WIND)+room*fract(breeze.x/TAU*trade),dot(storm,ACROSS));
}
vec2 blown(vec2 turn,vec2 camera,float room,float quick,out vec2 drift){
	vec2 eye=vec2(dot(camera,TRADE_WIND),dot(camera,ACROSS));
	vec2 seat=turn*room+come(room,quick,drift);
	seat=eye+mod(seat-eye+.5*room,room)-.5*room;
	return TRADE_WIND*seat.x+ACROSS*seat.y;
}
float ground_at(vec2 p){return textureLod(island_height,fine_uv(p),0.).r*511.9921875-64.;}
// The height that the wind carries sand along. Off a crest it goes straight on and
// only sinks slowly, so it streams out over the lee.
vec2 carried(vec2 p,vec2 way){
	// Ground or water, whichever is on top.
	float ground=max(ground_at(p),standing(p));
	return vec2(max(ground,max(ground_at(p-way*4.)-.22,ground_at(p-way*11.)-1.25)),ground);
}
// Gusts go over the land as fronts, and the ground feeds them where it is loose.
float gust_at(vec2 at,vec2 way){
	vec2 front=vec2(dot(at,way)-(climate==3?breeze.x/TAU*9216.:dust_front.x*.8),dot(at,vec2(way.y,-way.x))*.45);
	return smoothstep(.36,.64,textureLod(cloud_cells,front/64.,1.).r);
}
