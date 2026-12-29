shader_type canvas_item;
render_mode unshaded, blend_add;

// The quad is placed at the actual wheel impact, in wash coordinates.
// Store wave displacement, aeration and suspended fines independently.
varying flat vec4 pulse;
varying flat vec3 decay;
varying vec2 offset;

void vertex() {
	float age = INSTANCE_CUSTOM.x;
	float travel = age * INSTANCE_CUSTOM.y;
	offset = (UV*2.-1.)*(1.75+travel);
	float release = 1.-smoothstep(2.75,4.,age);
	pulse = vec4(.24+travel, .47+.09*age, .65+.33*age, .26+.035*age);
	float fall = inversesqrt(1.+2.8*travel);
	float energy = INSTANCE_CUSTOM.z*release;
	decay = vec3(.104*energy*fall*exp(-.56*age),
		.39*energy*fall*exp(-1.56*age),
		1.12*INSTANCE_CUSTOM.w*release*exp(-.68*age));
}

void fragment() {
	float r = length(offset);
	float d = (r-pulse.x)/pulse.w;
	float crest = exp(-d*d);
	float trough = exp(-.77*(d+1.88)*(d+1.88));
	// The rolling tire drives a stronger lateral swell than it does
	// a longitudinal pulse. The inner trough breaks up the returning wave.
	float transverse = offset.x*offset.x/(r*r+.04);
	float beam = .08+.92*transverse;
	vec2 spread = r/pulse.yz;
	vec2 core = exp(-spread*spread);
	COLOR = vec4(vec3(beam*(crest-.71*trough),beam*crest+.21*core.x,core.y)*decay,1.);
}
