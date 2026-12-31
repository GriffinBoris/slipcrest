shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, skip_vertex_transform, shadows_disabled;
// The clouds of dust that a gale rolls over the ground, so its air is thick here and thin
// there. Each is a soft card that faces the eye. Its folds belong to the air and not to the
// card, so clouds side by side join into one body. UV2.x is the turn of a cloud in the
// mesh. See gale.gdshaderinc and StormGrains.cs.
#include "res://shaders/gale.gdshaderinc"
// The machine that the eye follows.
uniform vec3 body;
uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;
// Height, slope and open light of the faces that tools/billow.py grows.
uniform sampler2D billow : repeat_enable, filter_linear_mipmap;
// The folds repeat with the room, so whole waves of them have to fit in it.
const float ROOM=128.,QUICK=.85;
varying flat float strength;
varying flat vec3 pigment;
varying flat float radius;
varying vec3 place; // In the air that moves: along the wind, up and across

void vertex(){
	int n=int(UV2.x);
	vec4 r=lot(n+30011),s=lot(n+40009);
	vec2 drift,at=blown(r.xy,CAMERA_POSITION_WORLD.xz,ROOM,QUICK,drift);
	float away=distance(at,CAMERA_POSITION_WORLD.xz);
	vec2 corner=VERTEX.xy;
	VERTEX=vec3(0.);
	if(away<.48*ROOM){
		vec2 way=drift/max(length(drift),1e-3),gale=TRADE_WIND*breeze.y+dust_path.xy*storm_wind(at).y;
		// Most of them roll over the ground. The high ones are wide and thin.
		float up=s.y*s.y,metres=mix(4.5,10.,s.x)*(1.+.6*up);
		vec3 p=vec3(at.x,carried(at,way).x+metres*.30+11.*up,at.y),seen=(VIEW_MATRIX*vec4(p,1.)).xyz;
		strength=smoothstep(8.5,16.,length(gale))*mix(.35,1.,gust_at(at,way))*mix(1.,.55,up)*mix(.6,1.,s.z)*(1.-smoothstep(.30*ROOM,.47*ROOM,away));
		if(strength>.01 && seen.z<metres){
			vec2 size=metres*vec2(1.5,.80);
			radius=size.y;
			seen.xy+=corner*size;
			VERTEX=seen;
			vec2 gone=come(ROOM,QUICK,drift);
			vec3 world=(INV_VIEW_MATRIX*vec4(seen,1.)).xyz;
			place=vec3(dot(world.xz,TRADE_WIND)-gone.x,world.y,dot(world.xz,ACROSS)-gone.y);
			pigment=mix(vec3(.74,.53,.32),linear_light(textureLod(island_tint,coarse_uv(at),1.).rgb),.25)*open_shade(p);
		}
	}
	NORMAL=vec3(0.,0.,1.);
}

vec4 folds(vec2 along,vec2 beside,float metres,float blur,vec2 roll,vec2 right,float facing){
	vec4 a=texture(billow,along/metres+roll,blur),b=texture(billow,beside/metres+roll+.37,blur);
	return vec4(mix(a.r,b.r,facing),mix((a.gb-.5)*vec2(right.x,1.),(b.gb-.5)*vec2(right.y,1.),facing),mix(a.a,b.a,facing));
}

void fragment(){
	vec2 p=UV*2.-1.;
	p.y=-p.y;
	float whole=max(0.,1.-dot(p,p));
	if(whole<=0.) discard;
	vec3 side=INV_VIEW_MATRIX[0].xyz;
	vec2 right=vec2(dot(side.xz,TRADE_WIND),dot(side.xz,ACROSS));
	float facing=smoothstep(.3,.7,right.y*right.y),turn=breeze.x/TAU;
	// They roll over as they go, the small folds faster. Whole rounds of the clock again.
	vec4 big=folds(place.xy,place.zy,ROOM/5.,3.6,vec2(0.,-turn*22.),right,facing),small=folds(place.xy,place.zy,ROOM/11.,3.8,vec2(0.,-turn*110.),right,facing);
	float wisp=texture(cloud_cells,(place.xz*vec2(.45,1.)+place.yy*vec2(.5,.9))*(3./ROOM)).r-.5,height=big.r+.40*(small.r-.66)+.9*wisp,rim=whole*whole*smoothstep(.42,1.12,height+.35*whole);
	float raw=textureLod(scene_depth,SCREEN_UV,0.).r;
	vec4 behind=INV_PROJECTION_MATRIX*vec4(SCREEN_UV*2.-1.,raw,1.);
	// It sinks softly into the ground, and gives way before the eye and before its machine.
	float reach=clamp((VERTEX.z-behind.z/behind.w)/(.7*radius)+.05,0.,1.)*smoothstep(.6,.6+1.2*radius,-VERTEX.z);
	vec3 rider=(VIEW_MATRIX*vec4(body,1.)).xyz;
	reach*=1.-.75*smoothstep(3.,1.,length(VERTEX.xy*(rider.z/VERTEX.z)-rider.xy))*smoothstep(-1.,1.,VERTEX.z-rider.z);
	float tau=2.6*strength*rim*reach;
	if(tau<.004) discard;
	ALPHA=1.-exp(-tau);
	NORMAL=normalize(vec3(p*.75-(big.yz*2.+small.yz*.7),.7));
	// Little light gets down to its foot.
	float crease=mix(.70,1.,big.a)*smoothstep(-1.5,.7,p.y+1.6*(height-.65));
	ALBEDO=pigment*mix(.45,1.15,crease);
	AO=crease;
	ROUGHNESS=1.;
	SPECULAR=0.;
	BACKLIGHT=vec3(crease*exp(-2.*tau));
}

void light(){
	// The dust around it dims a lamp before it gets far.
	if(LIGHT_IS_DIRECTIONAL){
		float wrap=max(0.,(dot(NORMAL,LIGHT)+.5)/1.5),through=pow(max(0.,dot(-VIEW,LIGHT)),4.)*BACKLIGHT.r;
		DIFFUSE_LIGHT+=LIGHT_COLOR*((.12+.9*wrap*wrap+.9*through)/PI);
	}
}
