// A pixel on the outline of a curved part covers a range of angles, and
// multisampling can carry its normal past the edge. A mirror reflection there
// draws a row of white dots. Shade such a pixel for the middle of its range.
#include "res://shaders/unit.gdshaderinc"
float outline(vec3 n){
	return clamp(.04+.62*(length(dFdx(n))+length(dFdy(n))),.04,.5);
}
vec3 inside_outline(vec3 n,vec3 view,float edge){
	return unit(n+view*max(0.,edge-dot(n,view)),view);
}
// The clear film reflects from the smooth surface, so scale its strength.
float film_outline(vec3 n,vec3 view,float edge){
	float facing=clamp(dot(n,view),0.,1.);
	vec2 x=1.-vec2(max(facing,edge),facing);
	vec2 f=.04+.96*x*x*x*x*x;
	return f.x/f.y;
}
