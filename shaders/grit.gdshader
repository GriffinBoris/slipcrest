shader_type spatial;
render_mode cull_back;

// Dust passes through each chase camera at a different time in split screen.
// Shrink the nearest coarse grains before they can fill the lens.
void vertex() {
	float depth = -MODELVIEW_MATRIX[3].z;
	VERTEX *= smoothstep(.30, 2.25, depth);
}

void fragment() {
	ALBEDO = COLOR.rgb * vec3(.89, .71, .56);
	ROUGHNESS = .84;
	SPECULAR = .14;
}
