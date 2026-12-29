shader_type spatial;
render_mode cull_disabled;
#include "res://shaders/clouds.gdshaderinc"
#include "res://shaders/ridge_light.gdshaderinc"
uniform sampler2D rock_colour : source_color,filter_linear_mipmap_anisotropic,repeat_disable;
uniform sampler2D rock_relief : hint_normal,filter_linear_mipmap_anisotropic,repeat_disable;
uniform sampler2D cavities : filter_linear_mipmap,repeat_disable;
uniform sampler2D shelf : filter_linear,repeat_disable;
varying vec3 world;
varying float overlap;

void vertex(){
	world=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	float bed=textureLod(shelf,coast_uv(world.xz),0.).r*255.99609375-96.;
	overlap=world.y-bed;
	rim_visibility=ridge_visibility(world,overlap);
}

void fragment(){
	vec3 stone=texture(rock_colour,UV).rgb;
	vec3 detail=texture(rock_relief,UV).rgb;
	vec3 arm=texture(cavities,UV).rgb;
	float moisture=1.-smoothstep(.15,1.83,world.y+.39*arm.r-.23*arm.g);
	float moss=smoothstep(1.34,5.,world.y)*smoothstep(.35,.91,(mat3(INV_VIEW_MATRIX)*NORMAL).y);
	float edge=1.-smoothstep(.0,1.68,overlap);
	vec3 tint=mix(vec3(.71,.75,.82),vec3(.50,.63,.33),moss);
	stone=stone*tint*mix(.62,1.08,arm.r);
	ALBEDO=stone*mix(vec3(1.),vec3(.34,.47,.45),moisture);
	ALBEDO*=1.-.14*edge;
	NORMAL_MAP=detail;
	NORMAL_MAP_DEPTH=.96;
	ROUGHNESS=mix(clamp(.24+.66*arm.g,.49,.91),.31,moisture);
	SPECULAR=mix(.18,.39,moisture);
	AO=clamp(arm.r*(1.-.21*edge),.13,1.);
}
