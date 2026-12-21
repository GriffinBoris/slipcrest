// Linear coverages on the cutting pattern, with the unprinted part showing
// through as graphite. Keeping the masks linear avoids halos at a distance.
uniform bool printed = false;
uniform sampler2D ink_map : filter_linear_mipmap_anisotropic, repeat_disable;

vec3 print_color(vec2 uv,vec3 tint_color) {
	vec3 coverage=texture(ink_map,uv).rgb;
	vec3 ink=vec3(.016,.021,.033);
	vec3 bone=vec3(.87,.85,.79);
	vec3 high_vis=vec3(1.,.61,.023);
	return ink*max(0.,1.-dot(coverage,vec3(1.)))+
	    coverage.r*tint_color+coverage.g*bone+coverage.b*high_vis;
}
