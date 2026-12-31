// One wind for every plant and every cloth, near and far. It blows by the clock of the
// ride, so nothing stirs in a pause and a replay shows what was there. A stem leans over
// from its root and keeps its length, so its tip sinks while it goes aside. Whatever is
// low lies along the slope of the ground and never enters it.
#ifndef BREEZE
#define BREEZE
#include "res://shaders/storm.gdshaderinc"
#include "res://shaders/island.gdshaderinc"
// The clock as an angle, one turn in 720 seconds, then the speed of the trade wind.
global uniform vec2 breeze;
const float TREES=150.,SHRUBS=270.,LEAVES=430.; // Swings in 720 seconds

// Which way the wind pushes and how hard. A usual day has a length of one.
vec2 wind_here(vec2 p){
	return TRADE_WIND*(.5+.12*breeze.y)+dust_path.xy*(.14*storm_wind(p).y);
}
// The same as it swells and dies away over the land.
vec2 wind_push(vec2 root,float turns){
	vec2 push=wind_here(root);
	float roll=.23*dot(root,TRADE_WIND)+.8*sin(dot(root,vec2(.105,.032)))+.9*sin(dot(root,vec2(3.1,2.3)));
	return push*(1.+.5*sin(roll-turns*breeze.x)+.13*max(0.,length(push)-1.)*sin(1.9*roll-3.*turns*breeze.x));
}
// How far a plant leans at a height, in metres on a usual day. The numbers are those of
// the far forms: trees, bunchgrass, yucca, then all other shrubs.
float limber(int id,float h){
	h=max(0.,h);
	return id<8?.0013*h*h:(id==8?.36:id==9?.12:.10)*h*h/(.6+h);
}
// What a point moves by, from its place over the root to where the wind and a ground that
// rises by `grade` take it.
vec3 leaning(vec3 at,vec2 push,vec2 grade){
	float h=max(0.,at.y);
	push*=min(1.,.85*h/max(1e-4,length(push)));
	float low=1.-smoothstep(.4,1.6,h);
	return vec3(push.x,sqrt(max(0.,h*h-dot(push,push)))-h+low*dot(grade,at.xz+push),push.y);
}
vec3 plant_sway(int id,vec3 root,vec3 at){
	return leaning(at,wind_push(root.xz,id<8?TREES:SHRUBS)*limber(id,at.y),id<8?vec2(0.):-lean_at(root.xz,2.));
}
// Single leaves tremble at their tips.
vec3 leaf_flutter(vec3 at,float tip){
	float wave=dot(at,vec3(.97,1.21,.55))-LEAVES*breeze.x;
	return vec3(sin(wave),0.,cos(2.*wave))*(.035*tip*length(wind_here(at.xz)));
}
// From the world into the axes of a plant, whatever its size.
vec3 to_plant(mat4 pose,vec3 v){
	mat3 m=mat3(pose);
	return transpose(m)*v/vec3(dot(m[0],m[0]),dot(m[1],m[1]),dot(m[2],m[2]));
}
#endif
