shader_type spatial;
#include "res://shaders/clouds.gdshaderinc"
render_mode cull_back;

// Dust passes through each chase camera at a different time in split screen.
// Shrink the nearest coarse grains before they can fill the lens.
void vertex() {
	float depth = -MODELVIEW_MATRIX[3].z;
	// Keep motion streaks short on the fastest ballistic fragments.
	float stretch=length(MODELVIEW_MATRIX[2].xyz)/max(.0001,length(MODELVIEW_MATRIX[0].xyz));
	float theta=TAU*COLOR.a;
	mat2 spin=mat2(vec2(cos(theta),sin(theta)),vec2(-sin(theta),cos(theta)));
	VERTEX.xy=spin*VERTEX.xy;
	NORMAL.xy=spin*NORMAL.xy;
	VERTEX.z*=min(1.,1.67/max(1.,stretch));
	VERTEX *= .80*smoothstep(.30, 2.25, depth);
}

void fragment() {
	ALBEDO = mix(COLOR.rgb, vec3(.57,.32,.142),.36);
	ALBEDO *= open_shade((INV_VIEW_MATRIX*vec4(VERTEX,1.)).xyz);
	ROUGHNESS = .84;
	SPECULAR = .14;
}

// Light through fine suspended grains softens the backlit face.
void light() {
	float mu=max(dot(NORMAL,LIGHT),0.);
	float rim=pow(clamp(dot(-VIEW,LIGHT),0.,1.),4.);
	DIFFUSE_LIGHT+=LIGHT_COLOR*(ATTENUATION/PI)*(.19+.66*mu+.24*rim);
}
