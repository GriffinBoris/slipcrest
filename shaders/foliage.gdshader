shader_type spatial;
render_mode cull_disabled, diffuse_lambert_wrap;
uniform sampler2D sprays : filter_linear_mipmap_anisotropic, repeat_disable;
global uniform vec4 air_mass;
#define THIN_LEAVES
#include "res://shaders/ridge_light.gdshaderinc"


void vertex(){
	vec3 at=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	rim_visibility=ridge_visibility(at,at.y-MODEL_MATRIX[3].y);
	float gust=sin(dot(at.xz,vec2(.39,.61))+TIME*1.29);
	float flutter=sin(dot(at,vec3(.97,1.16,.45))+TIME*2.76);
	float sway=COLOR.a;
	vec2 offset=vec2(.79,.61)*(.064*gust+.023*flutter)*sway*(.5+length(air_mass.zw));
	VERTEX+=transpose(mat3(MODEL_MATRIX))*vec3(offset.x,.012*flutter*sway,offset.y);
}

void fragment(){
	vec4 leaf=texture(sprays,UV);
	// Softer coverage threshold in the mip tail keeps distant crowns open.
	float span=length(fwidth(UV))*1024.;
	ALPHA=leaf.a;
	ALPHA_SCISSOR_THRESHOLD=mix(.54,.34,smoothstep(1.,12.,span));
	vec3 blade=COLOR.rgb*(.31+leaf.r*1.04+leaf.g);
	ALBEDO=mix(blade,vec3(.164,.093,.039)*leaf.r,leaf.b);
	ROUGHNESS=.79;
	SPECULAR=.18;
}
