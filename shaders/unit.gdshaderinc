// The direction of a sum that may cancel out, or `plain` where it does. A normal that is
// not a number spreads through the glow, and one pixel becomes a white patch.
#ifndef UNIT
#define UNIT
vec3 unit(vec3 v,vec3 plain){
	float size=dot(v,v);
	return size>1e-24?v*inversesqrt(size):plain;
}
#endif
