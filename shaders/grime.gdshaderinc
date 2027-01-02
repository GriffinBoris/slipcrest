// Mud, dust and water that a ride leaves on machines and riders. Every surface
// reads one state per vehicle, and each part knows its place on the machine at
// rest, so a splash runs on from the frame to a boot without a seam.
#include "res://shaders/unit.gdshaderinc"
uniform sampler2D mud_map : filter_linear_mipmap, repeat_enable;
uniform float buildup : hint_range(0.,1.) = 0.;
// Mud, its dampness, the share washed off below the tide line and the height
// that is still wet. Heights are in metres above the foot of the tires.
uniform vec4 grime = vec4(0.);
uniform float tide = 0.;
// Front and rear axle, tire radius and half the track.
uniform vec4 axles = vec4(.7,-.7,.35,.4);
uniform float splash = 1.;
// The share of the skylight that reaches the machine. A tunnel keeps most of it out.
uniform float skylight = 1.;
// The transform of the part at rest, by rows, and the hub of a turning part.
instance uniform vec4 rest_x = vec4(1.,0.,0.,0.);
instance uniform vec4 rest_y = vec4(0.,1.,0.,0.);
instance uniform vec4 rest_z = vec4(0.,0.,1.,0.);
instance uniform vec2 hub = vec2(0.);

struct Grime {
	float mud;
	float fresh;
	float wet;
	float dust;
	float film;
	vec3 colour;
	float height;
};

vec3 at_rest(vec4 p){
	return vec3(dot(rest_x,p),dot(rest_y,p),dot(rest_z,p));
}

// How much of the spray lands here. It is thickest around the tires, behind
// them and low on the body, and thins out into single drops higher up.
float splatter(vec3 p,vec3 n,float low){
	if(hub.x>0.)return mix(.66,1.15,smoothstep(.5,.95,length(p.yz-hub)/axles.z));
	float side=smoothstep(axles.w-.55,axles.w-.12,abs(p.x));
	vec2 ahead=vec2(length(p.yz-vec2(axles.z,axles.x)),length(p.yz-vec2(axles.z,axles.y)));
	vec2 arch=1.-smoothstep(vec2(axles.z),vec2(axles.z+.40),ahead);
	vec2 back=axles.xy-p.z;
	vec2 plume=smoothstep(vec2(.05),vec2(.35),back)*(1.-smoothstep(vec2(.5),vec2(1.5),back))
		*(1.-smoothstep(axles.z*.8,axles.z*3.4,p.y));
	float near=max(max(arch.x,arch.y),.72*max(plume.x,plume.y))*(.55+.45*side);
	float under=1.-smoothstep(axles.z*.5,axles.z*3.1,low);
	float facing=.10*max(0.,n.z)+.12*max(0.,-n.y)-.10*max(0.,n.y);
	return .20+.58*under+.62*near+facing;
}

// Takes the position and normal in the part's own space.
Grime gather(vec3 vertex,vec3 normal,float cavity){
	Grime g=Grime(0.,0.,0.,buildup,0.,vec3(0.),0.);
	// The state is shared by the whole surface, so clean ones stop here.
	if(buildup+grime.x+grime.z+grime.w<.004)return g;
	vec3 p=at_rest(vec4(vertex,1.));
	vec3 n=unit(at_rest(vec4(normal,0.)),vec3(0.,1.,0.));
	float broad=texture(mud_map,(p.zy+p.x*vec2(.62,-.41))*.43).r;
	// Fine dust settles on whatever faces up and stays in the corners.
	// A wheel shows every side to the sky in turn.
	float ledge=hub.x>0. ? .35 : max(0.,n.y);
	g.film=buildup*(.52*ledge*ledge+.42*(1.-cavity)+.10)*(.55+.75*broad);
	if(grime.x+grime.z+grime.w<.004)return g;
	float low=hub.x>0. ? hub.x-length(p.yz-hub) : p.y;
	vec3 w=pow(abs(n),vec3(6.));
	w/=max(.001,dot(w,vec3(1.)));
	vec3 q=p*2.;
	vec4 m=w.x*texture(mud_map,q.zy)+w.y*texture(mud_map,q.xz)+w.z*texture(mud_map,q.xy);
	float ragged=.07*(broad-.5)+.05*(m.r-.5);
	g.wet=smoothstep(0.,.05,grime.w)*(1.-smoothstep(-.07,.04,low-grime.w+2.*ragged));
	float washed=grime.z*(1.-smoothstep(-.015,.02,low-tide+ragged));
	g.dust*=1.-washed;
	g.film*=1.-max(washed,g.wet);

	float amount=grime.x*splash*splatter(p,n,low);
	float lumps=.62*m.r+.38*broad+.16*(1.-cavity);
	float bare=1.-smoothstep(.22,.92,amount);
	float cake=smoothstep(bare-.03,bare+.05,lumps)*smoothstep(.2,.3,amount);
	float open=1.-.92*amount;
	float drops=smoothstep(open,open+.05,m.b);
	float thick=clamp((lumps-bare)*1.6,0.,1.)*cake;
	// Thin mud dries first, then the lumps. Dripping water keeps it dark.
	g.fresh=max(smoothstep(.10,.55,grime.y+.34*(thick-.4)+.22*(broad-.5)),g.wet);
	float dry=1.-g.fresh;
	float held=smoothstep(-.03,.03,m.a-dry*(1.-smoothstep(.1,.95,amount)));
	float crack=dry*cake*(1.-m.g);
	g.mud=max(cake*held,drops)*(1.-washed);
	vec3 clay=mix(vec3(.235,.166,.105)*(.74+.42*m.r),vec3(.045,.030,.018)*(.70+.60*m.r),g.fresh);
	g.colour=clay*(1.-.62*crack);
	g.height=g.mud*(.0030*thick+.0014*drops+.0012*held*cake)-.0016*crack;
	return g;
}

// Water darkens cloth and dirt but only glazes paint. Mud hides either.
void soak(Grime g,float porous,inout vec3 colour,inout float rough,inout float metal,inout float shine){
	colour=mix(colour,vec3(.44,.325,.215),g.film);
	rough=mix(rough,.88,g.film);
	metal*=1.-g.film;
	colour*=1.-g.wet*mix(.10,.50,porous);
	rough=mix(rough,mix(.09,.42,porous),.9*g.wet);
	shine=mix(shine,.5,g.wet);
	colour=mix(colour,g.colour,g.mud);
	rough=mix(rough,mix(.94,.42,g.fresh),g.mud);
	metal*=1.-g.mud;
	shine=mix(shine,mix(.2,.42,g.fresh),g.mud);
}

#include "res://shaders/bump.gdshaderinc"
vec3 raised(vec3 n,vec3 view_pos,float height){
	if(grime.x<.004)return n;
	vec3 slope=bump_slope(height,view_pos,n);
	// Seen edge on, one pixel spans the whole lump.
	float facing=smoothstep(.04,.42,dot(n,-unit(view_pos,vec3(0.,0.,-1.))));
	return unit(n-facing*clamp(slope,vec3(-.5),vec3(.5)),n);
}
