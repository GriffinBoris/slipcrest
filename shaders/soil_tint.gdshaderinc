// The soil a particle was torn from, read from the coast survey below it. A
// replay or a remote rider needs no extra data to throw the same colour.
#include "res://shaders/coast.gdshaderinc"
global uniform sampler2D ridge_atlas : repeat_disable, filter_linear;

// X is peat and mud, Y dark sea rock. Both are zero over sand.
vec2 soil_at(vec3 p){
	if(p.z> -1960. || textureSize(ridge_atlas,0).x<2048)return vec2(0.);
	float bed=coast_material(textureLod(ridge_atlas,coast_uv(p.xz),0.)).x;
	return smoothstep(vec2(.08),vec2(.50),vec2(bed,-bed));
}
