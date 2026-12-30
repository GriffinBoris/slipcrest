shader_type spatial;
#include "res://shaders/surface.gdshaderinc"
#include "res://shaders/footing.gdshaderinc"
#include "res://shaders/strata.gdshaderinc"
#include "res://shaders/outcrop.gdshaderinc"
#include "res://shaders/slickrock.gdshaderinc"
#define SUNLIT_GROUND vec3(.130,.112,.090)
#include "res://shaders/ridge_light.gdshaderinc"
// Blocks that broke off the slickrock, in the beds and colours of the deck.
varying vec3 world;
varying vec3 bed;
varying float over;

void vertex(){
	world=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	// Each block fell another way up, and its beds came with it.
	vec2 at=MODEL_MATRIX[3].xz;
	float tip=2.2*(block_hash(at)-.5);
	mat2 turn=mat2(vec2(cos(tip),sin(tip)),vec2(-sin(tip),cos(tip)));
	bed=world;
	bed.xy=turn*(world.xy-MODEL_MATRIX[3].xy)+MODEL_MATRIX[3].xy;
	over=world.y-base(world.xz);
	rim_visibility=ridge_visibility(world,world.y-MODEL_MATRIX[3].y);
}

void fragment(){
	vec3 facing=mat3(INV_VIEW_MATRIX)*NORMAL;
	Slickrock stone=slickrock(bed,facing,dFdx(bed),dFdy(bed));
	float grit=texture(cloud_cells,world.xz*2.74).r;
	// Wind banks sand against the foot and leaves a little on flat tops.
	vec2 foot=footing(world.xz,over,.16,grit);
	float dust=max(foot.x,.55*smoothstep(.86,1.05,facing.y+.5*(grit-.5)));
	NORMAL=normalize(NORMAL+mat3(VIEW_MATRIX)*stone.slope*(1.-dust));
	NORMAL=normalize(mix(NORMAL,mat3(VIEW_MATRIX)*bank_normal(facing,foot.x),foot.x));
	vec3 skylit=vec3(.74,.90,1.10)*(.60+.30*max(0.,facing.y));
	ALBEDO=mix(stone.colour*mix(COLOR.r,1.,.35),vec3(.560,.352,.196)*(.86+.24*grit),dust)*mix(skylit,vec3(1.),rim_visibility);
	AO=(1.-stone.shade*(1.-dust))*mix(1.,COLOR.r,.5);
	ROUGHNESS=.92;
	SPECULAR=.22;
}
