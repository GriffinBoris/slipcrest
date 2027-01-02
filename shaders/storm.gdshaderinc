#include "res://shaders/unit.gdshaderinc"
#include "res://shaders/rain.gdshaderinc"
// A dust storm that forms over the dunes, wanders across the island and falls apart.
// Its curves match StormFront in the simulation. dust_front.x is how far its
// wall has come along its path, y the phase of its curves, zero without a
// storm, z where it formed and w the heat shimmer. dust_path holds the way it
// goes, the middle of its track and half its width.
#ifndef STORM
#define STORM
global uniform vec4 dust_front;
global uniform vec4 dust_path;
global uniform vec3 key_ray;
// The steady trade wind, which laid the dunes.
const vec2 TRADE_WIND=vec2(-.287,.958);
const float STORM_SPEED=23.;
const float STORM_FORCE=14.;
const float STORM_TOP=430.;
const float STORM_DEPTH=1250.;
const float STORM_TRACK=3400.;
// Off the middle of the track, from metres along the path and across it.
float storm_aside(float along, float across){
	return across-dust_path.z-180.*sin(along*.0013+dust_front.y);
}
vec2 storm_place(vec2 p){
	float along=dot(p,dust_path.xy);
	return vec2(along,storm_aside(along,dot(p,vec2(dust_path.y,-dust_path.x))));
}
float storm_sag(float aside){
	float side=min(1.5,abs(aside)/dust_path.w);
	return 230.*side*side+42.*sin(aside*.0057+dust_front.y)+18.*sin(aside*.0134+2.3*dust_front.y);
}
float storm_presence(vec2 s){
	float grown=s.x-dust_front.z;
	return smoothstep(0.,700.,grown)*(1.-smoothstep(STORM_TRACK-900.,STORM_TRACK,grown))*(1.-smoothstep(.55,1.,abs(s.y)/dust_path.w));
}
float storm_veil(vec2 p){
	if(dust_front.y==0.)return 0.;
	vec2 s=storm_place(p);
	float behind=dust_front.x-storm_sag(s.y)-s.x;
	return storm_presence(s)*smoothstep(-60.,190.,behind)*(1.-smoothstep(560.,STORM_DEPTH,behind));
}
float storm_ramp(float t, float span){
	if(t>=span)return t-.5*span;
	float u=max(0.,t/span);
	return span*u*u*u*(1.-.5*u);
}
// Distance the storm has carried the air past a point, and its speed there.
vec2 storm_wind(vec2 p){
	if(dust_front.y==0.)return vec2(0.);
	vec2 s=storm_place(p);
	float age=(dust_front.x-storm_sag(s.y)-s.x)/STORM_SPEED;
	return STORM_FORCE*storm_presence(s)*vec2(storm_ramp(age,8.)-storm_ramp(age-34.,20.),
		smoothstep(0.,8.,age)-smoothstep(34.,54.,age));
}
// The share of the sun that the cloud of a shower shuts out.
const float RAIN_SHUT=.97;
// Direct light that the cloud of a shower takes. The one sun of the scene is already dimmed by the
// cloud over the riders, so this is what comes on top of it.
float rain_cast(vec3 p){
	if(shower_ages.w<.5)return 0.;
	float over=max(rain_cloud(p.xz),rain_cloud(p.xz+unit(key_ray.xz,vec2(0.))*min(2500.,(1100.-p.y)*length(key_ray.xz)/max(.05,key_ray.y))));
	return clamp(1.-(1.-RAIN_SHUT*over)/(1.-RAIN_SHUT*shower_gloom),0.,1.)/.94;
}
// Direct light that the wall takes from the ground around it. The scene's own
// light dims inside.
float storm_cast(vec3 p){
	float rain=rain_cast(p);
	if(dust_front.y==0.)return rain;
	vec2 s=storm_place(p.xz);
	float ahead=s.x+storm_sag(s.y)-dust_front.x;
	float climb=-dot(key_ray.xz,dust_path.xy);
	if(climb<.05)return rain;
	float height=p.y+max(0.,ahead)/climb*key_ray.y;
	float build=storm_presence(vec2(dust_front.x-120.,s.y));
	return max(rain,build*(1.-smoothstep(.45,1.05,height/STORM_TOP))*(1.-storm_veil(p.xz))*smoothstep(-260.,-60.,ahead));
}
#endif
