shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled;
// Dust that hangs in the air: a boiling face with folds, lit from the side and lit
// through where it is thin.
#include "res://shaders/clouds.gdshaderinc"
#include "res://shaders/dust_volume.gdshaderinc"
uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;
// Height, slope and open light of the faces that tools/billow.py grows.
uniform sampler2D billow : repeat_enable, filter_linear_mipmap;
varying vec3 weather;
varying flat vec4 spin;

void vertex(){
	mat4 mv=face_eye(MODEL_MATRIX,VIEW_MATRIX);
	seed=INSTANCE_CUSTOM;
	diameter=vec2(mv[0].x,mv[1].y);
	// The light is the same over a whole cloud. Clouds near the eye must not fill the screen.
	weather=open_shade(MODEL_MATRIX[3].xyz);
	if(seed.w<=.004 || mv[3].z>-.85) VERTEX=vec3(0.);
	float a=seed.x*TAU+seed.z*(seed.y-.5)*1.7;
	spin=vec4(cos(a),sin(a),-sin(a),cos(a));
	MODELVIEW_MATRIX=mv;
}

void fragment(){
	vec2 p=UV*2.-1.;
	p.y=-p.y;
	mat2 turn=mat2(spin.xy,spin.zw);
	vec2 q=turn*p*(.165+.07*seed.y)+seed.xy*vec2(3.7,5.3);
	// The folds roll over as the cloud grows, the small ones faster.
	// Fine dust has no hard bubbles, so read them well blurred and let noise tear them.
	vec2 tear=vec2(texture(cloud_cells,q*1.7+.05*seed.z).r,texture(cloud_cells,q*1.7+.43-.05*seed.z).r)-.5;
	vec4 big=texture(billow,q*.8+.11*tear+vec2(.05,.09)*seed.z,2.4);
	vec4 small=texture(billow,q.yx*2.1+.16*tear-vec2(.17,.06)*seed.z,1.8);
	float height=big.r+.35*(small.r-.5)+.55*(tear.x+.6*tear.y);
	float r=dot(p,p);
	float body=max(0.,1.-r);
	// Torn far into the cloud, so that no card shows its own outline.
	float thick=body*1.7+(height-.60)*mix(1.5,2.1,seed.z)-.62;
	float rim=smoothstep(0.,1.25,thick)*smoothstep(0.,.75,body);
	float raw=textureLod(scene_depth,SCREEN_UV,0.).r;
	vec4 behind=INV_PROJECTION_MATRIX*vec4(SCREEN_UV*2.-1.,raw,1.);
	float radius=.5*diameter.y;
	float reach=clamp((VERTEX.z-behind.z/behind.w)/max(.03,.8*radius)+.12,0.,1.);
	// Keep the sight line open when a camera follows through its own dust.
	vec2 angle=VERTEX.xy/max(.05,-VERTEX.z);
	float centre=1.-smoothstep(.10,.27,length(angle*vec2(1.,.79)));
	float tau=3.8*seed.w*rim*reach;
	tau*=1.-.90*centre*(1.-smoothstep(5.6,8.4,-VERTEX.z));
	ALPHA=(1.-exp(-tau))*smoothstep(.85,2.97,-VERTEX.z);
	// The slope of the folds in the picture plane, turned back with the card.
	vec2 slope=((big.gb-.5)*1.5+(small.bg-.5)*.7)*turn;
	NORMAL=normalize(vec3(p*.30-slope*1.9,.7));
	float crease=mix(.25,1.,big.a*(.4+.6*small.a));
	ALBEDO=COLOR.rgb*mix(vec3(1.05,.98,.92),vec3(1.62,1.56,1.50),crease)*weather;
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
	DIFFUSE_LIGHT+=LIGHT_COLOR*((.10+.85*wrap*wrap+1.15*through)/PI)*mix(ATTENUATION,sqrt(ATTENUATION),.45);
}
