shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled;
// Dust that hangs in the air: a boiling face with folds, lit from the side and lit
// through where it is thin.
#include "res://shaders/clouds.gdshaderinc"
#include "res://shaders/dust_volume.gdshaderinc"
#include "res://shaders/unit.gdshaderinc"
uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;
// Height, slope and open light of the faces that tools/billow.py grows.
uniform sampler2D billow : repeat_enable, filter_linear_mipmap;
// How far the wind has carried the folds.
uniform vec3 drift;
// A ball around the machine that raised it.
uniform vec4 body_ball;
varying vec3 weather;
varying vec3 place;
varying flat vec3 right;

void vertex(){
	mat4 mv=face_eye(MODEL_MATRIX,VIEW_MATRIX);
	seed=INSTANCE_CUSTOM;
	diameter=vec2(mv[0].x,mv[1].y);
	// The light is the same over a whole cloud. Clouds near the eye must not fill the screen.
	weather=open_shade(MODEL_MATRIX[3].xyz);
	if(seed.w<=.004 || mv[3].z>-.85) VERTEX=vec3(0.);
	right=INV_VIEW_MATRIX[0].xyz;
	place=(INV_VIEW_MATRIX*mv*vec4(VERTEX,1.)).xyz-drift;
	MODELVIEW_MATRIX=mv;
}

// The folds belong to the air and not to the card, so clouds side by side share them and
// join into one body. Two upright planes, the one that faces the eye counts.
vec4 folds(vec3 p,float metres,float blur,vec2 roll,float facing){
	vec4 a=texture(billow,p.xy/metres+roll,blur),b=texture(billow,p.zy/metres+roll+.37,blur);
	return vec4(mix(a.r,b.r,facing),mix((a.gb-.5)*vec2(right.x,1.),(b.gb-.5)*vec2(right.z,1.),facing)+.5,mix(a.a,b.a,facing));
}

void fragment(){
	vec2 p=UV*2.-1.;
	p.y=-p.y;
	float facing=smoothstep(.3,.7,right.z*right.z),age=seed.z;
	// The folds roll over as the cloud rises, the small ones faster.
	float tear=texture(cloud_cells,(place.xz*.6+place.yy*vec2(.9,.4))*.09).r-.5;
	vec4 big=folds(place,8.5,2.2,vec2(.10,-.05)*age+.10*tear,facing);
	vec4 small=folds(place,2.9,1.8,vec2(-.07,-.16)*age+.16*tear,facing);
	float height=big.r+.42*(small.r-.5)+.5*tear;
	float r=dot(p,p),body=max(0.,1.-r);
	// Soft all the way, so the clouds add up and only the folds draw an edge.
	float rim=body*body*smoothstep(mix(.12,.34,age),mix(.70,.86,age),height+.22*body);
	float raw=textureLod(scene_depth,SCREEN_UV,0.).r;
	vec4 behind=INV_PROJECTION_MATRIX*vec4(SCREEN_UV*2.-1.,raw,1.);
	float radius=.5*diameter.y;
	float reach=clamp((VERTEX.z-behind.z/behind.w)/max(.03,.8*radius)+.12,0.,1.);
	// Keep the sight line open when a camera follows through its own dust.
	vec2 angle=VERTEX.xy/max(.05,-VERTEX.z);
	float centre=1.-smoothstep(.10,.27,length(angle*vec2(1.,.79)));
	float tau=3.4*seed.w*rim*reach;
	tau*=1.-.90*centre*(1.-smoothstep(5.6,8.4,-VERTEX.z));
	// Dust hangs behind the wheels. What drifts between the eye and the machine gives way.
	vec3 rider=(VIEW_MATRIX*vec4(body_ball.xyz,1.)).xyz;
	float off=length(VERTEX.xy*(rider.z/VERTEX.z)-rider.xy)/max(.1,body_ball.w);
	tau*=1.-.86*smoothstep(1.35,.55,off)*smoothstep(-.2,.7,VERTEX.z-rider.z)*(1.-smoothstep(12.,18.,-rider.z));
	ALPHA=(1.-exp(-tau))*smoothstep(.85,2.97,-VERTEX.z);
	vec2 slope=(big.gb-.5)*1.7+(small.gb-.5)*.9;
	NORMAL=unit(vec3(p*.14-slope*1.5,.7),vec3(0.,0.,1.));
	// Shade falls on a round body with folds. On a flat card the shadow of a machine, or of the
	// next cloud, would end in a straight edge.
	LIGHT_VERTEX=VERTEX+vec3(0.,0.,radius*(1.1*body+2.6*(height-.5)));
	float crease=mix(.40,1.,big.a*(.5+.5*small.a));
	ALBEDO=COLOR.rgb*mix(vec3(.98,.94,.80),vec3(1.50,1.46,1.27),crease)*weather;
	AO=crease;
	ROUGHNESS=1.;
	SPECULAR=0.;
	// A thin rim shines, but not every rim inside a thick cloud.
	BACKLIGHT=vec3(crease*exp(-1.5*mix(tau,2.2*seed.w,.65)));
}

void light(){
	// Light wraps around a cloud and shines through its thin rim.
	float facing=dot(NORMAL,LIGHT);
	float wrap=max(0.,(facing+.45)/1.45);
	float through=pow(max(0.,dot(-VIEW,LIGHT)),4.)*BACKLIGHT.r;
	DIFFUSE_LIGHT+=LIGHT_COLOR*((.10+.85*wrap*wrap+1.15*through)/PI)*mix(ATTENUATION,sqrt(max(0.,ATTENUATION)),.45);
}
