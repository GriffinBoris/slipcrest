shader_type spatial;
render_mode cull_disabled;
#include "res://shaders/clouds.gdshaderinc"
#define SUNLIT_GROUND vec3(.40,.37,.31)
#include "res://shaders/ridge_light.gdshaderinc"
#include "res://shaders/strata.gdshaderinc"
#include "res://shaders/outcrop.gdshaderinc"
#include "res://shaders/footing.gdshaderinc"
#include "res://shaders/tideline.gdshaderinc"
uniform sampler2D rock_colour : source_color,filter_linear_mipmap_anisotropic,repeat_disable;
uniform sampler2D rock_relief : hint_normal,filter_linear_mipmap_anisotropic,repeat_disable;
uniform sampler2D cavities : filter_linear_mipmap,repeat_disable;
uniform sampler2D shelf : filter_linear,repeat_disable;
uniform sampler2DArray estuary_map : repeat_enable,filter_linear_mipmap_anisotropic;
varying vec3 world;
varying float overlap;
varying vec2 bed_kind;

void vertex(){
	world=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	float bed=textureLod(shelf,coast_uv(world.xz),0.).r*255.99609375-96.;
	overlap=world.y-bed;
	bed_kind=coast_material(textureLod(ridge_atlas,coast_uv(world.xz),0.));
	rim_visibility=ridge_visibility(world,overlap);
}

void fragment(){
	// One scan covers a whole headland at about a texel every 5 cm. It gives the
	// large forms. Closer in, a tiled scan and joints carry on down to the grain.
	// Its own texels fade out before they are large enough to see.
	float near=1.-smoothstep(9.,42.,length(VERTEX));
	vec3 stone=mix(texture(rock_colour,UV).rgb,textureLod(rock_colour,UV,5.).rgb,.86*near);
	vec3 detail=mix(texture(rock_relief,UV).rgb,textureLod(rock_relief,UV,4.).rgb,.8*near);
	vec3 arm=mix(texture(cavities,UV).rgb,textureLod(cavities,UV,4.).rgb,.7*near);
	// Weathered faces are a mid grey brown. The scan was shot in wet shade.
	stone=mix(stone,dot(stone,vec3(.27,.61,.12))*vec3(1.07,.99,.88),.52);
	stone=stone*1.62/(1.+.9*stone);
	vec3 dx=dFdx(world),dy=dFdy(world);
	vec3 up=mat3(INV_VIEW_MATRIX)*(FRONT_FACING?NORMAL:-NORMAL);
	vec2 across=vec2(world.x*.83+world.z*.56,world.y);
	vec4 mass=texture(cloud_cells,across*.0137);
	float grit=texture(cloud_cells,vec2(world.x+.47*world.y,world.z-.86*world.y)*.17).r;
	float close=1.-smoothstep(38.,190.,length(VERTEX));
	vec3 slope=vec3(0.);
	float loss=0.;
	if(close>.0){
		Outcrop face=cliff_layer(world,up,dx,dy,mass.r,grit,estuary_map,estuary_map,vec3(10.,11.,3.1));
		stone*=mix(vec3(1.),face.tint,.78*close);
		slope+=face.slope*close*.92;
		loss+=face.occlusion*close*.8;
	}
	Joints joints=rock_joints(world,up,dx,dy);
	slope+=joints.slope*.72;
	stone*=(1.-.40*joints.crack)*(1.+.36*joints.tone);
	loss+=.4*joints.crack;

	vec3 tide=tideline(world,up,mass.r,grit)*smoothstep(70.,20.,bed_kind.y);
	float moisture=tide.x;
	float moss=smoothstep(1.34,5.,world.y)*smoothstep(.52,.92,up.y+.42*(grit-.5)+.25*(mass.r-.5)-.4*loss);
	float edge=1.-smoothstep(.0,1.68,overlap);
	// Mineral stain runs down from the caps. Turf creeps in from flat ledges.
	float stain=texture(cloud_cells,vec2(across.x*.094,world.y*.0091)).r;
	vec3 tint=mix(vec3(.98,1.,1.04),vec3(1.13,1.04,.90),smoothstep(.42,.7,mass.r));
	tint*=mix(1.,.62,smoothstep(.55,.70,stain)*(1.-smoothstep(.3,.7,up.y)));
	stone*=tint*mix(.62,1.08,arm.r);
	stone=mix(stone,vec3(.098,.128,.044)*(.55+1.05*grit)*(.6+.55*arm.r),moss*.88);
	stone=tide_stain(stone,tide,grit);
	// The foot disappears into whatever the cliff stands on: beach sand, the
	// earth of the woods, or broken stone of its own.
	float fine=texture(cloud_cells,vec2(world.x+.83*world.y,world.z-.91*world.y)*1.31).r;
	vec2 foot=footing(world.xz,overlap-.18,.55,fine);
	float damp=1.-smoothstep(.35,1.5,world.y+.8*(grit-.5));
	vec3 bed=mix(vec3(.330,.214,.126),vec3(.066,.050,.032),smoothstep(.10,.55,bed_kind.x));
	bed=mix(bed,vec3(.070,.056,.045),smoothstep(.03,.30,-bed_kind.x))*(.80+.40*fine)*mix(1.,.55,damp);
	float buried=max(foot.x,.34*foot.y*(.55+.75*fine));
	stone=mix(stone,bed,buried);
	ALBEDO=stone;
	ALBEDO*=1.-.14*edge*(1.-foot.x);
	vec3 scan=normalize(vec3(detail.xy*2.-1.,1.));
	scan.z=sqrt(max(.05,1.-dot(scan.xy,scan.xy)));
	NORMAL=normalize(TANGENT*scan.x-BINORMAL*scan.y+NORMAL*scan.z);
	NORMAL=normalize(NORMAL+mat3(VIEW_MATRIX)*slope*(1.-.5*moss)*(1.-.8*foot.x));
	NORMAL=normalize(mix(NORMAL,mat3(VIEW_MATRIX)*bank_normal(up,foot.x),foot.x));
	ROUGHNESS=mix(clamp(.24+.66*arm.g,.49,.91),.27+.30*tide.y,moisture);
	ROUGHNESS=mix(ROUGHNESS,mix(.93,.50,damp),buried);
	SPECULAR=mix(.18,.39,moisture);
	AO=clamp(mix(arm.r*(1.-.21*edge)*(1.-loss),1.,foot.x),.24,1.);
}
