shader_type spatial;
render_mode cull_disabled, unshaded, skip_vertex_transform;
// The shade of a sheet of soil. Scattered texels add up to its density. One slice is
// enough: drawing them all into every map cost more than the sheet itself.
#include "res://shaders/roost.gdshaderinc"
#include "res://shaders/crossfade.gdshaderinc"
#include "res://shaders/unit.gdshaderinc"

void vertex(){
	vec3 ray=INV_VIEW_MATRIX[2].xyz;
	bool curtain=VERTEX.z>1.5;
	float share=UV.y*(curtain && INSTANCE_CUSTOM.w>0. ? 0. : wanted(ray,curtain,MODEL_MATRIX));
	if(share<.01) VERTEX=vec3(0.);
	else{
		vec3 face;
		vec4 flight,place;
		vec2 id;
		vec3 p=strip(VERTEX,share,MODEL_MATRIX,COLOR,INSTANCE_CUSTOM,face,flight,place,id);
		flown=flight;
		spot=place;
		patch_id=id;
		flown.x*=abs(dot(unit(face,vec3(0.)),ray));
		// Dry sand lets most of the light through, more and more of it towards its top.
		flown.x*=mix(.55-.5*flown.y,1.,smoothstep(.002,.0065,quarters(INSTANCE_CUSTOM.y).x*.02));
		VERTEX=(VIEW_MATRIX*vec4(p,1.)).xyz;
	}
}

void fragment(){
	float fill=1.-exp(-2.4*flown.x);
	// A few stray texels never average into shade: they read as dots on the sand.
	fill*=smoothstep(.03,.14,fill);
	if(fract(screen_door(FRAGCOORD.xy)+patch_id.y)>=.86*fill) discard;
}
