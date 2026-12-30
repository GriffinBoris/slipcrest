// The ground a particle was torn from, read from the survey below it. A replay
// or a remote rider needs no extra data to throw the same colour.
#include "res://shaders/island.gdshaderinc"

// Its colour against the gold sand that dust and grit are painted in.
vec3 dust_at(vec2 p){
	vec3 c=linear_light(textureLod(island_tint,coarse_uv(p),1.).rgb);
	return pow(clamp(c/vec3(.62,.38,.17),vec3(.03),vec3(5.)),vec3(.85));
}
// X is peat and turf, Y dark rock and gravel, Z clay once it is wet.
vec3 soil_at(vec2 p){
	Land land=land_at(p);
	return vec3(min(1.,.75*land.soft.y+land.soft.z+.5*land.soft.w),land.hard.x+.6*land.hard.w,land.soft.w);
}
const vec3 CLAY=vec3(.27,.285,.29);
