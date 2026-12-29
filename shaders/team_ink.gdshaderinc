// Linear coverages on the cutting pattern, with the unprinted part showing
// through as graphite. Keeping the masks linear avoids halos at a distance.
uniform int kit_style = 0;
uniform bool printed = false;
uniform sampler2D ink_map : filter_linear_mipmap_anisotropic, repeat_disable;

vec3 print_color(vec2 uv,vec3 tint_color) {
	vec3 coverage=texture(ink_map,uv).rgb;
	vec3 ink=vec3(.011,.018,.026);
	vec3 bone=vec3(.605,.601,.545);
	vec3 high_vis=vec3(.83,.411,.058);
	if(kit_style==0) tint_color=vec3(.49,.027,.008);
	// Keep the number panels and the high visibility shoulder piping
	// registered to the suit pattern when the rider changes teams.
	if(kit_style==1) tint_color=vec3(.97,.40,.02);
	if(kit_style==2) {tint_color=vec3(.023,.46,.81); high_vis=vec3(.48,.92,.99);}
	if(kit_style==3) {tint_color=vec3(.82,.06,.016); high_vis=vec3(.94,.47,.12);}
	if(kit_style==4) {tint_color=vec3(.24,.052,.55); high_vis=vec3(.16,.85,.88); ink=vec3(.009,.013,.044);}
	if(kit_style==5) {tint_color=vec3(.014,.27,.24); high_vis=vec3(.99,.21,.035); ink=vec3(.005,.032,.047); bone=vec3(.88,.71,.43);}
	return ink*max(0.,1.-dot(coverage,vec3(1.)))+
	    coverage.r*tint_color+coverage.g*bone+coverage.b*high_vis;
}
