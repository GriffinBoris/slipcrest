shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, skip_vertex_transform;
// Dry sand that has come loose from the body of its plume. Every triangle is a pinch of a dozen
// grains that flies on its own by the rule of the strip it belongs to, a little faster, slower
// or more to the side than the others, and opens on the way. VERTEX is a corner, UV.x the turn
// of the pinch when little is thrown and UV2.x a chance. See WheelSpray.Sheet.cs.
#include "res://shaders/roost.gdshaderinc"
#include "res://shaders/torn.gdshaderinc"
#include "res://shaders/unit.gdshaderinc"
// Metres across a common grain, and how many would lie side by side across a pinch.
const float ACROSS=.0034,ROOM=4.4;
varying vec2 corner; // From the middle to 1
varying flat vec4 pigment; // The colour, and how much one grain hides
varying flat vec4 pinch; // Pixels across its room for one grain, and from the middle of one to its rim, then how many there are and a chance
varying flat float deep; // How much light gets to it

void vertex(){
	vec2 amount=ends(COLOR.w)*MOST;
	float sandy=1.-smoothstep(.002,.0065,quarters(INSTANCE_CUSTOM.y).x*.02);
	vec3 from=vec3(MODEL_MATRIX[0].x,MODEL_MATRIX[1].x,MODEL_MATRIX[2].x),to=vec3(MODEL_MATRIX[0].y,MODEL_MATRIX[1].y,MODEL_MATRIX[2].y);
	float id=UV2.x*157.+fract(from.x*3.7+from.z*5.3)*61.;
	vec4 r=chances(id),s=chances(id+19.7);
	// It leaves up to a strip early or late, so no strip shows.
	float k=r.x*3.-1.,age=MODEL_MATRIX[3].x-k*passing(MODEL_MATRIX[3].y).x,mass=mix(amount.x,amount.y,clamp(k,0.,1.));
	// The thicker the throw, the more of its grains hide behind others.
	float many=sandy*(1.-exp(-.26*mass));
	corner=VERTEX.xy;
	VERTEX=vec3(0.);
	// Some fall out of the air early and a few stay to the end.
	if(UV.x<many && age>.0 && age<.55+1.5*s.y){
		float turn=ends(MODEL_MATRIX[3].z).y*TAU,high=mix(r.y,r.y*r.y,.35),side=(r.z+r.w-1.)*1.2;
		vec3 left=vec3(cos(turn),0.,-sin(turn));
		float aside=s.w*s.w*s.w,stray=smoothstep(.15,.7,max(aside,abs(s.x+s.z-1.)));
		vec3 kick=mix(vec3(MODEL_MATRIX[0].z,MODEL_MATRIX[1].z,MODEL_MATRIX[2].z),COLOR.xyz,clamp(k,0.,1.))*(1.+.24*(s.x+s.z-1.));
		vec3 p=fly(mix(from,to,k),kick,left,opening(INSTANCE_CUSTOM.x).yz,coating(INSTANCE_CUSTOM.w).z,age,high,side,.4*aside);
		vec3 eye=p-CAMERA_POSITION_WORLD;
		float away=length(eye);
		vec3 seen=(VIEW_MATRIX*vec4(p,1.)).xyz;
		// An eye that follows the machine looks through its plume at the way ahead.
		float behind=smoothstep(.55,.88,dot(vec2(sin(turn),cos(turn)),unit(eye.xz,vec2(0.,1.))));
		vec2 angle=seen.xy/max(.05,-seen.z);
		many*=1.-.80*behind*smoothstep(-.22,.02,angle.y)*(1.-smoothstep(.08,.38,abs(angle.x)))*(1.-smoothstep(7.,11.,away));
		if(UV.x<many && seen.z<-.5){
			// No grain is drawn smaller than a pixel. Farther away fewer of them stand for all, so
			// they hide as much as before.
			float pixel=-seen.z*2./abs(PROJECTION_MATRIX[1][1]*VIEWPORT_SIZE.y),shown=max(ACROSS,1.45*pixel),wide=.032+min(age,1.)*(.08+.16*r.w+.44*stray);
			// One that strays is torn wide open, or its few grains would be seen to fly together.
			pinch=vec4(2.*wide/(ROOM*pixel),.5*shown/pixel,mix(.8,.34,stray)*min(1.,2.6*ACROSS*ACROSS/(shown*shown)),floor(id*7.));
			// Deep in the plume little light gets to a grain.
			deep=exp(-.10*mass*exp(-6.*age))*mix(.3,1.,smoothstep(.0,.5,high));
			pigment=vec4(unpack(INSTANCE_CUSTOM.z)*mix(vec3(.40,.36,.33),vec3(1.04,1.02,1.),deep)*open_shade(p),
				// From afar one that is out on its own would only be a bright dot.
				mix(.92,.25,smoothstep(.006,.016,pixel))*smoothstep(many,.8*many,UV.x)*smoothstep(.5,1.4,away));
			VERTEX=seen+vec3(corner*wide,0.);
		}
	}
	NORMAL=mat3(VIEW_MATRIX)*vec3(0.,1.,0.);
}

void fragment(){
	if(dot(corner,corner)>1.) discard;
	vec2 at=corner*.5*ROOM,cell=floor(at);
	float c=chance(cell+pinch.w);
	if(c>pinch.z) discard;
	// Most are small and a few are large. None reaches out of its room, or it would be cut.
	float a=fract(c*131.),b=fract(c*311.),d=fract(c*571.),rim=pinch.y*(.72+.9*d*d*d),edge=min(.5,(rim+.5)/pinch.x);
	float cover=clamp(rim-length(at-cell-mix(vec2(edge),vec2(1.-edge),vec2(a,b)))*pinch.x+.5,0.,1.);
	if(cover<.02) discard;
	ALBEDO=pigment.rgb*mix(.60,1.5,fract(c*1733.));
	ALPHA=cover*pigment.a;
	ROUGHNESS=1.;
	SPECULAR=0.;
	BACKLIGHT=vec3(deep);
}

// The same light as in roost.gdshader, so a grain that leaves the body keeps its colour.
void light(){
	float lit=.32+pow(max(0.,dot(-VIEW,LIGHT)),4.)*BACKLIGHT.r;
	float reach=LIGHT_IS_DIRECTIONAL ? .14+.86*mix(ATTENUATION,sqrt(max(0.,ATTENUATION)),.4) : ATTENUATION;
	DIFFUSE_LIGHT+=LIGHT_COLOR*(lit/PI)*reach;
}
