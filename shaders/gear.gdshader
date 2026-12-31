shader_type spatial;
#include "res://shaders/clouds.gdshaderinc"
#define SUNLIT_GROUND vec3(.150,.118,.086)
#include "res://shaders/ridge_light.gdshaderinc"
// Hardware that lives outdoors. Vertex colour is the finish, alpha bare metal.
uniform sampler2D grain:repeat_enable,filter_linear_mipmap_anisotropic;
varying vec3 world;
varying vec3 local;
varying vec3 side;

void vertex(){
	world=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	local=VERTEX;
	side=NORMAL;
	rim_visibility=ridge_visibility(world,local.y);
}

void fragment(){
	vec2 st=abs(side.y)>.7?local.xz:vec2(local.x*.81+local.z*.94,local.y);
	float broad=texture(grain,st*.47+.21).r;
	float fine=texture(grain,st*2.9).r;
	float run=texture(grain,st*vec2(1.7,.09)+.63).g;
	float metal=COLOR.a;
	vec3 finish=COLOR.rgb*(.70+.32*fine+.26*broad);
	// Rust starts where paint chips and where water sits.
	float worn=smoothstep(.60,.80,.52*broad+.38*fine+.24*run)*smoothstep(.05,.3,metal);
	vec3 rust=mix(vec3(.105,.036,.013),vec3(.27,.105,.036),fine);
	finish=mix(finish,rust,.85*worn);
	float dust=max((1.-smoothstep(-.02,.55+.6*broad,local.y))*.75,
		smoothstep(.55,.95,(mat3(INV_VIEW_MATRIX)*NORMAL).y)*.55)*(.35+.65*fine);
	finish=mix(finish,vec3(.47,.31,.18),dust);
	ALBEDO=bounded(finish*under_clouds(world));
	METALLIC=.82*metal*(1.-worn)*(1.-dust);
	ROUGHNESS=clamp(mix(.86,.43,metal)+.30*(fine-.5)+.35*worn+.3*dust,.2,1.);
	SPECULAR=.35;
}
