shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, skip_vertex_transform;
// Soil that has come loose from the body of its plume. Every triangle is a pinch of a dozen
// pieces that flies on its own by the rule of the strip it belongs to, a little faster, slower
// or more to the side than the others, and opens on the way. VERTEX is a corner, UV.x the turn
// of the pinch when little is thrown and UV2.x a chance. See WheelSpray.Sheet.cs.
#include "res://shaders/roost.gdshaderinc"
#include "res://shaders/torn.gdshaderinc"
#include "res://shaders/unit.gdshaderinc"
#include "res://shaders/soil.gdshaderinc"
// Metres across a common grain of sand.
const float ACROSS=.0034;
varying vec2 corner; // From the middle to 1, in rooms for one piece
varying flat vec4 pigment; // The colour, and how much one piece hides
varying flat vec4 pinch; // Pixels across its room for one piece, and from the middle of one to its rim, then how many there are and a chance
varying flat vec4 kind; // How much light gets to it, how crumbly and sticky it is and how wet it shines
varying flat vec2 rooms; // From the middle of the pinch to its rim, and how far its pieces are lit by their own shape

void vertex(){
	vec4 soil=quarters(INSTANCE_CUSTOM.y);
	vec3 coat=coating(INSTANCE_CUSTOM.w);
	vec2 amount=ends(COLOR.w)*MOST;
	float crumbly=smoothstep(.002,.0065,soil.x*.02),goo=crumbly*smoothstep(.12,.6,soil.y);
	vec3 from=vec3(MODEL_MATRIX[0].x,MODEL_MATRIX[1].x,MODEL_MATRIX[2].x),to=vec3(MODEL_MATRIX[0].y,MODEL_MATRIX[1].y,MODEL_MATRIX[2].y);
	float id=UV2.x*157.+fract(from.x*3.7+from.z*5.3)*61.;
	vec4 r=chances(id),s=chances(id+19.7);
	// It leaves up to a strip early or late, so no strip shows.
	float k=r.x*3.-1.,age=MODEL_MATRIX[3].x-k*passing(MODEL_MATRIX[3].y).x,mass=mix(amount.x,amount.y,clamp(k,0.,1.));
	// The thicker the throw, the more of its pieces hide behind others.
	float many=1.-exp(-mix(.26,.8,crumbly)*mass);
	corner=VERTEX.xy;
	VERTEX=vec3(0.);
	// Some fall out of the air early and a few stay to the end.
	if(UV.x<many && age>.0 && age<.55+1.5*s.y){
		float turn=ends(MODEL_MATRIX[3].z).y*TAU,high=mix(r.y,r.y*r.y,.35),side=(r.z+r.w-1.)*mix(1.2,1.5,crumbly);
		vec3 left=vec3(cos(turn),0.,-sin(turn));
		float aside=s.w*s.w*s.w,stray=smoothstep(.15,.7,max(aside,abs(s.x+s.z-1.)));
		vec3 kick=mix(vec3(MODEL_MATRIX[0].z,MODEL_MATRIX[1].z,MODEL_MATRIX[2].z),COLOR.xyz,clamp(k,0.,1.))*(1.+.24*(s.x+s.z-1.));
		vec3 p=fly(mix(from,to,k),kick,left,opening(INSTANCE_CUSTOM.x).yz,coat.z,age,high,side,mix(.4*aside,.55,crumbly));
		vec3 eye=p-CAMERA_POSITION_WORLD;
		float away=length(eye);
		vec3 seen=(VIEW_MATRIX*vec4(p,1.)).xyz;
		// An eye that follows the machine looks through its plume at the way ahead.
		float behind=smoothstep(.55,.88,dot(vec2(sin(turn),cos(turn)),unit(eye.xz,vec2(0.,1.))));
		vec2 angle=seen.xy/max(.05,-seen.z);
		many*=1.-.80*behind*smoothstep(-.22,.02,angle.y)*(1.-smoothstep(.08,.38,abs(angle.x)))*(1.-smoothstep(7.,11.,away));
		if(UV.x<many && seen.z<-.5){
			// None is drawn smaller than a pixel. Farther away fewer of them stand for all, so
			// they hide as much as before.
			float pixel=-seen.z*2./abs(PROJECTION_MATRIX[1][1]*VIEWPORT_SIZE.y),across=mix(ACROSS,soil.x*.02*mix(1.1,1.5,goo),crumbly),shown=max(across,1.45*pixel);
			float wide=(.032+min(age,1.)*(.08+.16*r.w+.44*stray))*mix(1.,1.2,crumbly);
			// One that strays is torn wide open, or its few pieces would be seen to fly together.
			// Large pieces need more room, so fewer fit in.
			rooms=vec2(max(1.,min(2.2,wide/(2.3*shown))),.8*crumbly*smoothstep(.010,.003,pixel));
			pinch=vec4(wide/(rooms.x*pixel),.5*shown/pixel,mix(.8,.34,stray)*min(1.,mix(2.6,2.,crumbly)*across*across/(shown*shown)),floor(id*7.));
			// Deep in the plume little light gets to a piece.
			float wet=min(1.,2.*coat.x),deep=exp(-.10*mass*exp(-6.*age))*mix(.3,1.,smoothstep(.0,.5,high));
			kind=vec4(deep,crumbly,goo,goo*smoothstep(.35,.8,wet)*(1.-smoothstep(.004,.012,pixel)));
			pigment=vec4(unpack(INSTANCE_CUSTOM.z)*mix(vec3(.40,.36,.33),mix(vec3(1.04,1.02,1.),vec3(.9),crumbly),deep)*mix(1.,mix(.66,.80,goo),smoothstep(.08,.6,wet))*open_shade(p),
				// From afar one that is out on its own would only be a bright dot.
				mix(mix(.92,1.,crumbly),.25,smoothstep(.006,.016,pixel))*smoothstep(many,.8*many,UV.x)*smoothstep(.5,1.4,away));
			VERTEX=seen+vec3(corner*wide,0.);
			corner*=rooms.x;
		}
	}
	NORMAL=mat3(VIEW_MATRIX)*vec3(0.,1.,0.);
}

void fragment(){
	if(dot(corner,corner)>rooms.x*rooms.x) discard;
	vec2 cell=floor(corner);
	float c=chance(cell+pinch.w);
	if(c>pinch.z) discard;
	// Most are small and a few are large. None reaches out of its room, or it would be cut.
	float a=fract(c*131.),b=fract(c*311.),d=fract(c*571.),rim=pinch.y*(mix(.72,.34,kind.y)+.9*d*d*d),edge=min(.5,(mix(1.,REACH,kind.y)*rim+.5)/pinch.x);
	// Rows of the screen run down and the plane of the pinch runs up.
	vec2 off=(corner-cell-mix(vec2(edge),vec2(1.-edge),vec2(a,b)))*vec2(pinch.x,-pinch.x);
	vec3 one=piece(off,rim,a,b,kind.y,kind.z);
	if(one.x<.02) discard;
	ALBEDO=pigment.rgb*mix(mix(.60,.75,kind.y),mix(1.5,mix(1.2,1.,kind.z),kind.y),fract(c*1733.));
	ALPHA=one.x*pigment.a;
	relief=rooms.y;
	NORMAL=normalize(mix(NORMAL,vec3(one.yz,1.),.8*kind.y));
	ROUGHNESS=mix(1.,.38,.6*kind.w);
	SPECULAR=.3*kind.w;
	BACKLIGHT=vec3(kind.x*(1.-.75*kind.y));
}
