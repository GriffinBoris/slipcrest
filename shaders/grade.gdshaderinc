#include "res://shaders/contact.gdshaderinc"

// One survey shared by the clipmap and instanced gravel. Distances are in
// metres from the road centre. The survey holds a sample every 2 m.
float trail_distance(float imprint){
	return min(8.,12.*(1.-imprint));
}
float lane_distance(vec2 p){
	return trail_distance(sundial(p).y);
}
vec2 trail_grade(vec2 p,float d,float exposure){
	// sheet() and grounded_sheet() already include the pad suppression.
	// Apply only the extra grading, using max() just like Sand.sheet().
	float pad=yard(p);
	float hard=max(.82*(1.-smoothstep(2.8,5.4,d)),.95*exposure);
	float scale=(1.-.94*max(pad,hard))/(1.-.94*pad);
	float press=.035*(1.-smoothstep(.08,.49,abs(d-1.12)));
	return vec2(scale,press);
}

vec2 road_grade(vec2 p,float d){
	return trail_grade(p,d,sundial(p).x);
}
float rolling_bed(vec2 p,float d,float span){
	if(span>=55.)return 0.;
	return contact_lift(p,d,yard(p),playa(p),span);
}

float contact_level(vec2 p,float span){
	float d=lane_distance(p);
	return rolling_bed(p,d,span)-.035*(1.-smoothstep(.08,.49,abs(d-1.12)));
}
