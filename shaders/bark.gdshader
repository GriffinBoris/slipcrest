shader_type spatial;
// Scanned bark wraps the trunk in whole repeats, so it closes without a seam.
// Alpha marks the cut leaf bases of a palm, which are fibre instead of bark.
uniform sampler2DArray estuary_map : repeat_enable,filter_linear_mipmap_anisotropic;
#include "res://shaders/ridge_light.gdshaderinc"

void vertex(){
	vec3 at=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	rim_visibility=ridge_visibility(at,at.y-MODEL_MATRIX[3].y);
}
void fragment(){
	vec4 wood=texture(estuary_map,vec3(UV,8.));
	vec4 relief=texture(estuary_map,vec3(UV,9.));
	vec4 fibre=texture(estuary_map,vec3(UV*vec2(2.3,.31),6.));
	vec3 ratio=clamp(mix(wood.rgb,fibre.rgb,COLOR.a*.6)/.42,vec3(.35),vec3(1.96));
	ALBEDO=COLOR.rgb*ratio*ratio*(.5+.5*relief.a);
	ROUGHNESS=clamp(wood.a,.68,.97);
	SPECULAR=.2;
	vec3 up=mat3(VIEW_MATRIX)*vec3(0.,1.,0.);
	vec3 side=cross(up,NORMAL);
	NORMAL=normalize(NORMAL+(1.7-.9*COLOR.a)*(side*(relief.x-.5)-up*(relief.y-.5)));
	AO=.55+.45*relief.a;
}
