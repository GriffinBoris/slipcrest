// The live surface: the survey, the relief over it and every track cut into it.
#include "res://shaders/clouds.gdshaderinc"
#include "res://shaders/island.gdshaderinc"
#include "res://shaders/relief.gdshaderinc"
uniform sampler2DArray cuts : repeat_disable, filter_linear;
uniform sampler2DArray substrate_grid : repeat_disable, filter_linear;
uniform sampler2DArray density_grid : repeat_disable, filter_linear;
uniform sampler2D track_layers : repeat_disable, filter_nearest;
uniform ivec4 track_origin;
uniform float patch_count;
uniform sampler2DArray distant_cuts : repeat_disable, filter_linear;
uniform float distant_count;
uniform vec2 patch_center;
uniform int climate;
uniform vec2 evening;
uniform float cell_pitch;
uniform sampler2D sand_table : repeat_enable, filter_linear;

// Texture arrays are recycled on the CPU. Only read an explicitly mapped
// world tile. Clamping an invalid layer or wrapping a coordinate would
// project a previous skid down a row of unrelated sand.
float track_layer(ivec2 at,int count,int row){
	if(any(lessThan(at,ivec2(0))) || any(greaterThanEqual(at,ivec2(count))))return -1.;
	return texelFetch(track_layers,at+ivec2(0,row),0).r-1.;
}
vec3 patch_uv(vec2 p){
	vec2 at=p/(cell_pitch*128.);
	float layer=track_layer(ivec2(floor(at))-track_origin.xy,int(patch_count),0);
	return vec3((fract(at)*128.+.5)/129.,layer);
}
float pressure_at(vec2 p){
	vec3 uv=patch_uv(p);
	return uv.z<0.?0.:textureLod(density_grid,uv,0.).r;
}
float coverage(vec2 p){
	// Fade into the coarser layer before the edge of the high resolution window.
	vec2 d=abs(p-patch_center);
	float border=max(d.x,d.y)/(cell_pitch*128.*patch_count);
	return 1.-smoothstep(.357,.451,border);
}
float distant_coverage(vec2 p){
	vec2 d=abs(p-patch_center);
	return 1.-smoothstep(.365,.455,max(d.x,d.y)/(cell_pitch*256.*distant_count));
}
float offset(vec2 p){
	float weight=coverage(p);
	float near_cut=0.;
	if(weight>0.){
		vec3 uv=patch_uv(p);
		if(uv.z>=0.)near_cut=textureLod(cuts,uv,0.).r;
		if(weight>=1.)return near_cut;
	}
	float outer=distant_coverage(p);
	if(outer<=0.)return 0.;
	// Align to the centre of each 4x4 block of original samples.
	vec2 at=(p-1.5*cell_pitch)/(cell_pitch*256.);
	float layer=track_layer(ivec2(floor(at))-track_origin.zw,int(distant_count),int(patch_count));
	float far_cut=0.;
	if(layer>=0.){
		vec3 uv=vec3((fract(at)*64.+.5)/65.,layer);
		far_cut=textureLod(distant_cuts,uv,0.).r*outer;
	}
	return mix(far_cut,near_cut,weight);
}

// An integer hash stays stable across the many kilometres of moving clipmap.
float grain(vec2 i){
	uvec2 v=uvec2(ivec2(i));
	uint n=(v.x*2891336453u)^(v.y*747796405u);
	n=((n>>16u)^n)*2246822519u;
	n=((n>>13u)^n)*3266489917u;
	return float((n>>16u)^n)*2.3283064e-10;
}
float noise(vec2 p){
	vec2 i=floor(p);
	vec2 f=smoothstep(vec2(0.),vec2(1.),fract(p));
	return mix(mix(grain(i),grain(i+vec2(1.,0.)),f.x),
	           mix(grain(i+vec2(0.,1.)),grain(i+vec2(1.)),f.x),f.y);
}
// The trade wind that laid the dunes, and the line across it. As StormFront.
const vec2 across=vec2(-.3153,.949);
const vec2 downwind=vec2(-.949,-.3153);
vec2 wind(vec2 p){
	return vec2(dot(p,across),dot(p,downwind));
}

// Integer sites match grain() around the origin. Filtering the four values
// in hardware replaces four rounds of integer hashing per noise sample.
vec4 site_data(vec2 site){
	return texelFetch(sand_table,(ivec2(site)+ivec2(512))&ivec2(1023),0);
}
float bed_noise(vec2 p){
	vec2 f=smoothstep(vec2(0.),vec2(1.),fract(p));
	return textureLod(sand_table,(floor(p)+f+512.5)/1024.,0.).r;
}

// The drawn ground for things that stand on it, with the tracks in it.
float surface_at(vec2 p,Land land,float cut,float span){
	return base(p)+cut+ground_lift(p,land,span).x;
}
