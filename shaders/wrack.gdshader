shader_type spatial;
render_mode cull_disabled;
#include "res://shaders/clouds.gdshaderinc"
#define SUNLIT_GROUND vec3(.365,.385,.40)
#include "res://shaders/ridge_light.gdshaderinc"
// Two sheets of weed over one another along the line of the tide, see wrack() in
// tools/landmarks/nature.py. Holes between the straps show the sheet below and the sand.
uniform sampler2D weed:source_color,repeat_enable,filter_linear_mipmap_anisotropic;
varying vec3 cloudy;
varying flat float own;
varying flat float damp;

void vertex(){
	vec3 world=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	own=fract(dot(MODEL_MATRIX[3].xz,vec2(.7131,.3917)));
	damp=INSTANCE_CUSTOM.a;
	cloudy=under_clouds(world);
	rim_visibility=ridge_visibility(world,VERTEX.y);
}

void fragment(){
	vec4 scrap=texture(weed,UV+vec2(own,0.));
	// Mip maps thin the straps out. Far away the whole roll has to stay.
	vec2 step_=fwidth(UV)*vec2(1024.,512.);
	float far=clamp(.5*log2(max(1.,dot(step_,step_)))/5.,0.,1.);
	ALPHA=scrap.a*(1.+far);
	// Every strap has its own alpha, so that whole ones vanish where the weed is thin.
	ALPHA_SCISSOR_THRESHOLD=mix(1.02,.3,COLOR.r);
	// The lower sheet lies in the shadow of the upper one.
	ALBEDO=bounded(scrap.rgb*mix(.62,1.05,UV2.y)*mix(vec3(1.12,1.,.86),vec3(.62),damp)*cloudy);
	AO=clamp(mix(.6,1.,UV2.y),0.,1.);
	ROUGHNESS=mix(.9,.55,damp);
	SPECULAR=.25;
}
