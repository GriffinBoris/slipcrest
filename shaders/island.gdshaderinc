// The survey of the island. Every shader that touches the ground reads it here,
// through the filter that Island.cs uses. IslandMaps.cs fills the textures.
#ifndef ISLAND
#define ISLAND
#include "res://shaders/storm.gdshaderinc"
global uniform sampler2D island_height : repeat_disable, filter_linear;
global uniform sampler2D island_grade : repeat_disable, filter_linear_mipmap_anisotropic; // Normal, bend, open sky
global uniform sampler2D island_cover : repeat_disable, filter_linear_mipmap;  // Sand, turf, litter, mud
global uniform sampler2D island_rock : repeat_disable, filter_linear_mipmap;   // Lava, sandstone, salt, gravel
global uniform sampler2D island_tint : repeat_disable, filter_linear_mipmap;   // sRGB from afar, then track wear
global uniform sampler2D island_state : repeat_disable, filter_linear;         // Moisture, loose cover, growth, track
global uniform sampler2D island_level : repeat_disable, filter_linear;         // Lakes and streams
global uniform sampler2D island_shore : repeat_disable, filter_linear;         // Metres inland, then the bed the waves passed
global uniform sampler2D island_swell : repeat_disable, filter_linear;         // Share of the swell
global uniform sampler2D sheet_height : repeat_disable, filter_linear;         // What the survey lacks where people dug
global uniform sampler2D sheet_grade : repeat_disable, filter_linear_mipmap_anisotropic; // As island_grade
global uniform sampler2D sheet_tint : repeat_disable, filter_linear_mipmap;    // Colour and how far it counts
global uniform vec4 sheet_area;                                                // Its corner and its size in metres
global uniform sampler2D island_rim_a : repeat_disable, filter_linear;         // Horizon in eight directions
global uniform sampler2D island_rim_b : repeat_disable, filter_linear;

vec2 fine_uv(vec2 p){return (p+4097.)/8192.;}
vec2 coarse_uv(vec2 p){return (p+4098.)/8192.;}
vec3 linear_light(vec3 c){return mix(c/12.92,pow((c+.055)/1.055,vec3(2.4)),step(vec3(.04045),c));}

// The half-metre sheet over the ground that people built. As Island.Sheet.cs.
vec2 sheet_uv(vec2 p){return (p-sheet_area.xy+.25)/sheet_area.zw;}
bool on_sheet(vec2 uv){vec2 rim=1./sheet_area.zw;return all(greaterThan(uv,rim)) && all(lessThan(uv,1.-rim));}
// Four bilinear taps make one quadratic spline, which has no creases.
vec4 spline_taps(vec2 uv,vec2 size){
	vec2 q=fract(uv*size);
	vec2 c=(q*(q-1.)+.5)/size;
	return vec4(uv-c,uv+c);
}
float base(vec2 p){
	if(max(abs(p.x),abs(p.y))>=4094.)return -60.;
	vec4 lo=spline_taps(fine_uv(p),vec2(4096.));
	float h=(textureLod(island_height,lo.xy,0.).r+textureLod(island_height,lo.zy,0.).r
		+textureLod(island_height,lo.xw,0.).r+textureLod(island_height,lo.zw,0.).r)*127.998046875-64.;
	vec2 uv=sheet_uv(p);
	if(on_sheet(uv)){
		lo=spline_taps(uv,2.*sheet_area.zw);
		h+=(textureLod(sheet_height,lo.xy,0.).r+textureLod(sheet_height,lo.zy,0.).r
			+textureLod(sheet_height,lo.xw,0.).r+textureLod(sheet_height,lo.zw,0.).r)*3.99993896-8.;
	}
	return h;
}
// The slope of the bed as the ground part of its normal, over a width in metres.
vec2 lean_at(vec2 p,float width){
	vec2 uv=sheet_uv(p);
	vec2 lie=(on_sheet(uv)?textureLod(sheet_grade,uv,log2(max(1.,width*2.))):textureLod(island_grade,fine_uv(p),log2(max(1.,width*.5)))).rg*2.-1.;
	return lie*inversesqrt(max(.01,1.-dot(lie,lie)));
}

struct Land {
	vec4 soft;   // Sand, turf, litter, mud
	vec4 hard;   // Lava, sandstone, salt, gravel
	float wear;  // Traffic of a track
};
Land land_at(vec2 p){
	vec2 uv=coarse_uv(p);
	return Land(textureLod(island_cover,uv,0.),textureLod(island_rock,uv,0.),textureLod(island_tint,uv,0.).a);
}

// Metres to the middle of the nearest track. Matches Island.Line.
float track_line(vec2 p){
	vec2 at=(p+4096.)*.25;
	// The corners in the order of textureGather: below left, then round to the left.
	vec4 s=round(textureGather(island_state,(floor(at)+1.)/2048.,3)*255.)-128.;
	vec4 far=abs(s);
	float near=min(min(far.x,far.y),min(far.z,far.w));
	float anchor=far.x<=near?s.x:far.y<=near?s.y:far.z<=near?s.z:s.w;
	s*=mix(vec4(1.),vec4(-1.),vec4(lessThan(s*anchor,vec4(0.)))*vec4(greaterThan(far+near,vec4(60.))));
	vec2 f=fract(at);
	return .1*abs(mix(mix(s.w,s.z,f.x),mix(s.x,s.y,f.x),f.y));
}
// Metres. Below -60 there is no lake or stream near.
float standing(vec2 p){return textureLod(island_level,coarse_uv(p),0.).r*511.9921875-64.;}
// Metres from the shoreline, negative at sea.
float inland_at(vec2 p){return textureLod(island_shore,coarse_uv(p),0.).r*4095.9375-2048.;}
// The same as Shore in Island.cs.
struct Shore {float inland,share,sill,pass,shelf;};
Shore shore_at(vec2 p){
	vec4 s=textureLod(island_shore,coarse_uv(p),0.)*vec4(4095.9375,63.9990234,63.9990234,.249996185)-vec4(2048.,60.,60.,0.);
	return Shore(s.r,textureLod(island_swell,(p+4104.)/8192.,0.).r,s.g,s.b,s.a);
}
// Match Sea.Tide and Sea.Mark.
float sea_tide(float seconds){return .9*sin(mod(seconds,720.)*(TAU/720.));}
// The line a high tide leaves behind, as Sea.High. Rock stays dark below it.
const float HIGH_WATER=1.1;
float tide_mark(float seconds){return max(sea_tide(seconds),sea_tide(seconds+675.));}

// How far the key light stands above the skyline, in radians. `rise` is the
// height over the ground, which lifts the crown of a tree out of a shadow.
float sun_clearance(vec2 p,float rise){
	if(max(abs(p.x),abs(p.y))>=4090.)return 1.;
	vec2 uv=coarse_uv(p);
	float turn=atan(key_ray.z,key_ray.x)*(8./TAU);
	vec4 a=max(vec4(0.),1.-8.*abs(fract((turn-vec4(0.,1.,2.,3.))*.125+.5)-.5));
	vec4 b=max(vec4(0.),1.-8.*abs(fract((turn-vec4(4.,5.,6.,7.))*.125+.5)-.5));
	float rim=(dot(textureLod(island_rim_a,uv,0.),a)+dot(textureLod(island_rim_b,uv,0.),b))*(PI/3.);
	return asin(clamp(key_ray.y,-1.,1.))-rim+max(0.,rise)/60.;
}
float skyline_sun(vec2 p,float rise){return smoothstep(-.022,.026,sun_clearance(p,rise));}
#endif
