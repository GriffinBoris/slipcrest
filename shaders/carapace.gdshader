shader_type spatial;
render_mode cull_disabled;
#include "res://shaders/clouds.gdshaderinc"
#include "res://shaders/crossfade.gdshaderinc"
#include "res://shaders/unit.gdshaderinc"
varying vec3 grain;

void vertex() {
	grain = VERTEX;
}

void fragment() {
	// Fade at the lens on a near miss, independently for each camera.
	float coverage = smoothstep(1.6, 4.9, length(VERTEX));
	if (screen_door(FRAGCOORD.xy) >= coverage) { discard; }
	// Worn striations on the shell. Keep the pigment fixed in plate space.
	vec2 uv = vec2(grain.x + .37 * grain.z, grain.y - .54 * grain.z);
	float pits = texture(cloud_cells, uv * .38).r;
	float dust = texture(cloud_cells, uv * .072 + pits * .008).r;
	float streaks = texture(cloud_cells, vec2(grain.z * .83, (uv.x + uv.y) * .052) + .016 * dust).r;
	float tone = .42 + .54 * pits + .33 * streaks + .38 * dust;
	vec3 n = unit(NORMAL, VIEW);
	vec3 dp = dFdx(VERTEX);
	vec3 dq = dFdy(VERTEX);
	vec3 r = cross(dq, n);
	vec3 s = cross(n, dp);
	float h = .023 * pits + .014 * streaks;
	float det = dot(dp, r);
	NORMAL = unit(n - sign(det) * (dFdx(h)*r + dFdy(h)*s) / max(.0001, abs(det)), n);
	ALBEDO = bounded(COLOR.rgb * tone);
	ROUGHNESS = clamp(.82 - .24 * pits - COLOR.a * .29, .24, .92);
	SPECULAR = .36;
}
