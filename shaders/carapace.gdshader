shader_type spatial;
render_mode cull_disabled;
#include "res://shaders/clouds.gdshaderinc"
varying vec3 grain;

void vertex() {
	grain = VERTEX;
}

void fragment() {
	// Fade at the lens on a near miss, independently for each camera.
	float coverage = smoothstep(1.6, 4.9, length(VERTEX));
	float pixel = fract(52.982 * fract(dot(FRAGCOORD.xy, vec2(.06711, .005838))));
	if (pixel >= coverage) { discard; }
	// Worn striations on the shell. Keep the pigment fixed in plate space.
	vec2 uv = vec2(grain.x + .37 * grain.z, grain.y - .54 * grain.z);
	float pits = texture(cloud_cells, uv * .38).r;
	float dust = texture(cloud_cells, uv * .072 + pits * .008).r;
	float streaks = texture(cloud_cells, vec2(grain.z * .83, (uv.x + uv.y) * .052) + .016 * dust).r;
	float tone = .42 + .54 * pits + .33 * streaks + .38 * dust;
	vec3 n = normalize(NORMAL);
	if (!FRONT_FACING) { n = -n; }
	vec3 dp = dFdx(VERTEX);
	vec3 dq = dFdy(VERTEX);
	vec3 r = cross(dq, n);
	vec3 s = cross(n, dp);
	float h = .023 * pits + .014 * streaks;
	float det = dot(dp, r);
	NORMAL = normalize(n - sign(det) * (dFdx(h)*r + dFdy(h)*s) / max(.0001, abs(det)));
	ALBEDO = COLOR.rgb * tone;
	ROUGHNESS = clamp(.82 - .24 * pits - COLOR.a * .29, .24, .92);
	SPECULAR = .36;
}
