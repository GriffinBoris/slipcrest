shader_type spatial;
render_mode cull_disabled, unshaded;
#include "res://shaders/dust_volume.gdshaderinc"

void fragment(){
	// Fractional coverage in light space. Offset the pattern between
	// overlapping lobes so their combined transmittance multiplies.
	vec2 p=UV*2.-1.;
	float column=max(0.,1.-dot(p,p));
	float optical=column*column*seed.w*(seed.y<0.?.38:(seed.x<0.?.24:.19));
	// A few stray texels never average into shade: they read as dots on the sand.
	optical*=smoothstep(.03,.13,optical);
	float dither=fract(52.982*fract(dot(FRAGCOORD.xy,vec2(.06711056,.00583715)))+seed.x);
	if(dither>=optical) discard;
}
