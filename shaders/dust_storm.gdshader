shader_type spatial;
render_mode unshaded, depth_draw_never, cull_disabled, fog_disabled, shadows_disabled, blend_premul_alpha;
// The storm as each eye sees it, drawn over the finished scene. A ray finds the
// boiling face of the wall, gathers the dust behind it and then the low dust
// that runs ahead over the ground.
#include "res://shaders/clouds.gdshaderinc"
#include "res://shaders/crossfade.gdshaderinc"
#include "res://shaders/unit.gdshaderinc"
uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;
uniform sampler2D billow : repeat_enable, filter_linear_mipmap;
// Height of the open ground every 32 metres.
uniform sampler2D ground : repeat_disable, filter_linear;
uniform vec3 sunlight;
uniform vec3 skylight;
uniform vec4 haze;
const float THICK=.034;
// How far the low dust runs ahead of the line, how far the lowest puffs lean
// out, how round the corners of the wall are, a height above every crown and how high the
// low dust gets over the ground.
const float SKIRT=600., LIP=190., ROUND=320., CROWN=600., LOW_DUST=150.;

void vertex(){
	POSITION=vec4(VERTEX.xy,1.,1.);
}

float ground_at(vec3 q){
	vec2 p=dust_path.xy*(dust_front.x-q.z)+vec2(dust_path.y,-dust_path.x)*q.x;
	return textureLod(ground,(p+3072.)/6144.,0.).r;
}
// From across the map, up and back from the line to the storm's own bent axes.
vec3 bend(vec3 q){
	float aside=storm_aside(dust_front.x-q.z,q.x);
	return vec3(aside,q.y,q.z-storm_sag(aside));
}
// Metres inside the outline of the storm, seen from above.
float inland(vec3 s){
	vec2 v=ROUND-vec2(s.z,.94*dust_path.w-abs(s.x));
	return ROUND-length(max(v,0.))-min(max(v.x,v.y),0.);
}
// How far the wall stands back at this height. It noses out near the ground
// and rounds over at the top.
float lean(float y, float top){
	return -120.*log(max(1e-6,1.-clamp(y/top,0.,.995)))-34.*exp(-(y-64.)*(y-64.)/3844.);
}
// The height of the crowns along the wall. They sink to both sides, and all of
// them while the storm gathers or falls apart.
float crown(float aside, float stage){
	float side=abs(aside)/dust_path.w;
	return stage*(1.-.68*smoothstep(.35,1.05,side))*STORM_TOP*(.60+.76*textureLod(cloud_cells,vec2(aside*.00031+dust_front.y,dust_front.x/STORM_SPEED*.0021),2.).r);
}
// The face at a point this far inside the outline: x is how far back it stands
// there, yz its slope and w the light in its creases. The puffs lose their
// shape in the dust they stir up near the ground.
vec4 face(vec3 q, float within, float lod, float top, float land){
	float age=dust_front.x/STORM_SPEED;
	// Run the puffs around the corners. Big ones climb slowly and small ones
	// faster. Drawing the small ones along all three axes keeps the flanks of
	// the big ones from smearing.
	float along=q.x-sign(q.x)*max(0.,q.z-within);
	vec4 broad=textureLod(billow,(vec2(along,q.y+.45*within-age*4.1))/780.,lod+1.);
	vec4 fine=textureLod(billow,vec2(q.y+.8*within-age*7.7,along+.6*within)/257.,lod+.5);
	float rise=((broad.r-.5)*96.+(fine.r-.5)*30.)*mix(.35,1.,smoothstep(0.,70.,q.y-land));
	return vec4(lean(q.y-.6*rise,top)-rise,(broad.gb-.5)*3.+(fine.bg-.5)*1.9,broad.a*(.35+.65*fine.a));
}
// Curtains of dust that the gale drives past the eye.
float curtain(vec3 q, float t){
	float drift=dust_front.x*.83;
	float lod=log2(max(1.,t*.06));
	float a=textureLod(cloud_cells,vec2(q.z+drift,q.x*2.3+q.y*3.1)*.0031,lod).r;
	float b=textureLod(cloud_cells,vec2(q.z+drift*1.21+q.y*2.,q.y*5.3-q.x*1.7)*.0113,lod).r;
	return clamp(1.+5.5*(a*.62+b*.38-.5),.12,2.4);
}
// The clouds that the low dust rolls up in: upright cuts through them, blended along the
// way of the storm. Each slants its own way, or an eye that looks along them would see the
// clouds drawn out to rays.
vec4 rolling_cut(vec3 q, float at, float lod){
	return textureLod(billow,q.xy/370.+at*vec2(.37,.61)+(q.z-at)*.13*vec2(sin(at*2.4),cos(at*2.4)),lod);
}
vec4 rolling(vec3 q, float lod){
	q.z/=90.;
	float at=floor(q.z);
	return mix(rolling_cut(q,at,lod),rolling_cut(q,at+1.,lod),smoothstep(0.,1.,q.z-at));
}
// Dust that has risen by this far along the track and not yet settled.
float risen(float back){
	float grown=dust_front.x-back-dust_front.z;
	return smoothstep(0.,700.,grown)*(1.-smoothstep(STORM_TRACK-900.,STORM_TRACK,grown));
}

// The sum of a ramp from nothing at a depth of -6 to one at `full`.
float ramped(float deep, float full){
	float u=max(0.,deep+6.), span=full+6.;
	return u<span?.5*u*u/span:u-.5*span;
}

void fragment(){
	// A pixel on an outline holds some of the bright sky behind it. Take the
	// farthest neighbour so the dust covers that too.
	vec2 texel=1./VIEWPORT_SIZE;
	float z=textureLod(scene_depth,SCREEN_UV,0.).r;
	z=min(z,min(textureLod(scene_depth,SCREEN_UV+vec2(texel.x,0.),0.).r,textureLod(scene_depth,SCREEN_UV-vec2(texel.x,0.),0.).r));
	z=min(z,min(textureLod(scene_depth,SCREEN_UV+vec2(0.,texel.y),0.).r,textureLod(scene_depth,SCREEN_UV-vec2(0.,texel.y),0.).r));
	vec4 view=INV_PROJECTION_MATRIX*vec4(SCREEN_UV*2.-1.,z,1.);
	view.xyz/=view.w;
	vec3 ray=mat3(INV_VIEW_MATRIX)*unit(view.xyz,vec3(0.,0.,-1.));
	vec3 eye=CAMERA_POSITION_WORLD;
	// Turn everything to the storm's straight axes: across, up and back.
	vec2 across=vec2(dust_path.y,-dust_path.x);
	vec3 o=vec3(dot(eye.xz,across),eye.y,dust_front.x-dot(eye.xz,dust_path.xy));
	vec3 r=vec3(dot(ray.xz,across),ray.y,-dot(ray.xz,dust_path.xy));
	vec3 sun=vec3(dot(key_ray.xz,across),key_ray.y,-dot(key_ray.xz,dust_path.xy));

	// Keep to the box the storm can fill.
	vec3 low=vec3(dust_path.z-dust_path.w-190.,-200.,-SKIRT-60.);
	vec3 high=vec3(dust_path.z+dust_path.w+190.,CROWN,STORM_DEPTH+520.);
	vec3 slope=1./(r+vec3(equal(r,vec3(0.)))*1e-6);
	vec3 one=(low-o)*slope, two=(high-o)*slope;
	vec3 enter=min(one,two), leave=max(one,two);
	float t=max(0.,max(enter.x,max(enter.y,enter.z)));
	float end=min(z<=0.?9000.:length(view.xyz),min(leave.x,min(leave.y,leave.z)));
	if(t>=end)discard;
	float stage=mix(.4,1.,risen(0.));
	float start=t;
	// The ground under the foot of the wall.
	float land=ground_at(o+r*clamp(-o.z*slope.z,t,end));
	// The lowest puffs lean out this far ahead of the line.
	if(o.z+r.z*t< -LIP)t=r.z>0.?min(end,(-LIP-o.z)/r.z):end;

	// Close in on the face, then step back to the crossing.
	float lod=0.;
	vec4 front=vec4(0.), beside=vec4(0.);
	vec3 s;
	float inside=-90., last=0., stride=0., closest=end, ahead=0., best=-90.;
	bool found=false;
	for(int i=0;i<44 && t<end;i++){
		lod=clamp(log2(max(1.,t*.0014)),0.,5.);
		s=bend(o+r*t);
		float within=inland(s);
		last=inside;
		// No puff reaches out this far.
		if(within< -130.)inside=within+100.;
		else{
			front=face(s,within,lod,crown(s.x,stage),land);
			inside=within-front.x;
		}
		if(inside>=0.){ found=true; break; }
		if(inside>best){ best=inside; closest=t-stride; ahead=last; beside=front; }
		// Over a low crown the face lies far back. Do not leap past the next one.
		stride=clamp(-inside*.8,2.+t*.024,45.+t*.035);
		t+=stride;
	}
	bool skin=stride>0.;
	if(found && skin){
		t-=stride*inside/max(.001,inside-last);
		s=bend(o+r*t);
		front=face(s,inland(s),lod,crown(s.x,stage),land);
	}

	// Dust throws most light forward, so thin crowns flare against the sun.
	float mu=max(0.,.5+.5*dot(r,sun));
	float forward=.82+1.4*pow(max(0.,mu),9.);
	float through=1., far=0., clear=1., wall_far=0., reach=end;
	vec3 glow=vec3(0.), wall=vec3(0.);

	// A ray that just passes the wall, or runs out of steps beside it, looks for dust where
	// it came closest. So the wall ends where its dust does and not where the search did.
	if(!found){ t=closest; front=beside; s=bend(o+r*t); }
	if(t<end){
		float met=t;
		// The outline turns the face to the side at the flanks.
		vec2 v=max(ROUND-vec2(s.z,.94*dust_path.w-abs(s.x)),vec2(0.))+vec2(.001,0.);
		vec2 out_way=unit(vec2(sign(s.x)*v.y,-v.x),vec2(0.,-1.));
		vec3 normal=unit(vec3(out_way.x+front.y*out_way.y,.45-front.z,out_way.y-front.y*out_way.x),vec3(0.,1.,0.));
		float wrap=skin?max(0.,(dot(normal,sun)+.5)/1.5):0.;
		float crease=skin?front.w:1.;
		// Near the ground and out on the flanks the puffs are lost in thin dust.
		float foot=max(1.-smoothstep(4.,52.,o.y+r.y*t-land),smoothstep(.45,.9,abs(s.x)/dust_path.w));
		// Metres of dust behind it, and how deep in the wall this step begins and ends.
		float gone=0., deep=!skin?inside:found?0.:ahead, before;
		for(int i=0;i<20;i++){
			stride=min(min(max(3.+.004*met+.34*(t-met),-.7*deep),90.+.03*met),end-t);
			vec3 q=bend(o+r*(t+stride));
			float within=inland(q);
			float top=crown(q.x,stage);
			// Every puff is long past by here, except near the crown.
			before=deep;
			deep=within>420. && q.y<120.?200.:within-face(q,within,lod+1.+stride*.03,top,land).x;
			// The mean over the whole step. A single point in it would draw every step as a line.
			float full=46.+.02*met+110.*foot, across_it=deep-before;
			float dense=abs(across_it)>.5?(ramped(deep,full)-ramped(before,full))/across_it:clamp((deep+6.)/(full+6.),0.,1.);
			float thick=THICK*risen(q.z)*dense
				*(1.-smoothstep(560.,STORM_DEPTH,q.z))*(1.-smoothstep(.62,1.02,abs(q.x)/dust_path.w));
			float gust=t<420.?mix(1.,curtain(q,t),(skin?.3:1.)*(1.-smoothstep(120.,420.,t))):1.;
			thick*=gust;
			// Only clear air stands above the crowns.
			thick*=1.-smoothstep(.93,1.22,q.y/top);
			float high=clamp(q.y/STORM_TOP,0.,1.);
			float shallow=skin?exp(-gone*.0065):0.;
			vec3 dust=mix(vec3(.45,.25,.125),vec3(.70,.47,.27),high);
			// Light works its way down through the whole depth of the storm.
			// The sun reaches straight into the thin tail.
			float seep=mix(.17,.70,high*high)*forward+.5*max(0.,sun.z)*smoothstep(500.,1150.,q.z);
			float lit=mix(.03+wrap*wrap*crease*(.22+.78*high)*.62+.16*(forward-.82)*high,.21,.7*foot);
			vec3 beam=sunlight*mix(seep,lit,shallow);
			vec3 fill=skylight*mix(.34+.30*high,mix(crease*(.24+.5*high),.36,.7*foot),shallow);
			float keep=exp(-thick*stride);
			wall+=clear*(1.-keep)*dust*(beam+fill)*mix(1.16,.74,smoothstep(.3,1.9,gust));
			wall_far+=clear*(1.-keep)*(t+.5*stride);
			clear*=keep;
			t+=stride;
			gone+=stride*smoothstep(-20.,10.,deep);
			if(t>=end || clear<.02)break;
		}
		// The search stops at two hundredths. Whatever is left there counts as nothing, or
		// each step it took would show as a patch.
		float rest=max(0.,clear-.02)/.98, whole=(1.-rest)/max(1e-3,1.-clear);
		wall*=whole; wall_far*=whole; clear=rest;
		// The low dust behind a thin rim shows through it.
		reach=mix(met,end,clear);
	}

	// The gale drives low dust ahead of the wall. It thickens and climbs toward
	// the line, so the sand fades into the storm with no edge between them.
	float stop=reach;
	// It clings to the ground, so look how high that gets along the way. The ground at a
	// single place would stand in the sky as a stripe.
	float roof=LOW_DUST+max(max(ground_at(o),ground_at(o+r*min(end,300.))),max(ground_at(o+r*min(end,900.)),ground_at(o+r*min(end,2200.))));
	if(r.y>0.)stop=min(stop,max(start,(roof-o.y)/r.y));
	else if(r.y<0.)start=max(start,min(stop,(roof-o.y)/r.y));
	if(stop>start){
		// A ray along the ground needs more steps, or the grain of its offset shows.
		float steps=clamp(ceil((stop-start)/45.),6.,18.);
		stride=(stop-start)/steps;
		float shade=1.-.8*storm_cast(eye+ray*mix(start,stop,.6));
		float jitter=screen_door(FRAGCOORD.xy);
		// The axes bend slowly, so three points are enough for a whole ray.
		vec3 head=bend(o+r*start), mid=bend(o+r*mix(start,stop,.5)), tail=bend(o+r*stop);
		vec3 arc=2.*(head+tail-2.*mid), turn=tail-head-arc;
		float grown=.015*risen(mid.z);
		for(int i=0;i<int(steps);i++){
			float u=(float(i)+jitter)/steps, at=mix(start,stop,u);
			vec3 q=o+r*at;
			vec3 b=head+u*(turn+u*arc);
			float lift=q.y-ground_at(q);
			// Two level cuts through rolling dust, blended by height.
			vec2 roll=vec2(b.x,b.z+dust_front.x*.4)*.0043;
			float level=max(0.,lift)/38., fuzz=log2(max(1.,at*.012));
			float puff=mix(textureLod(cloud_cells,roll+floor(level)*vec2(.37,.61),fuzz).r,
				textureLod(cloud_cells,roll+(floor(level)+1.)*vec2(.37,.61),fuzz).r,fract(level));
			// It rolls up in clouds of its own, thick with thin air between them, and they reach
			// farther ahead than the rest. Around the machine they stay thin.
			vec4 cloud=rolling(vec3(b.x,q.y-dust_front.x*.13,b.z),1.5+clamp(log2(max(1e-6,at*.004)),0.,4.));
			float bulge=smoothstep(.42,.86,cloud.r);
			float near=smoothstep(-SKIRT*mix(.5,1.,bulge),30.,inland(b));
			float tall=3.+44.*near*near*(.35+1.1*bulge+.3*puff);
			float thick=grown*near*(1.-smoothstep(150.,800.,b.z))*clamp(2.4*puff-.2,.5,1.6)*mix(.45,mix(.8,1.55,smoothstep(5.,60.,at)),bulge)*(1.-smoothstep(.75,1.2,abs(b.x)/dust_path.w))
				*exp(-max(0.,lift)/tall)*(1.-smoothstep(70.,LOW_DUST,lift));
			float keep=exp(-thick*stride);
			vec3 dust=mix(vec3(.62,.40,.22),vec3(.52,.31,.165),near);
			vec3 light=sunlight*(.46-.24*near)*forward*shade+skylight*(.52-.14*near);
			light*=mix(.40,1.28,cloud.a)*(1.+1.6*dot(cloud.gb-.5,sun.xy));
			glow+=through*(1.-keep)*dust*light;
			far+=through*(1.-keep)*at;
			through*=keep;
		}
	}

	glow+=through*wall;
	far+=through*wall_far;
	through*=clear;
	float cover=1.-through;
	if(cover<=.002)discard;
	// Clear air between the eye and distant dust.
	float air=1.-exp(-far/cover*haze.a);
	ALBEDO=mix(glow,haze.rgb*cover,air);
	ALPHA=cover;
	// Water is missing in scene_depth. A wave that stands before the storm hides it.
	vec4 first=PROJECTION_MATRIX*vec4(unit(view.xyz,vec3(0.,0.,-1.))*max(1.,start),1.);
	DEPTH=start<1.?1.:first.z/first.w;
}
