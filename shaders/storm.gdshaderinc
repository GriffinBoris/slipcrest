// A dust storm that crosses the map down the wind. Its curves match
// StormFront in the simulation. dust_front.x is the wall's distance downwind
// of the map's centre in metres, y is one while a storm is out, z counts the
// storms already gone by and w is the heat shimmer.
#ifndef STORM
#define STORM
global uniform vec4 dust_front;
global uniform vec3 key_ray;
const vec2 STORM_PATH=vec2(-.949,-.3153);
const float STORM_SPEED=23.;
const float STORM_FORCE=14.;
const float STORM_TOP=430.;
float storm_presence(float along){
	return smoothstep(-2500.,-1700.,along)*(1.-smoothstep(2800.,3900.,along));
}
float storm_veil(vec2 p){
	if(dust_front.y==0.)return 0.;
	float along=dot(p,STORM_PATH);
	float behind=dust_front.x-along;
	return storm_presence(along)*smoothstep(-10.,150.,behind)*(1.-smoothstep(990.,1750.,behind));
}
float storm_ramp(float t, float span){
	if(t>=span)return t-.5*span;
	float u=max(0.,t/span);
	return span*u*u*u*(1.-.5*u);
}
// Distance the storm has carried the air past a point, and its speed there.
vec2 storm_wind(vec2 p){
	float along=dot(p,STORM_PATH);
	float force=STORM_FORCE*storm_presence(along);
	if(dust_front.y==0.)return vec2(force*dust_front.z*60.,0.);
	float age=(dust_front.x-along)/STORM_SPEED;
	return force*vec2(dust_front.z*60.+storm_ramp(age,8.)-storm_ramp(age-52.,24.),
		smoothstep(0.,8.,age)-smoothstep(52.,76.,age));
}
// Direct light the wall takes from the ground ahead of it. The scene's own
// light dims inside.
float storm_cast(vec3 p){
	if(dust_front.y==0.)return 0.;
	float along=dot(p.xz,STORM_PATH);
	float ahead=along-dust_front.x;
	float climb=-dot(key_ray.xz,STORM_PATH);
	if(climb<.05)return 0.;
	float height=p.y+max(0.,ahead)/climb*key_ray.y;
	float build=storm_presence(dust_front.x+120.);
	return build*(1.-smoothstep(.45,1.05,height/STORM_TOP))*(1.-storm_veil(p.xz))*step(-150.,ahead);
}
#endif
