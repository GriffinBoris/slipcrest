shader_type spatial;
render_mode cull_disabled, diffuse_burley;
#include "res://shaders/surface.gdshaderinc"
#include "res://shaders/breeze.gdshaderinc"
uniform bool shrubs = false;
instance uniform float limit=0.;
#include "res://shaders/crossfade.gdshaderinc"
#include "res://shaders/unit.gdshaderinc"
varying flat float take;
varying vec3 straw;
varying flat float rained;

void vertex(){
	vec2 p=MODEL_MATRIX[3].xz;
	float h=MODEL_MATRIX[3].y;
	vec2 key=INSTANCE_CUSTOM.xw;
	take=handover(distance(p,MAIN_CAM_INV_VIEW_MATRIX[3].xz),limit);
	float scale=INSTANCE_CUSTOM.y;
	float delta=min(0.,offset(p));
	// A tire lays the tuft down in its rut and wears it away. A fresh bank rises around it.
	float ridden=ridden_down(p,.3*scale),pressed=min(1.,ridden);
	float reach=VERTEX.y*(shrubs ? .39 : 1.);
	if(shrubs && COLOR.b>.9 && grain(key+24.)<.68){scale=0.;}
	vec3 blade=VERTEX;
	float angle=TAU*grain(key+28.);
	vec2 turn=vec2(cos(angle),sin(angle));
	blade.xz=vec2(dot(blade.xz,turn),dot(blade.xz,vec2(-turn.y,turn.x)));
	blade.y*=.83+.32*key.x;
	NORMAL=unit(vec3(blade.x,.16+.29*max(0.,reach),blade.z),vec3(0.,1.,0.));
	blade*=scale*flattened(ridden).xyx;
	blade+=plant_sway(shrubs?9:8,MODEL_MATRIX[3].xyz,blade)*(1.-.8*pressed);
	VERTEX=take<1.?blade+vec3(0.,delta,0.):vec3(0.);
	float dry=clamp(.68+.38*key.y+.36*COLOR.g-.77*INSTANCE_CUSTOM.z,0.,1.);
	straw=mix(vec3(.096,.095,.027),vec3(.54,.329,.108),dry)*COLOR.r;
	if(shrubs){
		vec3 leaf=mix(vec3(.079,.125,.045),vec3(.39,.27,.094),dry*.58);
		if(COLOR.b>.9)leaf=mix(vec3(.30,.27,.11),vec3(.74,.68,.50),COLOR.g);
		straw=leaf*COLOR.r;
	}
	straw*=open_shade(vec3(p.x,h,p.y));
	rained=drenched(p,200.);
}
void fragment(){
	if(screen_door(FRAGCOORD.xy)<take)discard;
	ALBEDO=bounded(straw);
	ROUGHNESS=.84;
	SPECULAR=.17;
	DRENCH(rained,.66,.15)
	BACKLIGHT=ALBEDO*.67;
}
