// The sheet of soil behind a tire. One instance is a short stretch of time: both ends
// know where the tire was, how it threw and how long ago. The place of every grain
// since then follows from its flight, so nothing has to be simulated or sent.
// WheelSpray.Sheet.cs fills the rows and builds the slices.
#include "res://shaders/clouds.gdshaderinc"
uniform vec3 wind;
// How thick the sheet is here, how high the grain left (0..1), how far aside (-1..1)
// and seconds in the air.
varying vec4 flown;
// Metres along the slice, how far one end of the strip leans over the other along it
// and across it, then the pulse of the lugs.
varying vec4 spot;
// The row of the slice and a chance of its own, plus one in a shell. The same for both
// triangles.
varying flat vec2 patch_id;

vec2 ends(float packed){
	float a=floor(packed/4096.);
	return vec2(a,packed-a*4096.)/4095.;
}
vec3 unpack(float packed){
	vec3 c=vec3(floor(packed/65536.),mod(floor(packed/256.),256.),mod(packed,256.))/255.;
	return c*c;
}
// A lug throws along its own path. What leaves first shoots back low over the ground,
// and what clings longer goes up steeply and still follows the wheel. That bends every
// burst into a hook. The high part is loose, so the air stops it and it falls as a veil.
vec3 fly(vec3 at,vec3 kick,vec3 left,float spread,float girth,float age,float high,float side){
	float drag=mix(.45,1.55,high*high);
	float reach=(1.-exp(-drag*age))/drag;
	vec3 v=vec3(kick.x,0.,kick.z)*mix(1.4,.05,pow(high,1.7))+left*(side*spread*mix(.55,1.,high));
	v.y=kick.y*mix(.05,1.42,high);
	vec3 p=at+left*(side*girth*.5)+v*reach+wind*((age-reach)*high);
	p.y-=9.81*(age-reach)/drag;
	return p;
}

// Smooth, or neighbouring strips would fold over each other into hard lines.
float gust(float pulse){return .62+.76*textureLod(cloud_cells,vec2(pulse*.078125,.37),4.6).r;}

// The air between the grains tumbles, so no edge stays a clean curve.
vec3 tumble(float pulse,float high,float side,float age){
	vec2 at=vec2(pulse*.21875,high*.55+side*.23);
	vec3 n=vec3(textureLod(cloud_cells,at,4.5).r,textureLod(cloud_cells,at+vec2(.5,.31),4.5).r,textureLod(cloud_cells,at+vec2(.25,.67),4.5).r)-.5;
	return n*vec3(1.4,1.9,1.4)*min(age,.9)*(.25+high);
}

// Returns the point in the world. The rest goes into the varyings of the same names.
vec3 strip(vec3 corner,float share,mat4 rows,vec4 later,vec4 packs,out vec3 face,out vec4 flight,out vec4 place,out vec2 id){
	float k=corner.x;
	bool shell=corner.z>1.5;
	float side=shell ? corner.y*2.-1. : corner.z;
	// A shell is a round back, not a board.
	float high=shell ? (corner.z-2.)*(1.-.55*side*side) : corner.y;
	vec3 from=vec3(rows[0].x,rows[1].x,rows[2].x),to=vec3(rows[0].y,rows[1].y,rows[2].y);
	vec3 kick0=vec3(rows[0].z,rows[1].z,rows[2].z);
	float age0=rows[3].x;
	vec2 step_pulse=ends(rows[3].y)*vec2(.1,4.);
	vec2 pulse_turn=ends(rows[3].z);
	float turn=pulse_turn.y*TAU;
	vec3 left=vec3(cos(turn),0.,-sin(turn));
	vec2 amount=ends(later.w)*4.,spread=ends(packs.x)*8.;
	float girth=ends(packs.w).y;
	float age1=max(0.,age0-step_pulse.x);
	// No two lugs find the same grip, so the plume is uneven.
	float pulse0=pulse_turn.x*64.,pulse1=pulse0+step_pulse.y;
	vec3 kick=mix(kick0,later.xyz,.5);
	kick0*=gust(pulse0);
	vec3 kick1=later.xyz*gust(pulse1);
	vec3 p0=fly(from,kick0,left,spread.x,girth,age0,high,side);
	vec3 p1=fly(to,kick1,left,spread.y,girth,age1,high,side);
	p0+=tumble(pulse0,high,side,age0);
	p1+=tumble(pulse1,high,side,age1);
	vec3 p=mix(p0,p1,k);
	// The next point of the slice tells how far the grains have spread.
	float d=.04,s2=shell ? side+d : side,h2=shell ? (corner.z-2.)*(1.-.55*s2*s2) : high+d;
	vec3 next=k<.5 ? fly(from,kick0,left,spread.x,girth,age0,h2,s2)+tumble(pulse0,h2,s2,age0) : fly(to,kick1,left,spread.y,girth,age1,h2,s2)+tumble(pulse1,h2,s2,age1);
	vec3 along=p1-p0,across=(next-p)*((shell ? 2. : 1.)/d);
	face=cross(across,along);
	float area=max(length(face),1e-5);
	face/=area;
	float slant=max(length(across),1e-5);
	// The same soil over a growing area. Most of it stays low and in the middle.
	float mass=mix(amount.x,amount.y,k)*step_pulse.x;
	float body=mix(1.9,.42,smoothstep(.05,.9,high))*smoothstep(1.02,.82,high)*(1.-.45*side*side);
	// The room it would fill if every lug threw alike. Where the sheet folds many strips
	// lie on top of each other and each counts less, or the folds would show as hard lines.
	vec3 calm=fly(from,kick,left,spread.x,girth,age0,high,side);
	vec3 calm1=fly(to,kick,left,spread.x,girth,age1,high,side);
	vec3 calm2=k<.5 ? fly(from,kick,left,spread.x,girth,age0,h2,s2)-calm : fly(to,kick,left,spread.x,girth,age1,h2,s2)-calm1;
	float room=length(cross(calm1-calm,calm2))*(shell ? 2. : 1.)/d+.0012+.03*step_pulse.x;
	float squeeze=area/room;
	flight=vec4(mass*body*share/room*min(squeeze,1./squeeze),high,side,mix(age0,age1,k));
	place=vec4(slant,dot(along,across)/slant,area/slant,mix(pulse0,pulse1,k));
	id=vec2(corner.y,fract(age0*7.31+from.x*3.7+from.z*5.3+corner.z*.37)*.98+(shell ? 1. : 0.));
	return p;
}
