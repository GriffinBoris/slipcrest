// Where a tunnel or a cutting opens the ground: the distance to its edge from
// Passage.Hole in metres, below zero inside. Only the nearest landmark counts.
uniform sampler2D hole_map : filter_linear, repeat_disable;
uniform vec4 hole_frame;   // Its corner, then one over its size, or zero without any.
float hole_at(vec2 p){
	vec2 uv=(p-hole_frame.xy)*hole_frame.zw;
	if(hole_frame.z==0. || any(lessThan(uv,vec2(0.))) || any(greaterThan(uv,vec2(1.))))return 1.;
	return 2.*textureLod(hole_map,uv,0.).r-1.;
}
