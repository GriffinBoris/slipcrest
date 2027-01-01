shader_type spatial;
render_mode blend_mix,depth_draw_never,cull_disabled,skip_vertex_transform,shadows_disabled;
// The water of a vent. It comes in throws, one after the other. Each leaves the ground with
// the push of that moment, its tip first and fastest, so it draws out into a spear that
// shoots up through what falls back. Everything follows from the clock, so a replay shows
// the same water. An instance is a body of water with some single drops around it: UV2.x is
// 0 for the body and counts the drops. The machines feel these numbers in Geyser.cs.
#include "res://shaders/clouds.gdshaderinc"
#include "res://shaders/breeze.gdshaderinc"
#include "res://shaders/torn.gdshaderinc"
#include "res://shaders/white_water.gdshaderinc"
#include "res://shaders/geyser.gdshaderinc"
#include "res://shaders/unit.gdshaderinc"
// So many throws are on their way at once.
const float THROWS=9.;
uniform float since; // Seconds since the outbreak, negative before it
uniform float high;
uniform float wide;
uniform float lasts;
uniform vec3 riders[4]; // Whoever is near
uniform sampler2D scene_depth : hint_depth_texture,repeat_disable,filter_nearest;
varying flat float single_drop;
varying vec2 corner;
varying vec2 flow; // Metres from the middle, along the flight and across it, or widths of a drop
// How much water the eye looks through, what share of it is mist and not drops, how much sun
// reaches it or how many pixels a drop is wide, and how softly it meets the ground.
varying vec4 state;
varying vec2 at_pattern;
varying flat vec3 cells;
varying vec3 light_at;
varying flat vec3 rider; // The one that this piece may hide from the eye

void vertex(){
	corner=VERTEX.xy;
	VERTEX=vec3(0.);
	single_drop=step(1.,UV2.x);
	float most=sqrt(max(0.,19.62*high)),gap=2.6*most/(9.81*THROWS),id=float(INSTANCE_ID),slot=mod(id,THROWS);
	// One in three only climbs a little and falls outward, one after the other: the foot of the
	// column. Some more splash up from the crust where the water comes down.
	float lot=fract(id*.61803399),period=THROWS*gap,phase=slot/THROWS;
	bool splash=lot>.88,foot=lot<.34||splash,loose=fract(lot*17.)<.35;
	if(foot){period*=splash?.12:.25;phase=fract(id*.7548777);}
	float turns=floor(since/period-phase);
	vec4 whole=chances((turns+phase)*31.7+high),r=chances(id*3.17+turns*1.31),s=chances(id*5.71+turns*2.3+19.7),d=chances(id*9.1+UV2.x*37.7+turns);
	float left=(turns+phase)*period+(foot?0.:(.6*whole.x+1.3*r.x)*gap),age=since-left;
	float push=push_at(splash?left-.14*most:left,lasts);
	// Before a throw the mouth foams over.
	if(foot&&!splash) push=max(push,.22*boil_at(left));
	if(push>.02&&age>0.){
		vec3 root=MODEL_MATRIX[3].xyz;
		vec2 wind=wind_here(root.xz);
		float reach=foot?mix(.12,.46,r.y):mix(.74,1.,whole.y)*mix(1.,.56,r.x)*(1.-.08*r.y);
		if(splash){
			reach=mix(.05,.15,r.y*r.y);
			root.xz+=(vec2(cos(TAU*whole.x),sin(TAU*whole.x))*mix(1.1,3.2,whole.y)+wind*whole.z)*wide*(.4+.6*push);
			root.y=max(base(root.xz),standing(root.xz));
		}
		float around=TAU*s.x,off=sqrt(max(0.,-log(max(.03,r.z))))*(loose?1.35:.85);
		// What tears off the sides flies wider, each drop its own way.
		if(single_drop>.5){
			reach*=mix(.80,1.08,d.x);
			around+=1.6*(d.y-.5);
			off=off*(.8+.9*d.z)+.25*d.w;
		}
		float speed=push*most*reach,apart=age*9.81/max(speed,.1);
		float spread=foot?mix(.04,.13,s.y)*most*push:(.022+.030*r.x)*most;
		vec2 way=vec2(cos(around),sin(around)),lean=(whole.zw*2.-1.)*.045*most*(foot?0.:1.);
		vec3 middle=root+vec3(0.,speed*age-4.905*age*age,0.);
		middle.xz+=lean*age+wind*(.10+.05*single_drop+.12*d.w*single_drop)*age*age;
		vec3 p=middle;
		p.xz+=way*off*(wide*(.26+.5*r.x)+spread*age);
		vec3 motion=vec3(way.x*off*spread+lean.x,speed-9.81*age,way.y*off*spread+lean.y);
		vec3 seen=(VIEW_MATRIX*vec4(p,1.)).xyz,pace=mat3(VIEW_MATRIX)*motion;
		float pixel=-seen.z*2./abs(PROJECTION_MATRIX[1][1]*VIEWPORT_SIZE.y),quick=length(pace.xy);
		// A body keeps the way it left, for its tip goes on ahead of its end.
		vec2 along=unit((single_drop>.5?pace:mat3(VIEW_MATRIX)*(motion+vec3(0.,9.81*age,0.))).xy,vec2(0.,1.)),size;
		float cover,torn=smoothstep(.45,1.2,apart-(foot?0.:.45*(1.-r.x))),mist=0.,tone=0.;
		if(single_drop>.5){
			// A streak as long as it flies in 1/300 s, and never thinner than a pixel.
			float width=.007*wide*mix(.4,2.6,d.z*d.z*d.z*d.z);
			size=vec2(.0016*quick,0.)+max(width,.6*pixel);
			cover=min(1.,width/(.6*pixel))*smoothstep(0.,.12,apart);
			tone=width/pixel;
			cells=vec3(0.);
		}
		else{
			float grown=wide*(splash?.10+.12*s.y:foot?.34+.30*s.y:.28+.20*s.y)+.026*most*(.5+1.2*s.z*s.z)*min(age,.09*most);
			// The tip of a throw is long and narrow.
			float tip=foot?0.:(1.-r.x)*(1.-r.x);
			size=grown*vec2(1.+min(1.6,.07*quick)+1.5*tip+.8*torn*s.w,1.-.4*tip)*(loose?1.3:1.);
			mist=splash?.35:loose?.12:mix(1.,.30,torn);
			cover=(loose?.8:mix(2.6,1.1,torn));
			float grain=max(.0045*wide*(1.+s.w),.62*pixel);
			cells=vec3(grain*vec2(1.25+2.2*torn*s.x,1.)*(loose?5.:3.),floor(97.*r.y));
		}
		// Whoever is in it looks through what flies close by.
		cover*=smoothstep(0.,.05,age)*(single_drop>.5?smoothstep(1.,3.,-seen.z):smoothstep(2.5,7.5,-seen.z))*smoothstep(2.6,2.1,apart);
		if(cover>.01&&seen.z<-.5){
			flow=corner*size;
			vec2 put=along*flow.x+vec2(-along.y,along.x)*flow.y;
			seen.xy+=put;
			if(single_drop>.5) flow=put/size.y;
			vec3 at=(INV_VIEW_MATRIX*vec4(seen,1.)).xyz,away=at-MODEL_MATRIX[3].xyz,still=at-middle;
			// The side of the column that is turned to the sun is white, the other lies in its shade.
			if(splash) tone+=.8*(1.-single_drop);
			else if(single_drop<.5) tone=.42+.40*dot(vec3(away.x,0.,away.z),key_ray)/(wide+.09*max(0.,away.y))+.55*(whole.w-.5)+.35*(off-.8)-(foot?-.10:.30*(1.-r.x)*(1.-torn));
			state=vec4(cover,mist,tone,.05+.4*size.y);
			at_pattern=vec2(dot(still.xz,INV_VIEW_MATRIX[0].xz),.45*still.y)*(.25/wide)+whole.xy*7.;
			NORMAL=unit(VIEW_MATRIX[1].xyz+vec3(0.,0.,.8),vec3(0.,0.,1.));
			// Low down it is so thick that it takes on the colour of the water.
			light_at=open_shade(p)*mix(vec3(.84,.98,1.04),vec3(1.),smoothstep(0.,.25,away.y/high));
			VERTEX=seen;
			vec3 from=(VIEW_MATRIX*vec4(p,1.)).xyz;
			float nearest=9.;
			rider=vec3(0.,0.,1.);
			for(int i=0;i<4;i++){
				vec3 one=(VIEW_MATRIX*vec4(riders[i]+vec3(0.,.4,0.),1.)).xyz;
				float beside=length(from.xy*(one.z/from.z)-one.xy);
				if(one.z<-1.&&beside<nearest){nearest=beside;rider=one;}
			}
		}
	}
}

void fragment(){
	// Water draws out into a point ahead and frays behind.
	vec2 shape=corner/vec2(1.,single_drop>.5?1.:mix(1.,.45,smoothstep(-.2,1.,corner.x)*state.y));
	float rim=dot(shape,shape);
	if(rim>1.) discard;
	float pixel=-VERTEX.z*2./abs(PROJECTION_MATRIX[1][1]*VIEWPORT_SIZE.y),shine=0.,through=1.;
	vec3 ray=mat3(VIEW_MATRIX)*key_ray,day=bounded(light_at),foam=vec3(.60,.65,.69)*day;
	vec4 look;
	if(single_drop>.5){
		look=single(corner,flow,state.z,ray,vec3(.16,.30,.34)*day,foam,shine);
		look.a*=state.x;
	}
	else{
		// The throw has thick and thin places. Where it is thin, mist gives way to drops.
		rim=clamp(rim+1.5*(.5-field(corner*vec2(.13,.24)+cells.z*vec2(.37,.61)))*smoothstep(0.,.35,rim),0.,1.);
		float large=field(at_pattern),lump=field(at_pattern*vec2(3.1,2.7)+.37);
		float thick=state.x*(1.-rim)*(1.-rim)*smoothstep(.30,.66,.5*large+.5*lump+.10*(1.-rim)),fill=1.-exp(-thick),drop_wide=mix(.17,.40,state.y)*cells.y;
		if(fill<.02) discard;
		vec2 one=drops(flow,cells.xy,drop_wide,.8*fill,pixel,cells.z),two=drops(flow+.37*cells.xy,cells.xy*2.6,2.*drop_wide,.4*fill,pixel,cells.z+41.);
		float drop=max(one.x,two.x),sun=clamp(state.z+1.5*(lump-.5)+.5*(large-.5)+.28*drop*(two.x>.5?two.y:one.y),0.,1.);
		look=vec4(foam*mix(vec3(.24,.34,.45),vec3(1.05),smoothstep(0.,1.,sun)),1.-(1.-drop)*(1.-state.y*fill*fill));
		through=.6*(1.-fill);
	}
	float raw=textureLod(scene_depth,SCREEN_UV,0.).r;
	vec4 ground=INV_PROJECTION_MATRIX*vec4(SCREEN_UV*2.-1.,raw,1.);
	look.a*=clamp((VERTEX.z-ground.z/ground.w)/state.w,0.,1.);
	// What flies between the eye and a rider lets them be seen.
	look.a*=1.-.88*smoothstep(1.9,.7,length(VERTEX.xy*(rider.z/VERTEX.z)-rider.xy))*smoothstep(-.4,.6,VERTEX.z-rider.z);
	ALBEDO=look.rgb;
	ALPHA=look.a;
	ROUGHNESS=1.;
	SPECULAR=0.;
	BACKLIGHT=vec3(through,shine,0.);
}
