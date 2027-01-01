// The survey of the island. Every shader that touches the ground reads it here,
// through the filter that Island.cs uses. IslandMaps.cs fills the textures.
#ifndef ISLAND
#define ISLAND
#include "res://shaders/storm.gdshaderinc"
global uniform sampler2D island_height : repeat_disable, filter_linear_mipmap;
global uniform sampler2D island_grade : repeat_disable, filter_linear_mipmap_anisotropic; // Normal, bend, open sky
global uniform sampler2D island_cover : repeat_disable, filter_linear_mipmap;  // Sand, turf, litter, mud
global uniform sampler2D island_rock : repeat_disable, filter_linear_mipmap;   // Lava, sandstone, salt, gravel
global uniform sampler2D island_tint : repeat_disable, filter_linear_mipmap;   // sRGB from afar, then track wear
global uniform sampler2D island_state : repeat_disable, filter_linear;         // Moisture, loose cover, growth, track
global uniform sampler2D island_level : repeat_disable, filter_linear;         // Lakes and streams
global uniform sampler2D island_shore : repeat_disable, filter_linear;         // Metres inland, then the bed the waves passed
global uniform sampler2D island_swell : repeat_disable, filter_linear;         // Share of the swell
global uniform sampler2D sheet_height : repeat_disable, filter_linear_mipmap;  // What the survey lacks where people dug
global uniform sampler2D sheet_grade : repeat_disable, filter_linear_mipmap_anisotropic; // As island_grade
global uniform sampler2D sheet_tint : repeat_disable, filter_linear_mipmap;    // Colour and how far it counts
global uniform sampler2D sheet_brink : repeat_disable, filter_nearest;          // Where sheer faces stand, see Island.Sheet.cs
global uniform mat4 sheet_area;                                                // West, north, width and depth of four sheets, in metres
global uniform sampler2D island_rim_a : repeat_disable, filter_linear;         // Horizon in eight directions
global uniform sampler2D island_rim_b : repeat_disable, filter_linear;

global uniform sampler2D carried_map : repeat_disable, filter_linear;            // Sand around the ship as it lies in three ways, then open sky
global uniform vec4 carried_place;                                               // Its middle on the map, cosine and sine of its turn
global uniform vec3 carried_lie;                                                 // The shares of the three, see Drifts.cs

vec2 fine_uv(vec2 p){return (p+4097.)/8192.;}
vec2 coarse_uv(vec2 p){return (p+4098.)/8192.;}
vec3 linear_light(vec3 c){return mix(c/12.92,pow(max(c+.055,vec3(0.))/1.055,vec3(2.4)),step(vec3(.04045),c));}

// The half-metre sheets over the ground that people built. They lie side by side in one
// picture of this size in metres. As Island.Sheet.cs.
vec2 sheet_size(){vec4 deep=sheet_area[3];return vec2(dot(sheet_area[2],vec4(1.)),max(max(deep.x,deep.y),max(deep.z,deep.w)));}
// The place in that picture, and one in z where there is a sheet at all.
vec3 sheet_uv(vec2 p){
	vec4 x=p.x-sheet_area[0],z=p.y-sheet_area[1],spans=sheet_area[2];
	vec4 here=step(vec4(.75),x)*step(x,spans-.75)*step(vec4(.75),z)*step(z,sheet_area[3]-.75);
	vec2 at=vec2(dot(here,x+vec4(0.,spans.x,spans.x+spans.y,spans.x+spans.y+spans.z)),dot(here,z));
	return vec3((at+.25)/sheet_size(),dot(here,vec4(1.)));
}
// Four bilinear taps make one quadratic spline, which has no creases.
vec4 spline_taps(vec2 uv,vec2 size){
	vec2 q=fract(uv*size);
	vec2 c=(q*(q-1.)+.5)/size;
	return vec4(uv-c,uv+c);
}
// Of a mesh with so many metres from point to point, the rows by the edge of a sheer face go
// onto it and the next ones below to its foot. Two rows each, because a face that runs across
// the long sides of the triangles would tear into teeth with one.
vec2 brink(vec2 p,float mesh){
	vec3 uv=sheet_uv(p);
	if(uv.z<=0.)return p;
	vec2 cell=uv.xy*2.*sheet_size();
	vec4 face=texelFetch(sheet_brink,ivec2(cell),0);
	if(face.a<.5)return p;
	float turn=(face.b-.5)*TAU;
	vec2 up=vec2(cos(turn),sin(turn));
	float behind=(face.r*255.-128.)/16.+.5*dot(fract(cell)-.5,up),thick=face.g*255./16.;
	if(behind>-.5*mesh && behind<.95*mesh)return p-behind*up;
	return thick>0. && behind<0. && behind>-1.95*mesh?p-(behind+thick)*up:p;
}
// The place in the picture of the sand that storms move, and one in z where there is any.
vec3 carried_uv(vec2 p){
	p-=carried_place.xy;
	vec2 size=vec2(textureSize(carried_map,0)),at=2.*vec2(p.x*carried_place.z-p.y*carried_place.w,p.x*carried_place.w+p.y*carried_place.z)+.5*size;
	return vec3(at/size,step(1.,min(at.x,at.y))*step(1.,min(size.x-at.x,size.y-at.y)));
}
float carried_tap(vec2 uv){return dot(textureLod(carried_map,uv,0.).rgb*15.9997559-4.,carried_lie);}
float carried_at(vec2 p){
	vec3 uv=carried_uv(p);
	if(uv.z<=0.)return 0.;
	vec4 lo=spline_taps(uv.xy,vec2(textureSize(carried_map,0)));
	return .25*(carried_tap(lo.xy)+carried_tap(lo.zy)+carried_tap(lo.xw)+carried_tap(lo.zw));
}
// What it adds to the slope of the bed, over a width in metres.
vec2 carried_lean(vec2 p,float width){
	if(carried_uv(p).z<=0.)return vec2(0.);
	vec2 d=vec2(max(.25,.5*width),0.);
	return vec2(carried_at(p-d.xy)-carried_at(p+d.xy),carried_at(p-d.yx)-carried_at(p+d.yx))/(2.*d.x);
}
float base(vec2 p){
	if(max(abs(p.x),abs(p.y))>=4094.)return -60.;
	vec4 lo=spline_taps(fine_uv(p),vec2(4096.));
	float h=(textureLod(island_height,lo.xy,0.).r+textureLod(island_height,lo.zy,0.).r
		+textureLod(island_height,lo.xw,0.).r+textureLod(island_height,lo.zw,0.).r)*127.998046875-64.;
	vec3 uv=sheet_uv(p);
	if(uv.z>0.){
		lo=spline_taps(uv.xy,2.*sheet_size());
		h+=(textureLod(sheet_height,lo.xy,0.).r+textureLod(sheet_height,lo.zy,0.).r
			+textureLod(sheet_height,lo.xw,0.).r+textureLod(sheet_height,lo.zw,0.).r)*3.99993896-8.;
	}
	return h+carried_at(p);
}
// The same to within a hand, in two looks.
float bed(vec2 p){
	vec3 uv=sheet_uv(p);
	return textureLod(island_height,fine_uv(p),0.).r*511.992188-64.+(uv.z>0.?textureLod(sheet_height,uv.xy,0.).r*15.9997559-8.:0.)+carried_at(p);
}
// The slope of the bed as the ground part of its normal, over a width in metres.
vec2 lean_at(vec2 p,float width){
	vec3 uv=sheet_uv(p);
	vec2 lie=(uv.z>0.?textureLod(sheet_grade,uv.xy,log2(max(1.,width*2.))):textureLod(island_grade,fine_uv(p),log2(max(1.,width*.5)))).rg*2.-1.;
	return lie*inversesqrt(max(.01,1.-dot(lie,lie)))+carried_lean(p,width);
}

// The same for the walls of the open island, which are a few metres thick. A point of a coarse
// mesh looks up and down the slope and moves onto the nearer of edge and foot.
vec2 crease(vec2 p,float mesh){
	vec2 lean=lean_at(p,2.*mesh);
	float steep=length(lean);
	if(steep<.3 || max(abs(p.x),abs(p.y))>=4000.)return p;
	vec2 up=lean/-steep;
	float gap=mesh/3.,h[9];
	for(int i=0;i<9;i++)h[i]=bed(p+up*gap*float(i-4));
	vec3 edge=vec3(0.),foot=vec3(0.);   // Weight, place and the sharpest bend
	for(int i=1;i<8;i++){
		float bend=(2.*h[i]-h[i-1]-h[i+1])/gap,w=bend*bend*bend*bend;
		if(bend>0.)edge=vec3(edge.xy+w*vec2(1.,float(i-4)),max(edge.z,bend));
		else foot=vec3(foot.xy+w*vec2(1.,float(i-4)),max(foot.z,-bend));
	}
	vec2 way=vec2(edge.y,foot.y)/max(vec2(1e-6),vec2(edge.x,foot.x));
	vec2 clear=smoothstep(vec2(.25),vec2(.6),vec2(edge.z,foot.z));
	vec2 far=abs(way)-4.*clear;
	return p+up*gap*(far.x<far.y?way.x*clear.x:way.y*clear.y);
}
// Where a point of the ground mesh goes, with the next one `mesh` metres away.
vec2 settled(vec2 p,float mesh){
	return mesh<=.3?p:sheet_uv(p).z>0.?brink(p,mesh):mesh>.5?crease(p,mesh):p;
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
