shader_type spatial;
render_mode cull_disabled, diffuse_burley;
#include "res://shaders/surface.gdshaderinc"
uniform vec4 flow;
uniform bool shrubs = false;
instance uniform float limit=0.;
#include "res://shaders/crossfade.gdshaderinc"
varying flat float take;
varying vec3 straw;

void vertex(){
	vec2 p=MODEL_MATRIX[3].xz;
	float h=MODEL_MATRIX[3].y;
	vec2 key=INSTANCE_CUSTOM.xw;
	take=handover(distance(p,MAIN_CAM_INV_VIEW_MATRIX[3].xz),limit);
	float scale=take<1.?INSTANCE_CUSTOM.y:0.;
	float delta=offset(p);
	float pressure=pressure_at(p)*coverage(p);
	// A tire can fold the tuft or bury its crown under a fresh bank.
	scale*=1.-smoothstep(.014,.094,abs(delta)+pressure*.093);
	float reach=VERTEX.y*(shrubs ? .39 : 1.);
	if(shrubs && COLOR.b>.9 && grain(key+24.)<.68){scale=0.;}
	vec3 blade=VERTEX;
	float angle=TAU*grain(key+28.);
	vec2 turn=vec2(cos(angle),sin(angle));
	blade.xz=vec2(dot(blade.xz,turn),dot(blade.xz,vec2(-turn.y,turn.x)));
	float gust=sin(dot(p,downwind)*.46-flow.x*.73+COLOR.g*.62);
	blade.xz+=downwind*reach*reach*(.16+.041*flow.z+.157*gust);
	blade.xz+=across*reach*reach*.12*sin(2.17*gust+flow.y);
	blade.y*=.83+.32*key.x;
	VERTEX=blade*scale+vec3(0.,delta,0.);
	NORMAL=normalize(vec3(blade.x,.16+.29*max(0.,reach),blade.z));
	float dry=clamp(.68+.38*key.y+.36*COLOR.g-.77*INSTANCE_CUSTOM.z,0.,1.);
	straw=mix(vec3(.096,.095,.027),vec3(.54,.329,.108),dry)*COLOR.r;
	if(shrubs){
		vec3 leaf = COLOR.b < .3 ? vec3(.079,.125,.045) : vec3(.18,.196,.098);
		if(COLOR.b>.46 && COLOR.b<.68){leaf=vec3(.145,.082,.036);}
		leaf=mix(leaf,vec3(.39,.27,.094),dry*.58);
		if(COLOR.b>.9){leaf=mix(vec3(.67,.17,.016),vec3(.98,.73,.26),COLOR.g);}
		straw=leaf*COLOR.r;
	}
	straw*=open_shade(vec3(p.x,h,p.y));
}
void fragment(){
	if(screen_door(FRAGCOORD.xy)<take)discard;
	ALBEDO=straw;
	ROUGHNESS=.84;
	SPECULAR=.17;
	BACKLIGHT=straw*.67;
}
