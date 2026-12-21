shader_type spatial;
render_mode cull_back;

// Dust passes through each chase camera at a different time in split screen.
// Shrink the nearest coarse grains before they can fill the lens.
void vertex() {
	float depth = -MODELVIEW_MATRIX[3].z;
	// Keep motion streaks short on the fastest ballistic fragments.
	float stretch=length(MODELVIEW_MATRIX[2].xyz)/max(.0001,length(MODELVIEW_MATRIX[0].xyz));
	VERTEX.z*=min(1.,2.12/max(1.,stretch));
	VERTEX *= .80*smoothstep(.30, 2.25, depth);
}

void fragment() {
	ALBEDO = mix(COLOR.rgb, vec3(.59,.324,.15),.32);
	ROUGHNESS = .84;
	SPECULAR = .14;
}
