// Where a thing meets the ground it stands on. Loose soil is blown and washed up
// against its foot, damp climbs into it and both end in a ragged line, so no
// edge shows where two meshes cross. The colour is the ground's own.
#include "res://shaders/island.gdshaderinc"
#include "res://shaders/unit.gdshaderinc"
varying float over;        // Metres above the bed of the ground
varying vec3 footing;      // The linear colour of the soil there
varying vec2 soak;         // How damp and how loose it is
uniform float surf_seconds;

struct Foot {float over;vec3 soil;vec2 soak;};
Foot foot_at(vec3 at){
	Foot foot=Foot(at.y-base(at.xz),vec3(0.),vec2(0.));
	if(foot.over>4.)return foot;
	vec2 uv=coarse_uv(at.xz);
	foot.soil=linear_light(textureLod(island_tint,uv,0.).rgb);
	vec4 soft=textureLod(island_cover,uv,0.),hard=textureLod(island_rock,uv,0.);
	// As in ground.gdshader: wet from below, by the tide and beside lakes and streams.
	float height=at.y-foot.over,damp=textureLod(island_state,uv,0.).r,level=standing(at.xz);
	if(height<4.5 && inland_at(at.xz)<400.)level=max(level,tide_mark(surf_seconds));
	damp=max(damp,1.-smoothstep(.12,.85,height-level));
	foot.soak=vec2(smoothstep(.12,.92,damp),clamp(soft.x+.5*soft.y+.5*soft.z+.8*soft.w+.45*hard.w+.3*hard.z+.12*(hard.x+hard.y),0.,1.));
	return foot;
}
// Only a vertex function may fill the varyings.
#define FIND_FOOT(at) {Foot foot=foot_at(at);over=foot.over;footing=foot.soil;soak=foot.soak;}

// X is how much of a face lies under soil and Y how much dust and damp cling
// above it. The face is in the world. Broad and small are noise from 0 to 1.
vec2 bank_at(vec3 face,float broad,float small){
	if(over>3.)return vec2(0.);
	float drift=smoothstep(.34,.70,.72*broad+.28*small);
	// The trade wind piles sand up on the north side and carries it off the lee.
	float wind=1.+.55*dot(face.xz,vec2(.287,-.958));
	float reach=mix(.045,.42,soak.y)*(.16+1.15*drift)*wind;
	float ragged=over+reach*.8*(small-.5);
	// What shows below the ground is the wall of a cutting. Only its lip is dirty.
	return (1.-smoothstep(vec2(.12,.4)*reach,vec2(1.,2.6)*reach+vec2(0.,.15),vec2(ragged)))*smoothstep(-.10,.0,over+.12*(small-.5));
}

vec3 bank_normal(vec3 face,float cover){
	return unit(mix(face,vec3(0.,1.,0.)+.55*face*(1.-cover),cover),face);
}

// Both in one, for a finished surface. Bright is what the ground's own shader
// makes of its colour.
void settle(inout vec3 finish,inout float rough,inout vec3 face,float broad,float small,float bright,float take){
	vec2 bank=bank_at(face,broad,small)*take;
	vec3 soil=bright*footing*(.78+.44*small)*(.88+.24*broad)*mix(1.,.5,soak.x);
	// Splashed and blown dirt clings in spots above the bank.
	float dirt=bank.y*(1.-bank.x)*smoothstep(.35,.75,small*.6+broad*.5);
	finish=mix(finish,soil,max(bank.x,.55*dirt));
	// The corner itself is damp and sees little sky.
	float damp=take*soak.x*(1.-smoothstep(0.,.35+.4*broad,over))*smoothstep(-.03,.05,over+.1*(small-.5));
	finish*=1.-.42*damp*(1.-bank.x);
	finish*=1.-.26*bank.y*(1.-bank.x);
	rough=mix(mix(rough,.42,.6*damp*(1.-bank.x)),mix(.93,.6,soak.x),max(bank.x,.5*dirt));
	face=bank_normal(face,bank.x);
}
