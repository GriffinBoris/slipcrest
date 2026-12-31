// The sheet of soil behind a tire. One instance is a short stretch of time: both ends
// know where the tire was, how it threw and how long ago. The place of every grain
// since then follows from its flight, so nothing has to be simulated or sent.
// WheelSpray.Sheet.cs fills the rows and builds the slices.
#include "res://shaders/clouds.gdshaderinc"
#include "res://shaders/ends.gdshaderinc"
// One strip in so many carries a curtain, for all of them.
const float CURTAIN=3.;
uniform vec3 wind;
// The middle of the plume, and the way it points along the ground.
uniform vec3 middle;
uniform vec2 axis;
// How thick the sheet is here, how high the grain left (0..1), how far aside (-1..1)
// and seconds in the air.
varying vec4 flown;
// Metres along the slice, how far one end of the strip leans over the other along it
// and across it, then the pulse of the lugs.
varying vec4 spot;
// The row of the slice and a chance of its own, plus one in a curtain. The same for
// both triangles.
varying flat vec2 patch_id;

vec3 unpack(float packed){
	vec3 c=vec3(floor(packed/65536.),mod(floor(packed/256.),256.),mod(packed,256.))/255.;
	return c*c;
}
vec4 chances(float n){
	vec4 p=fract(n*vec4(.1031,.1030,.0973,.1099));
	p+=dot(p,p.wzxy+33.33);
	return fract((p.xxyz+p.yzzw)*p.zywx);
}
// A lug throws along its own path. What leaves first shoots back low over the ground,
// and what clings longer goes up steeply and still follows the wheel. That bends every
// burst into a hook. The high part is loose, so the air stops it and it falls as a veil.
// Water that is pushed aside has left no tread. It rises as one wall that leans out.
bool pushed(vec2 open){return open.y>3.;}
vec3 launch(vec3 kick,vec3 left,vec2 open,float high,float side){
	float away=pushed(open) ? mix(.60,1.25,high) : mix(1.4,.05,pow(high,1.7));
	vec3 v=vec3(kick.x,0.,kick.z)*away+left*(side*open.x*mix(.55,1.,high));
	v.y=kick.y*mix(.05,1.42,high);
	return v;
}
float slowed(float high,float heavy){return mix(.45,mix(1.55,.55,heavy),high*high);}
// Open holds how fast the throw opens to the sides and where on the tread it begins.
vec3 fly(vec3 at,vec3 kick,vec3 left,vec2 open,float girth,float age,float high,float side,float heavy){
	float drag=slowed(high,heavy);
	float reach=(1.-exp(-drag*age))/drag;
	// Crumbs and mud cling to the tread. What leaves later leaves higher up the tire.
	float tire=mix(.32,.46,smoothstep(.14,.32,girth)),leaves=min(open.y+.95*high*heavy,max(1.5,open.y));
	vec2 climb=tire*vec2(sin(leaves)-sin(open.y),cos(open.y)-cos(leaves));
	at+=vec3(normalize(kick.xz+vec2(1e-4))*climb.x,climb.y).xzy;
	vec3 p=at+left*(side*girth*.5)+launch(kick,left,open,high,side)*reach+wind*((age-reach)*high*(1.-.8*heavy));
	p.y-=9.81*(age-reach)/drag;
	return p;
}

// The air between the grains tumbles, so no edge stays a clean curve.
vec3 tumble(float pulse,float high,float side,float age,float heavy){
	// The pulse starts again at 64, so only whole waves fit.
	float a=pulse*TAU/64.,b=high*3.6+side*1.4;
	vec3 n=vec3(sin(a*14.+b)+.6*sin(a*32.-b*1.7+1.),sin(a*17.-b+2.)+.6*sin(a*38.+b*1.3),sin(a*12.+b*1.2+4.)+.6*sin(a*29.-b*2.1+3.));
	return n*vec3(.13,.18,.13)*min(age,.9)*(.25+high)*(1.-.5*heavy);
}

// How much of one slice an eye in this direction needs. Fins stand along the plume for an
// eye beside it, curtains stand across it for one before or behind.
float wanted(vec3 ray,bool curtain){
	float beside=abs(dot(normalize(ray.xz+vec2(1e-4)),vec2(axis.y,-axis.x)));
	return curtain ? 1.-smoothstep(.40,.72,beside) : smoothstep(.40,.72,beside);
}

// Crumbs and mud spread out as they fly, so an old strip cannot stay thick.
float spread_out(float thick,float heavy,float age){return thick/(1.+9.*heavy*age*thick);}

// Returns the point in the world. The rest goes into the varyings of the same names.
vec3 strip(vec3 corner,float share,mat4 rows,vec4 later,vec4 packs,out vec3 face,out vec4 flight,out vec4 place,out vec2 id){
	bool curtain=corner.z>1.5;
	float k=curtain ? 0. : corner.x,high=corner.y,side=curtain ? corner.x*2.-1. : corner.z;
	vec3 from=vec3(rows[0].x,rows[1].x,rows[2].x),to=vec3(rows[0].y,rows[1].y,rows[2].y);
	vec3 kick0=vec3(rows[0].z,rows[1].z,rows[2].z),kick1=later.xyz;
	float age0=rows[3].x;
	vec2 step_pulse=ends(rows[3].y)*vec2(.1,4.);
	vec2 pulse_turn=ends(rows[3].z);
	float turn=pulse_turn.y*TAU;
	vec3 left=vec3(cos(turn),0.,-sin(turn));
	vec2 amount=ends(later.w)*4.,open=ends(packs.x)*vec2(8.,PI);
	float girth=ends(abs(packs.w)).y;
	// The air lets crumbs and mud pass and stops fine sand.
	float heavy=smoothstep(.002,.0065,quarters(packs.y).x*.02);
	float age1=max(0.,age0-step_pulse.x);
	float pulse0=pulse_turn.x*64.,pulse1=pulse0+step_pulse.y,d=.04;
	float mass=mix(amount.x,amount.y,k)*step_pulse.x;
	// Most of the soil stays low and in the middle.
	float body=mix(1.9,.42,smoothstep(.05,.9,high))*smoothstep(1.02,.82,high);
	if(curtain){
		// The foot is older soil than the top and lies where the next curtain begins. They
		// cover each other like tiles, so an eye above them sees no ground between.
		vec3 pace=(to-from)/max(step_pulse.x,1e-4);
		vec3 lag=vec3(1.-high,1.-high-d,1.-high)*CURTAIN*1.5*step_pulse.x;
		vec3 pulses=pulse0-lag*step_pulse.y/max(step_pulse.x,1e-4);
		vec3 p=fly(from-pace*lag.x,kick0,left,open,girth,age0+lag.x,high,side,heavy)+tumble(pulses.x,high,side,age0+lag.x,heavy);
		vec3 up=(fly(from-pace*lag.y,kick0,left,open,girth,age0+lag.y,high+d,side,heavy)+tumble(pulses.y,high+d,side,age0+lag.y,heavy)-p)/d;
		vec3 aside=(fly(from-pace*lag.z,kick0,left,open,girth,age0+lag.z,high,side+d,heavy)+tumble(pulses.z,high,side+d,age0+lag.z,heavy)-p)*(2./d);
		face=cross(up,aside);
		float area=max(length(face),1e-5);
		face/=area;
		float slant=max(length(up),1e-5);
		flight=vec4(spread_out(mass*CURTAIN*body*share/(area+.02),heavy,age0+lag.x),high,side,age0+lag.x);
		place=vec4(slant,dot(aside,up)/slant,area/slant,pulses.x+side*1.7);
		id=vec2(corner.y,fract(from.x*3.7+from.z*5.3)*.98+1.);
		return p;
	}
	vec3 p0=fly(from,kick0,left,open,girth,age0,high,side,heavy)+tumble(pulse0,high,side,age0,heavy);
	vec3 p1=fly(to,kick1,left,open,girth,age1,high,side,heavy)+tumble(pulse1,high,side,age1,heavy);
	vec3 p=mix(p0,p1,k);
	// The next point of the slice tells how far the grains have spread.
	vec3 next=k<.5 ? fly(from,kick0,left,open,girth,age0,high+d,side,heavy)+tumble(pulse0,high+d,side,age0,heavy) : fly(to,kick1,left,open,girth,age1,high+d,side,heavy)+tumble(pulse1,high+d,side,age1,heavy);
	vec3 along=p1-p0,across=(next-p)/d;
	face=cross(across,along);
	float area=max(length(face),1e-5);
	face/=area;
	float slant=max(length(across),1e-5),age=mix(age0,age1,k);
	// The room it would fill if every lug threw alike. Where the sheet folds many strips
	// lie on top of each other and each counts less, or the folds would show as hard lines
	// and solid bars.
	float drag=slowed(high,heavy),still=exp(-drag*age);
	vec3 v=launch(mix(kick0,kick1,.5),left,open,high,side)*still+wind*((1.-still)*high);
	v.y-=9.81*(1.-still)/drag;
	float room=length(cross(to-from-v*step_pulse.x,across))+.0012+.03*step_pulse.x;
	float squeeze=area/room;
	flight=vec4(spread_out(mass*body*share/room,heavy,age)*min(squeeze,1./squeeze),high,side,age);
	place=vec4(slant,dot(along,across)/slant,area/slant,mix(pulse0,pulse1,k));
	id=vec2(corner.y,fract(from.x*3.7+from.z*5.3+corner.z*.37)*.98);
	return p;
}
