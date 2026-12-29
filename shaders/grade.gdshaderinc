#include "res://shaders/contact.gdshaderinc"
uniform sampler2D road_map : repeat_disable, filter_linear_mipmap;

// One survey shared by the clipmap and instanced gravel. Distances are in
// metres from the road centre. Copper roads use 0.5 m samples and canyon trails 2 m.
float trail_distance(vec2 p,float imprint){
	float d=min(8.,12.*(1.-imprint));
	if(!haul_roads)return d;
	vec2 uv=(p+vec2(560.25,368.25))/1024.;
	if(any(greaterThan(abs(uv-.5),vec2(.5))))return d;
	return min(d,8.*(1.-textureLod(road_map,uv,0.).r));
}
float lane_distance(vec2 p){
	return trail_distance(p,sundial(p).y);
}
vec2 trail_grade(vec2 p,float d,float exposure){
	// sheet() and grounded_sheet() already include the pad suppression.
	// Apply only the extra grading, using max() just like Sand.sheet().
	float pad=yard(p);
	float hard=max(.52*basin_track(p),.82*(1.-smoothstep(2.8,5.4,d)));
	hard=max(hard,.95*exposure);
	float scale=(1.-.94*max(pad,hard))/(1.-.94*pad);
	float press=.035*(1.-smoothstep(.08,.49,abs(d-1.12)));
	return vec2(scale,press);
}

vec2 road_grade(vec2 p,float d){
	return trail_grade(p,d,sundial(p).x);
}
float rolling_bed(vec2 p,float d,float span){
	if(span>=55.)return 0.;
	return contact_lift(p,d,yard(p),basin_track(p),playa(p),span);
}

float contact_level(vec2 p,float span){
	float d=lane_distance(p);
	return rolling_bed(p,d,span)-.035*(1.-smoothstep(.08,.49,abs(d-1.12)));
}
