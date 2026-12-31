shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, skip_vertex_transform, shadows_disabled;
// The single grains that a gale drives past the eye. Each has its place in a room that
// goes with the camera and repeats, so there are always as many around it, but the grains
// themselves stand in the world and only the wind moves them, by the clock of the ride.
// A grain is a streak as long as it flies past in one exposure. Three kinds: grains
// close by, grains farther off, and threads of sand that run low over the ground.
// UV2.x is the turn of a grain in its mesh, which is drawn many times. See StormGrains.cs.
#include "res://shaders/clouds.gdshaderinc"
#include "res://shaders/island.gdshaderinc"
#include "res://shaders/unit.gdshaderinc"
global uniform vec2 breeze;
uniform int climate;
// How fast the eye moves, and the machine that it follows.
uniform vec3 pace;
uniform vec3 body;
uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;
const int CLOSE=2560,GRAINS=8704,MESH=128;
const float SHUTTER=.018;
// The way across the trade wind.
const vec2 ACROSS=vec2(.958,.287);
varying float strength;
varying flat vec3 quartz;
varying flat float thread; // The chance of a thread, zero for a grain

vec4 lot(int n){
	uvec4 v=uvec4(uint(n))*uvec4(747796405u,2891336453u,3266489917u,2246822519u)+uvec4(1u,7u,13u,29u);
	v=((v>>((v>>28u)+4u))^v)*277803737u;
	return vec4((v>>22u)^v)*2.3283064e-10;
}
float ground_at(vec2 p){return textureLod(island_height,fine_uv(p),0.).r*511.9921875-64.;}
// The height that the wind carries sand along. Off a crest it goes straight on and
// only sinks slowly, so it streams out over the lee.
vec2 carried(vec2 p,vec2 way){
	// Ground or water, whichever is on top.
	float ground=max(ground_at(p),standing(p));
	return vec2(max(ground,max(ground_at(p-way*4.)-.22,ground_at(p-way*11.)-1.25)),ground);
}
// The wind parts before the machine and closes again behind it.
vec3 parted(vec3 p,vec3 way){
	vec3 off=p-body;
	float along=dot(off,way);
	vec3 aside=off-way*along;
	float reach=smoothstep(-2.6,-.4,along)*(1.-smoothstep(.8,5.,along)),r=dot(aside,aside);
	return p+aside*(sqrt((r+.95*reach)/max(r,1e-4))-1.)*step(1e-4,r)*(1.-smoothstep(4.,9.,r));
}

void vertex(){
	int n=INSTANCE_ID*MESH+int(UV2.x);
	bool low=n>=GRAINS;
	float room=n<CLOSE?8.:low?36.:24.;
	vec4 r=lot(n),s=lot(n+7919);
	float lift=low?.02+.30*r.w*r.w:.05+(n<CLOSE?4.2:8.)*r.w*r.w;
	// The air is slower close to the ground.
	float quick=mix(.62,1.,smoothstep(0.,1.6,lift))*mix(.86,1.10,s.x);
	// The clock turns over after 720 seconds, so a grain makes a whole number of rounds.
	float trade=floor((climate==3?13.8:4.1)*720.*quick/room+.5);
	vec2 eye=vec2(dot(CAMERA_POSITION_WORLD.xz,TRADE_WIND),dot(CAMERA_POSITION_WORLD.xz,ACROSS));
	vec2 storm=vec2(0.),drift=TRADE_WIND*(trade*room/720.);
	if(dust_front.y!=0.){
		storm=dust_path.xy*(dust_front.x*quick*STORM_FORCE/STORM_SPEED);
		drift+=dust_path.xy*(quick*STORM_FORCE);
	}
	vec2 seat=r.xy*room+vec2(dot(storm,TRADE_WIND)+room*fract(breeze.x/TAU*trade),dot(storm,ACROSS));
	seat=eye+mod(seat-eye+.5*room,room)-.5*room;
	vec2 at=TRADE_WIND*seat.x+ACROSS*seat.y,off=at-CAMERA_POSITION_WORLD.xz;
	// More than half of them are out of reach or behind the eye, and need no more work.
	if(length(off)>.48*room || dot(vec3(off.x,-2.,off.y),INV_VIEW_MATRIX[2].xyz)>(low?8.:3.)) VERTEX=vec3(0.);
	else{
		// Eddies. Whole waves of the clock again.
		float swing=breeze.x*floor(mix(150.,420.,s.y))+s.z*TAU;
		at+=vec2(sin(swing),cos(swing*2.+s.w*9.))*.16;
		vec2 way=drift/max(length(drift),1e-3);
		vec2 gale=TRADE_WIND*breeze.y+dust_path.xy*storm_wind(at).y;
		float blow=length(gale);
		// Gusts go over the land as fronts, and the ground feeds them where it is loose.
		vec2 front=vec2(dot(at,way)-(climate==3?breeze.x/TAU*9216.:dust_front.x*.8),dot(at,vec2(way.y,-way.x))*.45);
		float gust=smoothstep(.36,.64,textureLod(cloud_cells,front/64.,1.).r);
		vec2 bed=carried(at,way);
		float crest=smoothstep(.10,.9,bed.x-bed.y),loose=textureLod(island_cover,coarse_uv(at),0.).r;
		float plenty=smoothstep(8.5,17.,blow)*mix(.30,1.,gust)*mix(low?.15:.55,1.,loose)+.35*crest*smoothstep(8.,14.,blow);
		strength=smoothstep(s.w-.08,s.w+.12,plenty);
		vec3 p=vec3(at.x,bed.x+lift+(low?0.:.10*sin(swing*1.3)),at.y),speed=vec3(drift.x,0.,drift.y);
		// Along a slope it goes up and down with it.
		speed.y=-dot(lean_at(at,2.),drift)*(1.-crest);
		vec3 along=unit(speed-pace,vec3(1.,0.,0.));
		vec3 past=(speed-pace)*SHUTTER;
		if(low){
			// A thread hangs together over some metres and lies along the ground.
			float trail=mix(1.2,5.5,s.z*s.z);
			past=vec3(way.x*trail,bed.x-carried(at-way*trail,way).x,way.y*trail);
		}
		vec3 head=parted(p,along),tail=parted(p-past,along);
		vec3 a=(VIEW_MATRIX*vec4(tail,1.)).xyz,b=(VIEW_MATRIX*vec4(head,1.)).xyz;
		float away=distance(p,CAMERA_POSITION_WORLD);
		strength*=(1.-smoothstep(.30*room,.48*room,away))*smoothstep(low?2.:.35,low?5.:1.,min(-a.z,-b.z));
		if(strength<.01 || max(a.z,b.z)>-.2) VERTEX=vec3(0.);
		else{
			vec3 seen=mix(a,b,UV.x);
			// Never thinner than a pixel, or it would come and go. It is fainter instead.
			float pixel=-seen.z*2./abs(PROJECTION_MATRIX[1][1]*VIEWPORT_SIZE.y);
			float wide=low?mix(.03,.16,s.x*s.x):n<CLOSE?mix(.0011,.0046,s.x*s.x*s.x*s.x):mix(.0024,.0085,s.x*s.x*s.x*s.x);
			float drawn=max(wide,.75*pixel);
			vec2 run=b.xy/b.z-a.xy/a.z;
			run=-run/max(length(run),1e-5);
			// The round ends lie outside the way that it flies.
			seen.xy+=run*(drawn*(UV.x*2.-1.))+vec2(-run.y,run.x)*(drawn*(UV.y*2.-1.));
			// The longer the streak, the shorter it covers each point of it.
			strength*=min(1.,wide/drawn)*(low?.34:clamp(.95-.6*length(past),.62,.95));
			thread=low?.05+.95*s.y:0.;
			// Most of it is the sand of the dunes. Some of it is from here.
			vec3 here=linear_light(textureLod(island_tint,coarse_uv(at),0.).rgb);
			quartz=mix(vec3(.74,.53,.32),here,.45*loose)*(low?1.05:mix(.45,1.9,s.z*s.z))*open_shade(p);
			VERTEX=seen;
		}
	}
	NORMAL=normalize(mat3(VIEW_MATRIX)*vec3(0.,1.,0.)+vec3(0.,0.,.6));
}

void fragment(){
	vec2 t=UV*2.-1.;
	float cover=(1.-t.y*t.y)*(1.-t.x*t.x*t.x*t.x);
	if(thread>0.){
		// A thread is many grains, so it is uneven and frays to both ends.
		float raw=textureLod(scene_depth,SCREEN_UV,0.).r;
		vec4 behind=INV_PROJECTION_MATRIX*vec4(SCREEN_UV*2.-1.,raw,1.);
		cover*=(1.-t.x*t.x)*smoothstep(.30,.66,texture(cloud_cells,vec2(UV.x*.16+thread*7.,UV.y*.05+thread*3.)).r)*clamp((VERTEX.z-behind.z/behind.w)/.08,0.,1.);
	}
	cover*=strength;
	// Spare the light where there is nothing to see.
	if(cover<.004) discard;
	ALBEDO=quartz;
	ALPHA=min(cover,1.);
	ROUGHNESS=1.;
	SPECULAR=0.;
}

void light(){
	// A grain shines most against the light, in the sun as in the beam of a lamp.
	float through=pow(max(0.,dot(-VIEW,LIGHT)),4.);
	DIFFUSE_LIGHT+=LIGHT_COLOR*ATTENUATION*((.45+1.3*through)/PI);
}
