shader_type spatial;
render_mode blend_premul_alpha,depth_draw_never;
#include "res://shaders/clouds.gdshaderinc"
#include "res://shaders/ridge_light.gdshaderinc"
// Panes in front of a real room. Dust settles in the corners and streaks where a
// cloth went over it. Reflections are added in full, whatever the dust covers.
uniform sampler2D grain:repeat_enable,filter_linear_mipmap_anisotropic;
varying vec3 world;

void vertex(){
	world=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	rim_visibility=ridge_visibility(world,VERTEX.y);
}

void fragment(){
	float film=texture(grain,UV*vec2(.31,.47)).r;
	float wipe=texture(grain,vec2(UV.x+.35*UV.y,UV.y*.4)*vec2(.4,2.3)).g;
	float dust=.018+.20*smoothstep(.42,.85,film)*(.4+.8*wipe);
	float facing=clamp(dot(NORMAL,VIEW),0.,1.);
	float mirror=.04+.96*pow(1.-facing,5.);
	ALBEDO=vec3(.44,.33,.23)*dust*under_clouds(world);
	ALPHA=clamp(dust+mirror,0.,1.);
	// Old float glass is not quite flat.
	NORMAL=normalize(NORMAL+vec3(film-.5,wipe-.5,0.)*.035);
	ROUGHNESS=.06+.35*dust;
	SPECULAR=.55;
}
