// A single value that is no number spreads through the glow, and one pixel becomes a white
// patch that flickers. So no shader asks for the direction of a sum that may cancel out, or
// for the root or the power of something below zero. tests/shaders.gd looks after that, and
// tests/white_spots.gd counts what still gets through.
#ifndef UNIT
#define UNIT
// The direction of a sum, or `plain` where it has none.
vec3 unit(vec3 v,vec3 plain){
	float size=dot(v,v);
	return size>1e-24 && size<1e24?v*inversesqrt(size):plain;
}
vec2 unit(vec2 v,vec2 plain){
	float size=dot(v,v);
	return size>1e-24 && size<1e24?v*inversesqrt(size):plain;
}
// Along a smoothed outline a surface is also asked for places just outside its triangles. What
// runs from none to one between the corners is far below or above that there, and dark or
// glaring specks crawl along the edge. So bound what comes from the corners before it lights.
vec3 bounded(vec3 c){ return clamp(c,vec3(0.),vec3(1.)); }
#endif
