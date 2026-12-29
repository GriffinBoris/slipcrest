shader_type spatial;
render_mode cull_disabled;
#include "res://shaders/clouds.gdshaderinc"
#include "res://shaders/strata.gdshaderinc"
#include "res://shaders/outcrop.gdshaderinc"
#include "res://shaders/ridge_light.gdshaderinc"
varying vec3 world;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX,1.)).xyz;
	rim_visibility=ridge_visibility(world,world.y-MODEL_MATRIX[3].y);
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
	clay = mix(clay,vec3(.659,.359,.186),vein*.54);
	clay *= .57 + .38*rough + .29*grit + .27*rim;
	vec3 n = FRONT_FACING ? NORMAL : -NORMAL;
	vec3 u=dFdx(VERTEX), v=dFdy(VERTEX);
	vec3 r=cross(v,n), s=cross(n,u);
	float h = .19*block + .057*rough + .014*grit + .033*band;
	float det=dot(u,r);
	NORMAL = normalize(n - sign(det)*(dFdx(h)*r+dFdy(h)*s)/max(.000001,abs(det)));
	vec3 dx=dFdx(world), dy=dFdy(world);
	float detail=1.-smoothstep(56.,161.,length(VERTEX));
	float shade=0.;
	float roughness=.93;
	if(detail>.001){
		Outcrop wall=cliff_surface(world,mat3(INV_VIEW_MATRIX)*n,dx,dy,block,rough,aggregate_map,relief_map,vec3(CLIFF,CLIFF,2.7));
		clay*=mix(vec3(1.),wall.tint,detail);
		NORMAL=normalize(NORMAL+mat3(VIEW_MATRIX)*wall.slope*detail);
		shade=wall.occlusion*detail;
		roughness=mix(roughness,.14+.81*wall.roughness,detail);
	}
	ALBEDO=clay*COLOR.r;
	AO=1.-shade;
	ROUGHNESS=roughness;
	SPECULAR=.22;
}
