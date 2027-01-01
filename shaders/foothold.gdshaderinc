// Where a thing meets the ground it stands on. Loose soil is blown and washed up
// against its foot, damp climbs into it and both end in a ragged line, so no
// edge shows where two meshes cross. The colour is the ground's own.
#include "res://shaders/island.gdshaderinc"
#include "res://shaders/unit.gdshaderinc"
varying float over;        // Metres above the bed of the ground
varying vec3 footing;      // The linear colour of the soil there
varying vec2 soak;         // How damp and how loose it is
uniform float surf_seconds;
uniform sampler2D grain:repeat_enable,filter_linear_mipmap;

// The survey shows the crowns from above. Below them lie leaves, as in ground.gdshader.
const vec3 WOOD_FLOOR=vec3(.082,.072,.038);

struct Foot {float over;vec3 soil;vec2 soak;};
Foot foot_at(vec3 at){
	Foot foot=Foot(at.y-base(at.xz),vec3(0.),vec2(0.));
	if(foot.over>4.)return foot;
	vec2 uv=coarse_uv(at.xz);
	foot.soil=linear_light(textureLod(island_tint,uv,0.).rgb);
	vec4 soft=textureLod(island_cover,uv,0.),hard=textureLod(island_rock,uv,0.);
	foot.soil=mix(foot.soil,WOOD_FLOOR,soft.z);
	// As in ground.gdshader: wet from below, by the tide and beside lakes and streams.
	float height=at.y-foot.over,damp=textureLod(island_state,uv,0.).r,level=standing(at.xz);
	if(height<4.5 && inland_at(at.xz)<400.)level=max(level,tide_mark(surf_seconds));
	damp=max(damp,1.-smoothstep(.12,.85,height-level));
	foot.soak=vec2(smoothstep(.12,.92,damp),clamp(soft.x+.5*soft.y+.5*soft.z+.8*soft.w+.45*hard.w+.3*hard.z+.12*(hard.x+hard.y),0.,1.));
	return foot;
}
// Only a vertex function may fill the varyings.
#define FIND_FOOT(at) {Foot foot=foot_at(at);over=foot.over;footing=foot.soil;soak=foot.soak;}

// What keeps the border of loose ground from being a line, from 0 to 1: streaks that the
// trade wind has drawn out, then single grains. X is the streaks alone, Z the grains.
vec3 ragged(vec3 at){
	vec2 p=vec2(dot(at.xz,vec2(.958,.287))+.6*at.y,dot(at.xz,vec2(-.287,.958))+.3*at.y);
	float lumps=texture(cloud_cells,p*vec2(.31,.11)).r,grit=clamp(.5+10.*(texture(grain,p*2.3).r-.4234),0.,1.);
	return vec3(lumps,.52*smoothstep(.2,.8,lumps)+.48*grit,grit);
}
// Loose ground that has come to lie on a hard thing. Dry sand without a crust is a little paler.
vec3 strewn_soil(vec3 soil,vec3 rag){
	return soil*(.86+.16*rag.x+.12*rag.z)*mix(mix(vec3(1.),vec3(1.05,1.04,1.05),soak.y),vec3(.5),soak.x);
}

// X is how much of a face lies under soil and Y how much dust and damp cling
// above it. The face is in the world.
vec2 bank_at(vec3 face,vec3 at,vec3 rag){
	if(over>3.)return vec2(0.);
	float drift=smoothstep(.30,.72,texture(cloud_cells,at.xz*.047+.3).r);
	// The trade wind piles sand up on the north side and carries it off the lee.
	float wind=1.+.55*dot(face.xz,vec2(.287,-.958));
	float reach=mix(.045,.42,soak.y)*(mix(.16,.30,soak.y)+1.15*drift)*wind;
	vec2 left=1.-max(over,0.)/(reach*vec2(1.,2.6)+vec2(.0,.12));
	// What shows below the ground is the wall of a cutting. Only its lip is dirty.
	return smoothstep(vec2(0.),vec2(.38,.50),left*vec2(1.38,1.05)-rag.y)*smoothstep(-.16,-.05,over+.08*(rag.x-.5));
}

// Sand against a wall lies at a slope. Looking straight up it would be as dark as the
// corner it fills.
vec3 bank_normal(vec3 face,float cover){
	return unit(mix(face,vec3(0.,1.,0.)+1.5*face*(1.-clamp(face.y,0.,1.)),cover),face);
}

// Sand that storms have carried onto a deck keeps the slope it lies at, or a low sun draws a
// line where the thin layer meets the heap.
vec3 run_out(vec3 face,vec3 at,float cover){
	cover*=smoothstep(.5,.9,face.y);
	if(cover<=0. || carried_uv(at.xz).z<=0.)return face;
	vec2 lean=lean_at(at.xz,1.);
	return unit(mix(face,vec3(lean.x,1.,lean.y),cover),face);
}

// The share of the sky that the hills leave to the ground here, as the ground itself takes it.
float sky_over(vec3 at){return mix(1.,textureLod(island_grade,fine_uv(at.xz),0.).a,.8);}

// Both in one, for a finished surface. Bright is what the ground's own shader
// makes of its colour. Returns how much of it lies under soil.
float settle(inout vec3 finish,inout float rough,inout vec3 face,vec3 at,float bright,float take){
	vec3 rag=ragged(at);
	vec2 bank=bank_at(face,at,rag)*take;
	float lumps=rag.x;
	vec3 soil=bright*strewn_soil(footing,rag);
	float dirt=bank.y*(1.-bank.x);
	finish=mix(finish,soil,max(bank.x,.60*dirt));
	// The corner itself is damp and sees little sky.
	float damp=take*soak.x*(1.-smoothstep(0.,.35+.4*lumps,over))*smoothstep(-.03,.05,over+.1*(lumps-.5));
	finish*=1.-.42*damp*(1.-bank.x);
	rough=mix(mix(rough,.42,.6*damp*(1.-bank.x)),mix(.93,.6,soak.x),max(bank.x,.5*dirt));
	face=run_out(bank_normal(face,bank.x),at,bank.x);
	return bank.x;
}
