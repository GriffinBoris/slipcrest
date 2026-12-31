shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, skip_vertex_transform, shadows_disabled;
// What has left the strands of a plume: grains, crumbs and flecks around and between them,
// each a little faster, slower or more to the side, so no strand has a clean outline. One
// triangle is a loose handful of them that faces the eye. It flies by the rule of the strip
// that it belongs to and opens on the way. VERTEX is a corner, UV.x the turn of the handful
// when little is thrown and UV2.x a chance. See WheelSpray.Sheet.cs.
#include "res://shaders/roost.gdshaderinc"
#include "res://shaders/torn.gdshaderinc"
// How many pieces of soil would lie side by side across a handful.
const float WIDE=9.;
varying vec2 corner; // From the middle to 1
varying vec2 metres; // Along the flight and across it
varying flat vec3 pigment;
varying flat vec4 piece; // Metres of room for one, metres across one, how far mud draws it out and a chance
varying flat vec4 look; // How many there are, how wet it shines, whether it is stone, how much of the sky it sees

void vertex(){
	vec4 soil=quarters(INSTANCE_CUSTOM.y);
	vec2 coat=ends(abs(INSTANCE_CUSTOM.w)),amount=ends(COLOR.w)*MOST,step_pulse=ends(MODEL_MATRIX[3].y)*vec2(.1,4.),pulse_turn=ends(MODEL_MATRIX[3].z);
	float crumbly=smoothstep(.002,.0065,soil.x*.02),goo=smoothstep(.12,.6,soil.y);
	vec3 from=vec3(MODEL_MATRIX[0].x,MODEL_MATRIX[1].x,MODEL_MATRIX[2].x),to=vec3(MODEL_MATRIX[0].y,MODEL_MATRIX[1].y,MODEL_MATRIX[2].y);
	float id=UV2.x*157.+fract(from.x*3.7+from.z*5.3)*61.;
	vec4 r=chances(id),s=chances(id+19.7);
	// It leaves up to a few strips early or late.
	float k=r.x*5.-2.,mass=mix(amount.x,amount.y,r.x),age=MODEL_MATRIX[3].x-k*step_pulse.x;
	corner=VERTEX.xy;
	VERTEX=vec3(0.);
	if(UV.x<mass*1.4 && age>.01){
		float turn=pulse_turn.y*TAU,high=mix(r.y*r.y,r.y,.55),side=(2.*r.z-1.)*(1.2+.8*s.y*s.y);
		vec3 left=vec3(cos(turn),0.,-sin(turn)),begin=mix(from,to,k);
		vec3 kick=mix(vec3(MODEL_MATRIX[0].z,MODEL_MATRIX[1].z,MODEL_MATRIX[2].z),COLOR.xyz,clamp(k,0.,1.))*mix(.80,1.24,s.z);
		vec2 open=ends(INSTANCE_CUSTOM.x)*vec2(WIDEST,PI);
		float weight=mix(.10,.55,crumbly);
		vec3 p=fly(begin,kick,left,open,coat.y,age,high,side,weight),way=launch(kick,left,open,high,side)*exp(-slowed(kick,high,weight)*age);
		way.y-=9.81*age;
		vec3 seen=(VIEW_MATRIX*vec4(p,1.)).xyz,pace=mat3(VIEW_MATRIX)*way;
		vec2 along=normalize(pace.xy+vec2(1e-4));
		float pixel=-seen.z*2./abs(PROJECTION_MATRIX[1][1]*VIEWPORT_SIZE.y),grown=(.05+.05*s.w)+(.26+.20*s.w)*min(age,.9);
		// Most of it is close to a strand, where the lugs tear out their bursts.
		float strand=textureLod(cloud_cells,vec2((pulse_turn.x*64.+k*step_pulse.y)*.46875,high*.17+.31),4.).r;
		float many=mix(.35,1.,smoothstep(.36,.56,strand))*min(1.,1.6*mass)*mix(.25,1.,smoothstep(.04,.30,age))*(1.-smoothstep(1.,1.6,age));
		// An eye that follows the machine looks through its plume at the way ahead.
		vec3 eye=p-CAMERA_POSITION_WORLD;
		float away=length(eye),behind=smoothstep(.55,.88,dot(vec2(sin(turn),cos(turn)),normalize(eye.xz+vec2(1e-4))));
		vec2 angle=seen.xy/max(.05,-seen.z);
		many*=1.-.85*behind*smoothstep(-.22,.02,angle.y)*(1.-smoothstep(.08,.38,abs(angle.x)))*(1.-smoothstep(7.,11.,away));
		many*=mix(smoothstep(.5,1.2,away),smoothstep(.9,2.4,away),behind);
		if(many>.01 && seen.z<-.5){
			vec2 size=grown*vec2(1.25,.85),put=corner*size;
			seen.xy+=along*put.x+vec2(-along.y,along.x)*put.y;
			metres=put;
			float across=mix(.0050,mix(.0180,.0205,goo),crumbly)*mix(.7,1.3,s.x);
			// Farther away fewer of them are left to see.
			piece=vec4(max(grown*2./mix(20.,WIDE,crumbly),3.*pixel),across,1.+1.8*goo,floor(id*7.));
			float wet=min(1.,2.*coat.x);
			look=vec4(many*mix(.55,.68,crumbly),goo*smoothstep(.35,.8,wet)*.3,soil.w,mix(.62,1.,high));
			pigment=unpack(INSTANCE_CUSTOM.z)*mix(1.,mix(.62,.80,goo),smoothstep(.08,.6,wet))*open_shade(p);
			VERTEX=seen;
		}
	}
	NORMAL=normalize(mat3(VIEW_MATRIX)*vec3(0.,1.,0.)+vec3(0.,0.,.6));
}

void fragment(){
	float rim=dot(corner,corner);
	if(rim>1.) discard;
	vec2 room=piece.x*vec2(piece.z,1.),g=metres/room;
	g.x+=chance(vec2(floor(g.y),piece.w));
	vec2 id=floor(g);
	float c=chance(id+piece.w);
	if(c>look.x*(1.-rim)) discard;
	float a=fract(c*131.),b=fract(c*311.),d=fract(c*571.),pixel=-VERTEX.z*2./abs(PROJECTION_MATRIX[1][1]*VIEWPORT_SIZE.y);
	// Few are large and most are small.
	float wide=piece.y*(.12+.13*d+.34*d*d*d*d*d*d),drawn_wide=clamp(wide,.52*pixel,.42*piece.x);
	vec2 off=(fract(g)-.5-(vec2(a,b)*2.-1.)*max(0.,.5-drawn_wide/piece.x))*room;
	// Crumbs have corners and are longer than wide. A fleck of mud is a drop with a tail.
	float turn=(a+b)*TAU,s=sin(turn),t=cos(turn),goo=min(1.,(piece.z-1.)*.6);
	vec2 crumb=vec2(off.x*t-off.y*s,(off.x*s+off.y*t)*(1.2+.9*b)),fleck=vec2(off.x/mix(1.1,2.6,b),off.y*(1.15+.3*off.x/drawn_wide));
	crumb.x+=.35*crumb.y;
	float r=mix(mix(max(abs(crumb.x),.75*(abs(crumb.x)+abs(crumb.y))),length(fleck),goo),length(off),smoothstep(1.6,.8,drawn_wide/pixel))/drawn_wide;
	float edge=.6*pixel/drawn_wide,cover=smoothstep(1.+edge,1.-edge,r)*min(1.,1.6*wide*wide/(drawn_wide*drawn_wide)+.12);
	if(cover<.02) discard;
	// A crumb is two broken faces, one turned to the light more than the other.
	float face=mix(sign(crumb.x-.3*(b-.5)*drawn_wide),off.y/drawn_wide,goo);
	NORMAL=normalize(NORMAL+vec3(off/drawn_wide*.5,0.)+.35*face*vec3(t,s,0.));
	ALBEDO=pigment*mix(.62,1.12,b)*(1.+.16*face)*mix(1.,.35+1.1*field(metres*23.),smoothstep(3.,8.,drawn_wide/pixel))*mix(1.,mix(.55,1.35,a),look.z)*look.w;
	ALPHA=cover;
	ROUGHNESS=mix(1.,.35,look.y);
	SPECULAR=mix(.05,.4,look.y);
	BACKLIGHT=pigment*.3;
}
