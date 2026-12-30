shader_type spatial;
render_mode cull_disabled, unshaded, skip_vertex_transform;
// The shade of a sheet of soil. Scattered texels add up to its density.
#include "res://shaders/roost.gdshaderinc"

void vertex(){
	vec3 face;
	vec4 flight,place;
	vec2 id;
	vec3 p=strip(VERTEX,UV.x,MODEL_MATRIX,COLOR,INSTANCE_CUSTOM,face,flight,place,id);
	flown=flight;
	spot=place;
	patch_id=id;
	flown.x*=abs(dot(face,INV_VIEW_MATRIX[2].xyz));
	VERTEX=(VIEW_MATRIX*vec4(p,1.)).xyz;
	if(flown.x<.004) VERTEX=vec3(0.);
}

void fragment(){
	float fill=1.-exp(-2.4*flown.x);
	// A few stray texels never average into shade: they read as dots on the sand.
	fill*=smoothstep(.03,.14,fill);
	if(fract(52.982*fract(dot(FRAGCOORD.xy,vec2(.06711056,.00583715)))+patch_id.y)>=.86*fill) discard;
}
