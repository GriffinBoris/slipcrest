shader_type spatial;
uniform sampler2D grain : repeat_enable,filter_linear_mipmap_anisotropic;
#include "res://shaders/ridge_light.gdshaderinc"

void vertex(){
	vec3 at=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	rim_visibility=ridge_visibility(at,at.y-MODEL_MATRIX[3].y);
}
void fragment(){
	float fibre=texture(grain,UV*vec2(1.9,.23)).g-.37;
	float scale=texture(grain,UV.yx*vec2(.73,.41)).g-.37;
	float stria=sin(UV.x*69.12+sin(UV.y*6.)*.8+scale*2.);
	float split=smoothstep(.61,.94,stria)*(1.-smoothstep(.02,.17,fwidth(UV.x)));
	ALBEDO=COLOR.rgb*clamp(1.+.91*fibre+.7*scale-.35*split,.33,1.56);
	ROUGHNESS=.91;
	SPECULAR=.22;
}
