shader_type spatial;
// A loose boulder in the colour of the ground it broke from, with the dust of
// that ground on its ledges and around its foot.
#include "res://shaders/clouds.gdshaderinc"
#include "res://shaders/strata.gdshaderinc"
#include "res://shaders/outcrop.gdshaderinc"
#define SUNLIT_GROUND (.24*earth)
varying vec3 earth;
#include "res://shaders/ridge_light.gdshaderinc"
varying vec3 world;
varying float over;

void vertex(){
	world=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	earth=linear_light(textureLod(island_tint,coarse_uv(MODEL_MATRIX[3].xz),0.).rgb);
	over=world.y-base(world.xz);
	rim_visibility=ridge_visibility(world,max(0.,over));
}

void fragment(){
	vec3 facing=mat3(INV_VIEW_MATRIX)*NORMAL;
	float block=texture(cloud_cells,world.xz*.053+.1*world.y).r;
	float rough=texture(cloud_cells,world.xz*.46+.31*world.y).r;
	Outcrop face=cliff_surface(world,facing,dFdx(world),dFdy(world),block,rough,aggregate_map,relief_map,vec3(CLIFF,CLIFF,2.7));
	float dust=smoothstep(.70,1.05,facing.y+.5*(rough-.5)-.6*face.occlusion);
	dust=max(.8*dust,1.-smoothstep(.02,.10+.22*block,over+.10*(rough-.5)));
	vec3 stone=earth*(.62+.9*rough)*mix(vec3(dot(face.tint,vec3(.27,.61,.12))),face.tint,.4);
	ALBEDO=bounded(mix(stone,earth,dust)*under_clouds(world));
	NORMAL=unit(NORMAL+mat3(VIEW_MATRIX)*face.slope*(1.15-dust),NORMAL);
	AO=(1.-face.occlusion*(1.-dust))*mix(.55,1.,smoothstep(-.05,.5,over));
	ROUGHNESS=mix(.14+.81*face.roughness,.95,dust);
	SPECULAR=.22;
}
