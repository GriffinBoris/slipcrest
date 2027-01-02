shader_type spatial;
render_mode unshaded, depth_draw_never, cull_disabled, fog_disabled, shadows_disabled, blend_premul_alpha;
// The showers as each eye sees them, drawn over the finished scene: the cloud from the side, its
// dark underside, the rain that hangs from it and its shadow on the land. The cloud is a plate that tools/cumulus.gd baked.
// It stands upright in the middle of the cloud and faces the eye, and the underside hides its foot.
#include "res://shaders/clouds.gdshaderinc"
#include "res://shaders/showers.gdshaderinc"
#include "res://shaders/rain.gdshaderinc"
#include "res://shaders/unit.gdshaderinc"
uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;
uniform sampler2D thunderhead : repeat_disable, filter_linear_mipmap;
uniform vec3 sunlight;
uniform vec3 skylight;
uniform vec4 haze;
// Where lightning struck, and how brightly that still lights the cloud from within.
uniform vec3 bolt;
// As in tools/thunderhead.txt: the height of the underside, what the plate shows and half its width.
const float BASE=760.,LOW=550.,HIGH=4300.,HALF=2500.,WIDE=1800.;
const float FAR=9000.;

void vertex(){
	POSITION=vec4(VERTEX.xy,1.,1.);
}

float field(vec2 p,float metres,float lod){return textureLod(cloud_cells,p/metres,lod).r-.5;}

// Clear air before something so far away.
vec4 aired(vec4 colour,float away){
	return vec4(mix(colour.rgb,haze.rgb*colour.a,1.-exp(-away*haze.a)),colour.a);
}
void lay(vec4 colour,inout vec3 glow,inout float clear){
	glow+=clear*colour.rgb;
	clear*=1.-colour.a;
}

vec3 flash(float metres,float wide){return vec3(.80,.88,1.1)*bolt.z*exp(-metres*metres/(wide*wide));}

// Pixel is the width of one on the screen, a metre before the eye.
void gather(mat4 s,float began,vec3 eye,vec3 ray,float end,float pixel,inout vec3 glow,inout float clear,inout float start){
	// Turn to the outline of the cloud, where it is a circle of one. A cloud over the whole island
	// has no way and no sides, and every ray stays within it.
	vec2 way=s[0].xy,side=vec2(way.y,-way.x);
	vec3 over=shower_cloud(s,began,eye.xz),next=shower_cloud(s,began,eye.xz+ray.xz*1000.);
	vec2 o=over.xy,d=(next.xy-o)/1000.;
	float at=(began-.5*s[0].w)/s[0].z,there=1.-smoothstep(3600.,5600.,abs(at));
	if(there<=0.)return;
	float heavy=clamp(s[1].z/90.,.3,1.),turn=dot(d,d),enter=0.,leave=FAR;
	bool within=dot(o,o)<1.,roams=dot(way,way)>.5;
	if(roams && turn>1e-14){
		float b=dot(o,d),root=b*b-turn*(dot(o,o)-1.);
		within=root>0.;
		enter=(-b-sqrt(max(0.,root)))/turn;
		leave=(-b+sqrt(max(0.,root)))/turn;
	}
	vec2 span=vec2((.5*s[0].w+30.)/s[0].z,.95/max(1e-6,s[1].y)),halfway=way*at+side*s[1].x,drift=roams?halfway:air_mass.xy;
	float roof=ray.y>.002?(BASE-eye.y)/ray.y:1e6;

	// The rain below it, in steps that are short before the eye.
	float from=max(0.,enter),to=min(leave,min(roof,FAR));
	if(within && to>from && from<end){
		const int STEPS=10;
		float last=from,grows=from>0.?1.:2.4,before=0.;
		vec2 lean=(roams?way:TRADE_WIND)*.35;
		for(int i=0;i<=STEPS;i++){
			float far=from+(to-from)*pow(max(0.,float(i)/float(STEPS)),grows);
			vec3 p=eye+ray*far;
			// Gusts and sheets of rain. They hang down from the cloud as the drops fall, a little aslant.
			vec2 q=p.xz-drift-lean*p.y;
			float lod=clamp(log2(max(1.,far*.004)),0.,4.);
			float sheets=clamp(1.+2.1*field(q,2100.,lod)+1.5*field(q,610.,lod+1.),.25,2.2);
			// Where the next dust storm will pass it dries up on its way down.
			vec4 here=rain_sky(p.xz);
			float thick=.0034*pow(max(0.,mix(here.r,here.b,smoothstep(90.,560.,p.y))/140.),.7)*sheets;
			if(far>last){
				// What lies in the rain ends it between two steps.
				float part=min(1.,(end-last)/(far-last));
				float keep=exp(-(before+.5*part*(thick-before))*part*(far-last));
				vec3 light=skylight*mix(.50,.11,here.a)+sunlight*.01+.22*flash(distance(p.xz,bolt.xy),1500.);
				glow+=clear*(1.-keep)*mix(light,haze.rgb,1.-exp(-far*haze.a));
				clear*=keep;
				if(part<1.)break;
			}
			last=far;
			before=thick;
		}
		start=min(start,from);
	}

	// Its underside.
	if(roof<end && roof<4.*FAR && clear>.01){
		vec2 p=eye.xz+ray.xz*roof,q=p-drift;
		float lod=log2(max(1.,roof*pixel/max(.05,ray.y)));
		float folds=.60*field(q,5200.,lod-3.)+.28*field(q,1700.,lod-1.)+.16*field(q,560.,lod);
		// Its rim is as torn as the rest of it.
		vec2 torn=vec2(field(q,3300.,lod-2.),field(q+1100.,3300.,lod-2.));
		float dark=shower_cloud(s,began,p+900.*torn).z/heavy;
		float cover=there*smoothstep(0.,.9,2.2*dark+2.2*folds*smoothstep(0.,.5,dark)-.06);
		float through=exp(-heavy*(1.7*dark+4.6*(folds+.06)));
		start=min(start,roof);
		vec3 within=flash(distance(p,bolt.xy),900.)*clamp(.35+1.6*folds+.5*through,.1,1.);
		lay(cover*aired(vec4(skylight*(.05+.56*through)+sunlight*.09*through*through+within,1.),roof),glow,clear);
	}
	// The cloud from the side. Somebody below it has nothing to see of that.
	vec2 ahead=halfway-eye.xz;
	float away=length(ahead),near=away*away/max(1e-3,dot(ray.xz,ahead));
	if(roams && clear>.01 && dot(ray.xz,ahead)>0. && near<end){
		ahead/=max(1.,away);
		vec3 p=eye+ray*near;
		vec2 right=vec2(-ahead.y,ahead.x),sun=unit(key_ray.xz,vec2(0.,1.));
		float wide=length(vec2(dot(right,way),dot(right,side))*span),tall=.5*(span.x+span.y)/1900.;
		float u=.5+.5*WIDE/HALF*dot(p.xz-halfway,right)/wide,v=(BASE+(p.y-BASE)/tall-LOW)/(HIGH-LOW);
		if(abs(u-.5)<.5 && abs(v-.5)<.495){
			float lod=log2(max(1.,near*pixel*1024./(2.*HALF*tall)));
			vec4 plate=textureLod(thunderhead,vec2(u,.5-.5*v),lod),other=textureLod(thunderhead,vec2(u,1.-.5*v),lod);
			vec2 facing=vec2(dot(sun,ahead),dot(sun,right)),front=max(facing,0.),back=max(-facing,0.);
			float lit=back.x*back.x*plate.r+front.y*front.y*plate.g+2.*front.x*front.x*plate.b+back.y*back.y*other.r;
			vec3 within=plate.a*flash(length(vec2(dot(p.xz-bolt.xy,right),p.y-1700.)),800.)*(.25+.75*other.g/max(.05,plate.a));
			start=min(start,near);
			// Its foot is lost in the rain.
			lay(there*smoothstep(.4,.9,away/wide)*smoothstep(.01,.12,v)*aired(vec4((sunlight*lit+skylight*other.g)*mix(.45,1.,smoothstep(.05,.55,v))+within,plate.a),near),glow,clear);
		}
	}
}

void fragment(){
	// As in dust_storm.gdshader: the farthest neighbour, or the bright sky shows along every outline.
	vec2 texel=1./VIEWPORT_SIZE;
	float z=textureLod(scene_depth,SCREEN_UV,0.).r;
	z=min(z,min(textureLod(scene_depth,SCREEN_UV+vec2(texel.x,0.),0.).r,textureLod(scene_depth,SCREEN_UV-vec2(texel.x,0.),0.).r));
	z=min(z,min(textureLod(scene_depth,SCREEN_UV+vec2(0.,texel.y),0.).r,textureLod(scene_depth,SCREEN_UV-vec2(0.,texel.y),0.).r));
	vec4 view=INV_PROJECTION_MATRIX*vec4(SCREEN_UV*2.-1.,z,1.);
	view.xyz/=view.w;
	vec3 towards=unit(view.xyz,vec3(0.,0.,-1.)),ray=mat3(INV_VIEW_MATRIX)*towards,eye=CAMERA_POSITION_WORLD;
	float end=z<=0.?1e6:length(view.xyz);
	// Water is missing in scene_depth. The sea ends the view at its level.
	if(ray.y<0. && eye.y>0.)end=min(end,-eye.y/ray.y);
	vec3 glow=vec3(0.);
	float clear=1.,start=1e6,pixel=2./abs(PROJECTION_MATRIX[1][1]*VIEWPORT_SIZE.y);
	gather(shower_a,shower_ages.x,eye,ray,end,pixel,glow,clear,start);
	if(shower_ages.w>1.5)gather(shower_b,shower_ages.y,eye,ray,end,pixel,glow,clear,start);
	if(shower_ages.w>2.5)gather(shower_c,shower_ages.z,eye,ray,end,pixel,glow,clear,start);
	// The land under it lies in its shade. What is left there is the light of the sky. Done here, that
	// costs nothing while no cloud is out.
	float shade=end<1e5?.55*rain_sky(eye.xz+ray.xz*end).g*exp(-end*haze.a):0.;
	if(shade>.004){
		clear*=1.-shade;
		start=min(start,.97*end);
	}
	if(clear>.998)discard;
	ALBEDO=glow;
	ALPHA=1.-clear;
	// A wave that stands before the rain hides it.
	vec4 first=PROJECTION_MATRIX*vec4(towards*max(1.,start),1.);
	DEPTH=start<1.?1.:first.z/first.w;
}
