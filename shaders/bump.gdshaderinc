// How far a height in metres leans the surface it lies on. It is read from the change
// across the screen, so a mesh needs no tangents. Seen edge on, a pixel spans no surface
// at all. The caller limits what comes out.
#ifndef BUMP
#define BUMP
vec3 bump_slope(float height,vec3 at,vec3 n){
	vec3 dx=dFdx(at),dy=dFdy(at);
	vec3 u=cross(dy,n),v=cross(n,dx);
	float det=dot(dx,u);
	return sign(det)*(dFdx(height)*u+dFdy(height)*v)/max(abs(det),1e-8);
}
#endif
