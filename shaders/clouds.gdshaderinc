// World-space weather shared by both riders, sky, dunes and vehicles.
// air_mass.xy is the integrated advection in metres, z is the condensation
// threshold and w is attenuation of direct sunlight under the densest cells.
global uniform sampler2D cloud_cells : repeat_enable, filter_linear_mipmap;
#include "res://shaders/storm.gdshaderinc"
global uniform vec4 air_mass;
const float CLOUD_BASE=820.;
float cloud_water(vec2 p, float lod){
	vec2 c=(p-air_mass.xy)/9180.;
	vec2 b=vec2(.827*c.x+.563*c.y,.827*c.y-.563*c.x);
	float broad=textureLod(cloud_cells,c,lod).r;
	float fold=textureLod(cloud_cells,b*2.642+.17,lod).r;
	float region=textureLod(cloud_cells,b*.384-.68,lod).r;
	return broad*.723+fold*.269+region*.356-.184;
}
float cloud_shade(vec3 p){
	// Integrate two heights through the same bank drawn in the sky. A
	// larger filter on the upper layer softens its projected penumbra.
	vec2 slope=key_ray.xz/max(.115,key_ray.y);
	vec2 x=p.xz+slope*(CLOUD_BASE+68.-p.y);
	float water=.65*cloud_water(x,1.15)+.35*cloud_water(x+slope*85.,1.9);
	return smoothstep(air_mass.z-.048,air_mass.z+.124,water)*air_mass.w;
}
float shade_at(vec3 p){
	return max(cloud_shade(p),.94*storm_cast(p));
}
// In shade the blue skylight and warm bounced fill remain.
const vec3 SUN_SHARE=vec3(.63,.54,.38);
vec3 open_shade(vec3 p){
	return vec3(1.)-shade_at(p)*SUN_SHARE;
}
// For surfaces whose sunlight already knows the storm through ridge_visibility.
vec3 under_clouds(vec3 p){
	return vec3(1.)-cloud_shade(p)*SUN_SHARE;
}
