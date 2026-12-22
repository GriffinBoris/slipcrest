shader_type spatial;
render_mode cull_disabled;
uniform sampler2D grain : repeat_enable, filter_linear_mipmap_anisotropic;
varying vec3 local;
varying vec3 world;

void vertex() {
	local = VERTEX;
	world = (MODEL_MATRIX * vec4(VERTEX,1.)).xyz;
}

void fragment() {
	if (!FRONT_FACING) NORMAL = -NORMAL;
	vec2 st = vec2(world.x+world.z, local.y);
	float patina = texture(grain, st*vec2(.13,.042)).r;
	float grit = texture(grain, st*.73).g;
	float stain = texture(grain,st*vec2(.48,.023)).b;
	vec3 base = pow(max(COLOR.rgb,vec3(0.)),vec3(2.2));
	float silt = 1. - smoothstep(.02,1.1+patina,local.y);
	float glass = step(.18,COLOR.b-COLOR.r)*step(COLOR.r,.24);
	float oxide = smoothstep(.67,.89,.45*patina+.55*stain)*.36;
	vec3 tint = mix(base,vec3(.23,.075,.027),oxide);
	tint = mix(tint,vec3(.47,.26,.12),silt*(.18+.3*grit));
	ALBEDO = tint*(.64+.28*grit+.4*patina);
	ROUGHNESS = mix(.51+.34*grit,.22,glass);
	METALLIC = mix(.16,.54,glass);
	AO = .78+.22*smoothstep(.04,.58,local.y);
}
