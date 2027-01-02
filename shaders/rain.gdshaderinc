// The rain, as all that lies or stands on the ground sees it. While there is any, rain_map.gdshader
// draws the showers over the whole island into one small picture a frame, and a surface only looks
// up its place there. The picture is 512 texels wide and 640 high. Its upper part is water that drops
// fall on, 4 metres of it that repeat. Below that lie squares of 128 texels with the island in them.
#ifndef RAIN
#define RAIN
global uniform sampler2D rain_map : repeat_disable, filter_linear;
global uniform bool rain_out;  // Whether any shower falls or still dries somewhere.

vec4 rain_square(vec2 p,float square){
	return textureLod(rain_map,vec2(.25,.2)*(clamp(p/8192.+.5,.5/128.,1.-.5/128.)+vec2(square,4.)),0.);
}
// The roots of the millimetres that are left of it in ground that dries in 140, 200, 300 and 420 seconds.
vec4 rain_kept(vec2 p){return rain_square(p,0.);}
// Millimetres an hour that fall on a point now, the share of the sun that the clouds take from it on top of
// what all ground has lost, millimetres an hour that leave the cloud above it, and how dark that is.
vec4 rain_sky(vec2 p){return rain_square(p,1.);}
float rain_rate(vec2 p){return rain_out?rain_sky(p).r:0.;}

// How wet so much water makes a surface, from 0 to 1.
float rain_wets(float millimetres){return 1.-exp(-millimetres/.15);}
// For what stands on the ground and dries in 140 to 300 seconds. Water in its pores swallows light, and
// a film of it shines. Between the corners of a thin triangle the wetness can come out far beyond one.
float drenched(vec2 p,float life){
	if(!rain_out)return 0.;
	vec4 kept=rain_kept(p);
	float left=life<200.?mix(kept.x,kept.y,(life-140.)/60.):mix(kept.y,kept.z,(life-200.)/100.);
	return rain_wets(left*left);
}
#define DRENCH(wet,dark,shine) {float drench=clamp(wet,0.,1.);ALBEDO*=mix(1.,dark,drench);ROUGHNESS=mix(ROUGHNESS,.40,(shine)*drench);SPECULAR=mix(SPECULAR,.46,(shine)*drench);}

// The rings that drops draw on still water, as the slope of its surface. Spread is the width of a pixel in metres.
vec2 rain_rings(vec2 p,float spread){
	float fine=1.-smoothstep(.006,.03,spread);
	if(!rain_out || fine<=0.)return vec2(0.);
	vec2 at=fract(.25*p);
	return fine*smoothstep(0.,6.,rain_rate(p))*textureLod(rain_map,vec2(at.x,min(.8*at.y,.8-.5/640.)),0.).rg;
}
#endif
