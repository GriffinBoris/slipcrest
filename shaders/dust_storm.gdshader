shader_type spatial;
render_mode unshaded, depth_test_disabled, depth_draw_never, cull_disabled, fog_disabled, shadows_disabled, blend_premul_alpha;
// The storm as each eye sees it, drawn over the finished scene. A ray first
// finds the boiling face of the wall, then gathers dust behind it.
#include "res://shaders/clouds.gdshaderinc"
uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;
uniform sampler2D billow : repeat_enable, filter_linear_mipmap;
uniform vec3 sunlight;
uniform vec3 skylight;
uniform vec4 haze;
const vec2 STORM_ACROSS=vec2(-.3153,.949);
const float THICK=.034;
// Metres in front of the line that the lowest puffs reach, the end of the
// tail, and a height above every crown.
const float LIP=-120., TAIL=1750., CROWN=600.;

void vertex(){
	POSITION=vec4(VERTEX.xy,1.,1.);
}

// How far the wall stands back at this height. It noses out near the ground
// and rounds over at the top.
float lean(float y, float top){
	return -120.*log(1.-clamp(y/top,0.,.995))-34.*exp(-pow((y-64.)/62.,2.));
}
// The height of the crowns along the wall.
float crown(float across){
	return STORM_TOP*(.60+.76*textureLod(cloud_cells,vec2(across*.00031,dust_front.x/STORM_SPEED*.0021),2.).r);
}
// The face at a point in the storm: across, up and back from the line. x is how
// far back it stands there, yz its slope and w the light in its creases.
vec4 face(vec3 q, float lod){
	float age=dust_front.x/STORM_SPEED;
	float top=crown(q.x);
	// Big puffs climb slowly and small ones faster. Drawing the small ones along
	// all three axes keeps the flanks of the big ones from smearing.
	vec4 broad=textureLod(billow,(q.xy+vec2(0.,.45*q.z-age*4.1))/780.,lod+1.);
	vec4 fine=textureLod(billow,vec2(q.y+.8*q.z-age*7.7,q.x+.6*q.z)/257.,lod+.5);
	float rise=(broad.r-.5)*96.+(fine.r-.5)*30.;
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

void fragment(){
	// A pixel on an outline holds some of the bright sky behind it. Take the
	// farthest neighbour so the dust covers that too.
	vec2 texel=1./VIEWPORT_SIZE;
	float z=textureLod(scene_depth,SCREEN_UV,0.).r;
	z=min(z,min(textureLod(scene_depth,SCREEN_UV+vec2(texel.x,0.),0.).r,textureLod(scene_depth,SCREEN_UV-vec2(texel.x,0.),0.).r));
	z=min(z,min(textureLod(scene_depth,SCREEN_UV+vec2(0.,texel.y),0.).r,textureLod(scene_depth,SCREEN_UV-vec2(0.,texel.y),0.).r));
	vec4 view=INV_PROJECTION_MATRIX*vec4(SCREEN_UV*2.-1.,z,1.);
	view.xyz/=view.w;
	vec3 ray=mat3(INV_VIEW_MATRIX)*normalize(view.xyz);
	vec3 eye=CAMERA_POSITION_WORLD;
	// Turn everything to the storm's own axes: across, up and back.
	vec3 o=vec3(dot(eye.xz,STORM_ACROSS),eye.y,dust_front.x-dot(eye.xz,STORM_PATH));
	vec3 r=vec3(dot(ray.xz,STORM_ACROSS),ray.y,-dot(ray.xz,STORM_PATH));
	vec3 sun=vec3(dot(key_ray.xz,STORM_ACROSS),key_ray.y,-dot(key_ray.xz,STORM_PATH));

	// Keep to the slab the storm can fill.
	float t=0., end=z<=0.?9000.:length(view.xyz);
	if(o.z<LIP){
		if(r.z<=0.)discard;
		t=(LIP-o.z)/r.z;
	}else if(r.z<0.)end=min(end,(LIP-o.z)/r.z);
	if(o.z>TAIL){
		if(r.z>=0.)discard;
		t=(TAIL-o.z)/r.z;
	}else if(r.z>0.)end=min(end,(TAIL-o.z)/r.z);
	if(r.y>0.)end=min(end,(CROWN-o.y)/r.y);
	if(t>=end)discard;

	// Close in on the face, then step back to the crossing.
	float lod=0.;
	vec4 front;
	float inside=0., last=0., stride=0.;
	bool found=false;
	for(int i=0;i<30;i++){
		lod=clamp(log2(max(1.,t*.0014)),0.,5.);
		front=face(o+r*t,lod);
		last=inside;
		inside=o.z+r.z*t-front.x;
		if(inside>=0.){ found=true; break; }
		// Over a low crown the face lies far back. Do not leap past the next one.
		stride=clamp(-inside*.8,2.+t*.006,40.+t*.02);
		t+=stride;
		if(t>=end)break;
	}
	if(!found)discard;
	bool skin=stride>0.;
	if(skin){
		t-=stride*inside/max(.001,inside-last);
		front=face(o+r*t,lod);
	}
	float reach=t;

	// Dust throws most light forward, so thin crowns flare against the sun.
	float mu=.5+.5*dot(r,sun);
	float forward=.82+1.4*pow(mu,9.);
	vec3 normal=normalize(vec3(-front.y,.45-front.z,-1.));
	float wrap=skin?max(0.,(dot(normal,sun)+.5)/1.5):0.;
	float crease=skin?front.w:1.;
	float through=1., gone=0.;
	vec3 glow=vec3(0.);
	for(int i=0;i<16;i++){
		stride=min(min(3.+.42*gone,90.),end-t);
		vec3 q=o+r*(t+.5*stride);
		// Every puff is long past by here, except near the crown.
		float deep=q.z>420. && q.y<120.?200.:q.z-face(q,lod+1.+stride*.03).x;
		float thick=THICK*storm_presence(dust_front.x-q.z)*smoothstep(-6.-.5*stride,46.+.5*stride,deep)*(1.-smoothstep(990.,TAIL,q.z));
		float gust=mix(1.,curtain(q,t),(skin?.3:1.)*(1.-smoothstep(120.,420.,t)));
		thick*=gust;
		// Only clear air stands above the crowns.
		if(q.y>200.)thick*=1.-smoothstep(.93,1.22,q.y/crown(q.x));
		float high=clamp(q.y/STORM_TOP,0.,1.);
		float shallow=skin?exp(-gone*.0065):0.;
		vec3 dust=mix(vec3(.45,.25,.125),vec3(.70,.47,.27),high);
		// Light works its way down through the whole depth of the storm.
		// The sun reaches straight into the thin tail.
		float seep=mix(.17,.70,high*high)*forward+.5*max(0.,sun.z)*smoothstep(700.,1600.,q.z);
		vec3 beam=sunlight*mix(seep,.03+wrap*wrap*crease*(.22+.78*high)*.62+.16*(forward-.82)*high,shallow);
		vec3 fill=skylight*mix(.34+.30*high,crease*(.24+.5*high),shallow);
		float keep=exp(-thick*stride);
		glow+=through*(1.-keep)*dust*(beam+fill)*mix(1.16,.74,smoothstep(.3,1.9,gust));
		through*=keep;
		t+=stride;
		gone+=stride;
		if(t>=end || through<.01)break;
	}
	float cover=1.-through;
	if(cover<=.002)discard;
	// Clear air between the eye and a distant wall.
	float air=1.-exp(-reach*haze.a);
	ALBEDO=mix(glow,haze.rgb*cover,air);
	ALPHA=cover;
}
