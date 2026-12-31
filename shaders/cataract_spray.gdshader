shader_type spatial;
render_mode blend_mix,depth_draw_never,cull_disabled,skip_vertex_transform,shadows_disabled;
// What falling water loses to the air and what it throws up where it lands. Two in five
// leave the edge and fall as the sheets do, the others jump up from the foot. The wind
// takes hold of both. An instance is a body of water with some single drops around it:
// UV2.x is 0 for the body and counts the drops, as in geyser.gdshader.
#include "res://shaders/clouds.gdshaderinc"
#include "res://shaders/breeze.gdshaderinc"
#include "res://shaders/torn.gdshaderinc"
#include "res://shaders/chances.gdshaderinc"
#include "res://shaders/white_water.gdshaderinc"
#include "res://shaders/unit.gdshaderinc"
uniform float clock; // Starts again every 1024 seconds
uniform float falls; // How long the water is in the air
uniform float pace; // Metres a second at the edge
uniform float half_wide;
uniform float body; // How much there is of it: 1 for a river, less for a veil
uniform sampler2D scene_depth : hint_depth_texture,repeat_disable,filter_nearest;
varying flat float single_drop;
varying vec2 corner;
varying vec2 flow; // Metres from the middle, along the flight and across it, or widths of a drop
// How much water the eye looks through, what share of it is mist and not drops, how much sun
// reaches it or how many pixels a drop is wide, and how softly it meets the ground.
varying vec4 state;
varying vec2 at_pattern;
varying float above; // Metres over the pool, or over the ground where it lands
varying flat vec3 cells;
varying flat vec3 light_at;

void vertex(){
	corner=VERTEX.xy;
	VERTEX=vec3(0.);
	single_drop=step(1.,UV2.x);
	bool thrown=INSTANCE_ID%5<3;
	float id=float(INSTANCE_ID);
	vec4 r=chances(id*3.17+1.7);
	// Everything repeats after a whole number of turns of the clock.
	float life=1024./floor(1024./(thrown?mix(1.,2.1,r.y):falls)),turns=clock/life+r.x,age=fract(turns)*life,turn_=mod(floor(turns),331.);
	r=chances(id*3.17+turn_*1.31);
	vec4 s=chances(id*5.71+turn_*2.3+19.7),d=chances(id*9.1+UV2.x*37.7+turn_);
	vec3 aside=MODEL_MATRIX[0].xyz,out_=MODEL_MATRIX[2].xyz,lip=MODEL_MATRIX[3].xyz;
	float side=(2.*r.y-1.)*half_wide,foot=lip.y-4.905*falls*falls;
	vec3 middle,motion;
	if(thrown){
		// From the foot up and out to all sides.
		float push=mix(.45,1.,r.z*r.z)*sqrt(max(0.,body)),around=TAU*s.x+1.3*(d.y-.5)*single_drop;
		vec2 way=vec2(cos(around),sin(around))*mix(.6,3.6,s.y)*(1.+.8*d.z*single_drop);
		motion=vec3(way.x,mix(2.5,10.,r.x)*mix(1.,mix(.75,1.25,d.x),single_drop),way.y)*push+out_*1.4*body;
		middle=lip+out_*pace*falls+aside*side*1.1;
		middle.y=foot;
		middle+=motion*age-vec3(0.,4.905*age*age,0.);
		motion.y-=9.81*age;
	}else{
		float fast=pace*mix(.84,1.18,r.z)*mix(1.,mix(.8,1.3,d.x),single_drop);
		motion=out_*fast+aside*(1.4*(d.y-.5)*single_drop+.12*side)-vec3(0.,9.81*age,0.);
		middle=lip+aside*side+(out_*fast+aside*(1.4*(d.y-.5)*single_drop+.12*side))*age-vec3(0.,4.905*age*age,0.);
	}
	vec2 wind=wind_here(lip.xz);
	middle.xz+=wind*(.08+.10*single_drop)*age*age;
	vec3 seen=(VIEW_MATRIX*vec4(middle,1.)).xyz,pace_=mat3(VIEW_MATRIX)*motion;
	float pixel=-seen.z*2./abs(PROJECTION_MATRIX[1][1]*VIEWPORT_SIZE.y),quick=length(pace_.xy),gone=age/life,torn=smoothstep(0.,.6,gone);
	vec2 along=unit(pace_.xy,vec2(0.,1.)),size;
	float cover,tone=0.,mist=0.;
	cells=vec3(0.);
	if(single_drop>.5){
		// A streak as long as it flies in 1/300 s, and never thinner than a pixel.
		float width=.014*mix(.4,2.2,d.z*d.z*d.z*d.z);
		size=vec2(.0016*quick,0.)+max(width,.6*pixel);
		cover=min(1.,width/(.6*pixel))*smoothstep(0.,.1,gone);
		tone=width/pixel;
	}else{
		float grown=(thrown?(.4+1.7*gone)*(.6+.9*s.z):(.18+.36*age)*(.6+.8*s.z))*mix(.45,1.,body);
		size=grown*vec2(1.+min(1.8,.07*quick),1.);
		mist=thrown?mix(.8,.35,torn):mix(.3,.6,gone);
		cover=thrown?mix(2.2,.9,torn)*(1.-gone)*smoothstep(0.,.06,gone):1.1*smoothstep(.12,.45,gone);
		cover*=mix(.55,1.,body);
		float grain=max(.011*(1.+s.w),.62*pixel);
		cells=vec3(grain*vec2(1.25+2.2*torn*s.x,1.)*3.5,floor(97.*r.w));
		tone=.52+.30*(s.w-.5)+.25*min(1.,(middle.y-foot)/6.);
	}
	// Whoever is in it looks through what flies close by.
	cover*=single_drop>.5?smoothstep(.8,2.5,-seen.z):smoothstep(1.5,6.,-seen.z);
	if(cover>.01&&seen.z<-.5){
		flow=corner*size;
		vec2 put=along*flow.x+vec2(-along.y,along.x)*flow.y;
		seen.xy+=put;
		if(single_drop>.5) flow=put/size.y;
		vec3 still=(INV_VIEW_MATRIX*vec4(seen,1.)).xyz-middle;
		state=vec4(cover,mist,tone,.05+.4*size.y);
		at_pattern=vec2(dot(still.xz,INV_VIEW_MATRIX[0].xz),.45*still.y)*.17+r.xy*7.;
		above=still.y+middle.y-foot;
		NORMAL=unit(VIEW_MATRIX[1].xyz+vec3(0.,0.,.8),vec3(0.,0.,1.));
		light_at=open_shade(middle);
		VERTEX=seen;
	}
}

void fragment(){
	float rim=dot(corner,corner);
	if(rim>1.) discard;
	float pixel=-VERTEX.z*2./abs(PROJECTION_MATRIX[1][1]*VIEWPORT_SIZE.y),shine=0.,through=1.;
	vec3 ray=mat3(VIEW_MATRIX)*key_ray,foam=vec3(.66,.71,.75)*light_at;
	vec4 look;
	if(single_drop>.5){
		look=single(corner,flow,state.z,ray,vec3(.16,.30,.34)*light_at,foam,shine);
		look.a*=state.x;
	}
	else{
		// Where it is thin, mist gives way to drops.
		rim=clamp(rim+1.5*(.5-field(corner*vec2(.13,.24)+cells.z*vec2(.37,.61)))*smoothstep(0.,.35,rim),0.,1.);
		float large=field(at_pattern),lump=field(at_pattern*vec2(3.1,2.7)+.37);
		float thick=state.x*(1.-rim)*(1.-rim)*smoothstep(.30,.66,.5*large+.5*lump+.10*(1.-rim)),fill=1.-exp(-thick),wide=mix(.17,.40,state.y)*cells.y;
		if(fill<.02) discard;
		vec2 one=drops(flow,cells.xy,wide,.8*fill,pixel,cells.z),two=drops(flow+.37*cells.xy,cells.xy*2.6,2.*wide,.4*fill,pixel,cells.z+41.);
		float drop=max(one.x,two.x),sun=clamp(state.z+1.3*(lump-.5)+.5*(large-.5)+.28*drop*(two.x>.5?two.y:one.y),0.,1.);
		look=vec4(foam*mix(vec3(.42,.50,.58),vec3(1.05),smoothstep(0.,1.,sun)),1.-(1.-drop)*(1.-state.y*fill*fill));
		through=.6*(1.-fill);
	}
	float raw=textureLod(scene_depth,SCREEN_UV,0.).r;
	vec4 ground=INV_PROJECTION_MATRIX*vec4(SCREEN_UV*2.-1.,raw,1.);
	look.a*=clamp((VERTEX.z-ground.z/ground.w)/state.w,0.,1.)*smoothstep(-.1,.4,above);
	ALBEDO=look.rgb;
	ALPHA=look.a;
	ROUGHNESS=1.;
	SPECULAR=0.;
	BACKLIGHT=vec3(through,shine,0.);
}
