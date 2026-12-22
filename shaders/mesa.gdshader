shader_type spatial;
render_mode cull_disabled;
#include "res://shaders/clouds.gdshaderinc"
varying vec3 world;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX,1.)).xyz;
}

void fragment() {
	// Horizontal bedding is continuous across adjacent columns. Local
	// fractures and erosion interrupt it at several scales.
	vec2 uv = vec2(world.x + world.z * .68, world.y + world.z * .25);
	float block = texture(cloud_cells, uv*.053).r;
	float rough = texture(cloud_cells, uv*.46).r;
	float grit = texture(cloud_cells, uv*2.74).r;
	float bed = world.y*.22 + world.x*.023 + block*.23 + rough*.026;
	float band = texture(cloud_cells,vec2(uv.x*.012,bed*.083)).r;
	float vein = smoothstep(.63,.77,band + .081*rough);
	float rim = smoothstep(.29,.64,block*rough);
	vec3 clay = mix(vec3(.231,.069,.033),vec3(.565,.235,.101),band);
	clay = mix(clay,vec3(.74,.49,.302),vein*.72);
	clay *= .57 + .38*rough + .29*grit + .27*rim;
	vec3 n = FRONT_FACING ? NORMAL : -NORMAL;
	vec3 u=dFdx(VERTEX), v=dFdy(VERTEX);
	vec3 r=cross(v,n), s=cross(n,u);
	float h = .19*block + .057*rough + .014*grit + .033*band;
	float det=dot(u,r);
	NORMAL = normalize(n - sign(det)*(dFdx(h)*r+dFdy(h)*s)/max(.000001,abs(det)));
	ALBEDO=clay*COLOR.r;
	ROUGHNESS=.93;
	SPECULAR=.22;
}
