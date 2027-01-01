shader_type spatial;
render_mode cull_disabled, unshaded;
#include "res://shaders/dust_volume.gdshaderinc"
#include "res://shaders/crossfade.gdshaderinc"

void vertex(){
	mat4 mv=face_eye(MODEL_MATRIX,VIEW_MATRIX);
	seed=INSTANCE_CUSTOM;
	diameter=vec2(mv[0].x,mv[1].y);
	if(seed.w<=.02) VERTEX=vec3(0.);
	MODELVIEW_MATRIX=mv;
}

void fragment(){
	// Fractional coverage in light space. Offset the pattern between
	// overlapping lobes so their combined transmittance multiplies.
	vec2 p=UV*2.-1.;
	float column=max(0.,1.-dot(p,p));
	float optical=.55*(1.-exp(-1.6*column*column*seed.w));
	// A few stray texels never average into shade: they read as dots on the sand.
	optical*=smoothstep(.03,.13,optical);
	float dither=fract(screen_door(FRAGCOORD.xy)+seed.x);
	if(dither>=optical) discard;
	// A cloud stops light all the way through and not in one plane. Clouds that cross a plane
	// of shade would show a straight edge there, bright before it and dark behind it.
	float through=dither/max(optical,.001)*2.-1.;
	vec4 at=PROJECTION_MATRIX*vec4(VERTEX.xy,VERTEX.z-.5*diameter.x*sqrt(column)*through,1.);
	DEPTH=clamp(at.z/at.w,0.,1.);
}
